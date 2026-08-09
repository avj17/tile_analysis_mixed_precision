import torch
import gc
from transformers import AutoModelForCausalLM, AutoTokenizer
from datasets import load_dataset

model_id = "bharatgenai/Param-1-7B"

# ==========================================
# --- THE "WINNING RECIPE" CONFIGURATION ---
# ==========================================
PPL_TEXT_ROWS = 1000  
TILE_SIZE = 16

# We combine ALL the highly sensitive mathematical components we found!
god_mode_skip_list = [
    "lm_head",                      # The vocabulary projector (Mandatory)
    "q_proj", "k_proj", "v_proj",   # Context engine (Highest sensitivity)
    "gate", "router",               # MoE decision makers (High sensitivity)
    "o_proj"                        # Attention aggregator (Moderate sensitivity)
]
# ==========================================

def apply_1_4_8_3_hardware_quantization(weight_tensor, tile_size=16):
    """
    Simulates the exact physical routing of the 1-4-8-3 ASIC Tile.
    Forces weights into precise buckets to match the physical ALU count.
    """
    original_shape = weight_tensor.shape
    device = weight_tensor.device
    dtype = weight_tensor.dtype
    
    W = weight_tensor.detach().to(torch.float32)
    flat_W = W.flatten()
    total_elements = flat_W.numel()
    
    # Pad to perfectly match hardware tiles
    remainder = total_elements % tile_size
    pad_size = (tile_size - remainder) if remainder != 0 else 0
    if pad_size > 0:
        flat_W = torch.cat([flat_W, torch.zeros(pad_size, device=device)])
        
    num_tiles = flat_W.numel() // tile_size
    tiles = flat_W.view(num_tiles, tile_size)
    
    # Get absolute maximum for each hardware tile
    tile_max_vals, _ = torch.max(torch.abs(tiles), dim=1, keepdim=True)
    tile_max_vals = torch.clamp(tile_max_vals, min=1e-8) 
    
    # Hardware constraints mapped to quantiles: 1(INT2), 4(INT4), 8(INT8), 3(INT16)
    q2_thresh = torch.quantile(tile_max_vals, 0.0625)   # Bottom 1/16th
    q4_thresh = torch.quantile(tile_max_vals, 0.3125)   # Next 4/16ths
    q8_thresh = torch.quantile(tile_max_vals, 0.8125)   # Next 8/16ths
    
    is_int2  = tile_max_vals <= q2_thresh
    is_int4  = (tile_max_vals > q2_thresh) & (tile_max_vals <= q4_thresh)
    is_int16 = tile_max_vals > q8_thresh
    is_int8  = ~(is_int2 | is_int4 | is_int16) 
    
    # Setup Quantization Limits
    q_max = torch.where(is_int16, 32767.0, torch.where(is_int8, 127.0, torch.where(is_int4, 7.0, 1.0)))
    q_min = torch.where(is_int16, -32768.0, torch.where(is_int8, -128.0, torch.where(is_int4, -8.0, -2.0)))
    
    # Fake Quantization Math (Scale -> Round -> Clamp -> De-quantize)
    scale = q_max / tile_max_vals
    tiles_q = torch.clamp(torch.round(tiles * scale), q_min, q_max)
    tiles_deq = tiles_q / scale
    
    # Re-flatten and remove padding
    flat_deq = tiles_deq.view(-1)
    if pad_size > 0:
        flat_deq = flat_deq[:-pad_size]
        
    dequantized_W = flat_deq.view(original_shape).to(dtype=dtype)
    
    # Calculate exact SRAM footprint for this layer based on hardware routing
    cnt_int2  = is_int2.sum().item()
    cnt_int4  = is_int4.sum().item()
    cnt_int8  = is_int8.sum().item()
    cnt_int16 = is_int16.sum().item()
    
    # Footprint = (weights * bits_per_weight) + 2.0_byte_scale + 0.25_byte_tag
    layer_bytes = (
        cnt_int2  * (tile_size * 0.25 + 2.25) +
        cnt_int4  * (tile_size * 0.50 + 2.25) +
        cnt_int8  * (tile_size * 1.00 + 2.25) +
        cnt_int16 * (tile_size * 2.00 + 2.25)
    )
    
    return dequantized_W, layer_bytes

# ==========================================
# --- EXECUTION SCRIPT ---
# ==========================================
print("==========================================", flush=True)
print("=== STARTING THE WINNING RECIPE BENCHMARK ===", flush=True)
print("==========================================\n", flush=True)

tokenizer = AutoTokenizer.from_pretrained(model_id, trust_remote_code=True)
if tokenizer.pad_token is None:
    tokenizer.pad_token_id = tokenizer.eos_token_id if tokenizer.eos_token_id is not None else 2

dataset = load_dataset("wikitext", "wikitext-2-raw-v1", split="test")
text = "\n\n".join(dataset["text"][:PPL_TEXT_ROWS]) 
encodings = tokenizer(text, return_tensors="pt").to("cuda")
seq_len = encodings.input_ids.size(1)

print(f"---> [TESTING DATAPATH]: Custom 1-4-8-3 ASIC Tile <---", flush=True)
print(f"Preserving modules in 16-bit containing: {god_mode_skip_list}\n", flush=True)

# Load the model in raw BF16 first
model = AutoModelForCausalLM.from_pretrained(
    model_id,
    torch_dtype=torch.bfloat16,
    device_map="auto",
    trust_remote_code=True,
    attn_implementation="sdpa"
)

# Apply our custom hardware quantization and tally the footprint
print("Injecting Custom Hardware Constraints into Model...", flush=True)
total_sram_bytes = 0
quantized_count = 0
protected_count = 0

for name, module in model.named_modules():
    if isinstance(module, torch.nn.Linear):
        weight = module.weight.data
        is_sensitive = any(fam in name for fam in god_mode_skip_list)
        
        if is_sensitive:
            total_sram_bytes += weight.numel() * 2 # BF16 = 2 bytes
            protected_count += 1
        else:
            with torch.no_grad():
                deq_w, layer_sram_bytes = apply_1_4_8_3_hardware_quantization(weight, TILE_SIZE)
                module.weight.data.copy_(deq_w)
                total_sram_bytes += layer_sram_bytes
                quantized_count += 1

print(f"Quantization Complete: {quantized_count} Layers Compressed | {protected_count} Layers Protected", flush=True)

# Calculate final footprint in GB
sram_used_gb = total_sram_bytes / (1024 ** 3)
print(f"Theoretical SRAM Footprint: {sram_used_gb:.2f} GB", flush=True)

# --- PPL CALCULATION ---
print("Evaluating Perplexity...", flush=True)
nlls = []
prev_end_loc = 0
for begin_loc in range(0, seq_len, 512):
    end_loc = min(begin_loc + 1024, seq_len)
    trg_len = end_loc - prev_end_loc
    input_ids = encodings.input_ids[:, begin_loc:end_loc]
    target_ids = input_ids.clone()
    target_ids[:, :-trg_len] = -100 

    with torch.no_grad():
        outputs = model(input_ids, labels=target_ids)
        nlls.append(outputs.loss)
    prev_end_loc = end_loc
    if end_loc == seq_len:
        break

ppl = torch.exp(torch.stack(nlls).mean()).item()

print(f"\n==========================================", flush=True)
print(f"   FINAL WINNING RECIPE RESULTS   ", flush=True)
print(f"==========================================", flush=True)
print(f"Final Perplexity (PPL): {ppl:.4f}", flush=True)
print(f"Final SRAM Footprint (Calculated): {sram_used_gb:.2f} GB", flush=True)
print(f"==========================================\n", flush=True)