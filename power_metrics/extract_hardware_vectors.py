import torch
import gc
from transformers import AutoModelForCausalLM, AutoTokenizer
from datasets import load_dataset

model_id = "bharatgenai/Param-1-7B"

# ==========================================
# --- HARDWARE EXTRACTION CONFIGURATION ---
# ==========================================
# The layer we want to extract from (e.g., a dense projection layer)
TARGET_LAYER = "model.layers.0.mlp.down_proj"

# How many MAC operations do we want to simulate?
# 100,000 is usually enough to get a highly accurate power average in EDA tools.
NUM_ELEMENTS_TO_EXTRACT = 100000 
# ==========================================

print("==========================================", flush=True)
print("=== STARTING HARDWARE VECTOR EXTRACTION ===", flush=True)
print("==========================================\n", flush=True)

# 1. Load Tokenizer
tokenizer = AutoTokenizer.from_pretrained(model_id, trust_remote_code=True)
if tokenizer.pad_token is None:
    fallback_id = tokenizer.eos_token_id if tokenizer.eos_token_id is not None else 2
    tokenizer.pad_token_id = fallback_id

# 2. Load Model in pure BF16 (No BitsAndBytes, we need the raw bits!)
print("Loading model into VRAM in pure BF16...", flush=True)
model = AutoModelForCausalLM.from_pretrained(
    model_id,
    torch_dtype=torch.bfloat16,
    device_map="auto",
    trust_remote_code=True,
    attn_implementation="sdpa"
)

# 3. Load Wikitext Dataset
print("Loading Wikitext Dataset...", flush=True)
dataset = load_dataset("wikitext", "wikitext-2-raw-v1", split="test")
text = "\n\n".join(dataset["text"][:100]) # Take a good chunk of real text
encodings = tokenizer(text, return_tensors="pt").to("cuda")

extracted_data = {}

# 4. Define the PyTorch Forward Hook
def hook_fn(module, input, output):
    # input[0] contains the Activations (X)
    # module.weight contains the Weights (W)
    
    print(f"Intercepted Data at {TARGET_LAYER}!", flush=True)
    # Move to CPU immediately so we don't blow up the GPU VRAM
    extracted_data['X'] = input[0].detach().cpu()
    extracted_data['W'] = module.weight.detach().cpu()

# 5. Attach the Hook to the Target Layer
hook_handle = None
for name, module in model.named_modules():
    if name == TARGET_LAYER:
        hook_handle = module.register_forward_hook(hook_fn)
        break

if hook_handle is None:
    raise ValueError(f"Could not find layer: {TARGET_LAYER}")

# 6. Run a Single Forward Pass to Trigger the Hook
print(f"Pushing {encodings.input_ids.size(1)} tokens through the model to trigger the hook...", flush=True)
with torch.no_grad():
    # We just run 512 tokens, which is plenty of data to capture
    model(encodings.input_ids[:, :512]) 

# Clean up
hook_handle.remove()
del model
gc.collect()
torch.cuda.empty_cache()

# ==========================================
# --- BIT-LEVEL HEX DUMPING ---
# ==========================================
print("\nFormatting intercepted tensors to Verilog Hex...", flush=True)

W_tensor = extracted_data['W'].view(-1) # Flatten
X_tensor = extracted_data['X'].view(-1) # Flatten

# Ensure we don't exceed available data, but get enough for the testbench
extract_size = min(NUM_ELEMENTS_TO_EXTRACT, W_tensor.numel(), X_tensor.numel())
W_trimmed = W_tensor[:extract_size]
X_trimmed = X_tensor[:extract_size]

# CRITICAL STEP: Convert PyTorch bfloat16 directly into raw 16-bit integers
# This preserves the exact IEEE-754 bit layout of the BF16 float so Verilog reads it perfectly.
W_int16 = W_trimmed.view(torch.int16).numpy()
X_int16 = X_trimmed.view(torch.int16).numpy()

print(f"Writing {extract_size} vectors to disk...", flush=True)

# Write to text files as 4-character Hexadecimal (e.g., "3c00")
with open("real_weights_bf16.hex", "w") as fw, open("real_activations_bf16.hex", "w") as fx:
    for w, x in zip(W_int16, X_int16):
        # The & 0xFFFF ensures negative numbers are printed as proper 2's complement hex
        fw.write(f"{w & 0xFFFF:04x}\n")
        fx.write(f"{x & 0xFFFF:04x}\n")

print("\n==========================================", flush=True)
print("   EXTRACTION COMPLETE   ", flush=True)
print("==========================================", flush=True)
print("Generated: real_weights_bf16.hex")
print("Generated: real_activations_bf16.hex")
print("Ready to be injected into the Verilog Testbench!")