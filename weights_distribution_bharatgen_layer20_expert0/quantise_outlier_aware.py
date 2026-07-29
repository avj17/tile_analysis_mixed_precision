import torch
import time
import gc
import numpy as np
from transformers import AutoModelForCausalLM, AutoTokenizer
from datasets import load_dataset

model_id = "bharatgenai/Param-1-7B"

# ==========================================
# --- CONFIGURATION & SWEEP DIALS ---
# ==========================================
PPL_TEXT_ROWS = 1000  
TILE_SIZE = 16         # Hardware tile width
SIGMA_MULTIPLIER = 3.0 # Threshold: > 3*sigma routed to INT16, else INT8

# Sweep target module groups (modules matching these strings will be quantized)
sweep_configs = {
    "1_Baseline_BF16": [], # Pure Unquantized Baseline
    "2_Quantize_All_Linear": ["proj", "w1", "w2", "w3", "gate", "router"], 
    "3_Quantize_MoE_Experts_Only": ["w1", "w2", "w3"], 
    "4_Quantize_Attention_Only": ["q_proj", "k_proj", "v_proj", "o_proj"]
}
# ==========================================

# ==========================================
# --- UPDATED CONFIGURATION DIALS ---
# ==========================================
TILE_SIZE = 16         
SIGMA_INT4 = 1.0       # <= 1*sigma goes to INT4
SIGMA_INT16 = 3.0      # > 3*sigma goes to INT16 (Everything between 1 and 3 goes to INT8)
# ==========================================

def quantize_matrix_outlier_aware_v2(weight_tensor, tile_size=16, sigma_int4=1.0, sigma_int16=3.0):
    original_shape = weight_tensor.shape
    device = weight_tensor.device
    dtype = weight_tensor.dtype
    
    W = weight_tensor.detach().to(torch.float32)
    flat_W = W.flatten()
    total_elements = flat_W.numel()
    
    remainder = total_elements % tile_size
    pad_size = (tile_size - remainder) if remainder != 0 else 0
    if pad_size > 0:
        flat_W = torch.cat([flat_W, torch.zeros(pad_size, device=device)])
        
    num_tiles = flat_W.numel() // tile_size
    tiles = flat_W.view(num_tiles, tile_size)
    
    global_std = torch.std(W).item()
    tile_max_vals, _ = torch.max(torch.abs(tiles), dim=1, keepdim=True)
    tile_max_vals = torch.clamp(tile_max_vals, min=1e-8) 
    
    # --- 3-WAY ROUTING LOGIC ---
    is_int4 = tile_max_vals <= (sigma_int4 * global_std)
    is_int16 = tile_max_vals > (sigma_int16 * global_std)
    is_int8 = ~(is_int4 | is_int16) 
    
    # --- DYNAMIC QUANTIZATION BOUNDS ---
    # INT4: [-8, 7] | INT8: [-128, 127] | INT16: [-32768, 32767]
    q_max = torch.where(is_int16, 32767.0, torch.where(is_int4, 7.0, 127.0))
    q_min = torch.where(is_int16, -32768.0, torch.where(is_int4, -8.0, -128.0))
    
    scale = q_max / tile_max_vals
    
    tiles_q = torch.clamp(torch.round(tiles * scale), q_min, q_max)
    tiles_deq = tiles_q / scale
    
    flat_deq = tiles_deq.view(-1)
    if pad_size > 0:
        flat_deq = flat_deq[:-pad_size]
        
    dequantized_W = flat_deq.view(original_shape).to(dtype=dtype)
    
    # --- PHYSICAL STORAGE CALCULATION ---
    int4_tiles = is_int4.sum().item()
    int8_tiles = is_int8.sum().item()
    int16_tiles = is_int16.sum().item()
    
    # Tag is now 2 bits (0.25 bytes) to support 3 states
    bytes_int4 = int4_tiles * (tile_size * 0.5 + 2.0 + 0.25)
    bytes_int8 = int8_tiles * (tile_size * 1.0 + 2.0 + 0.25)
    bytes_int16 = int16_tiles * (tile_size * 2.0 + 2.0 + 0.25)
    
    total_bytes = bytes_int4 + bytes_int8 + bytes_int16
    
    return dequantized_W, total_bytes, int4_tiles, int8_tiles, int16_tiles

# *** Update your main loop tracking variables to include INT4 ***
# Example: 
# deq_w, bytes_used, i4_cnt, i8_cnt, i16_cnt = quantize_matrix_outlier_aware_v2(...)
# total_int4_tiles += i4_cnt

print("==========================================", flush=True)
print("=== STARTING CUSTOM QUANTIZATION BENCHMARK ===", flush=True)
print("==========================================\n", flush=True)

tokenizer = AutoTokenizer.from_pretrained(model_id, trust_remote_code=True)
if tokenizer.pad_token is None:
    fallback_id = tokenizer.eos_token_id if tokenizer.eos_token_id is not None else 2
    tokenizer.pad_token_id = fallback_id

dataset = load_dataset("wikitext", "wikitext-2-raw-v1", split="test")
text = "\n\n".join(dataset["text"][:PPL_TEXT_ROWS]) 
encodings = tokenizer(text, return_tensors="pt").to("cuda")
seq_len = encodings.input_ids.size(1)

results = {}

for config_name, target_keywords in sweep_configs.items():
    print(f"\n---> [TESTING CONFIGURATION]: {config_name} <---", flush=True)
    
    # Load fresh unquantized model
    model = AutoModelForCausalLM.from_pretrained(
        model_id,
        torch_dtype=torch.bfloat16,
        device_map="auto",
        trust_remote_code=True,
        attn_implementation="sdpa"
    )
    
    total_model_bytes = 0
    total_int8_tiles = 0
    total_int16_tiles = 0
    quantized_layer_count = 0

    # Iterate through model layers and apply custom quantization
    if target_keywords:
        print(f"Applying Custom Outlier-Aware Quantization to targets: {target_keywords}...", flush=True)
        for name, module in model.named_modules():
            if isinstance(module, torch.nn.Linear):
                # Check if layer name matches target keywords
                if any(keyword in name for keyword in target_keywords):
                    with torch.no_grad():
                        deq_w, bytes_used, i8_cnt, i16_cnt = quantize_matrix_outlier_aware(
                            module.weight.data, 
                            tile_size=TILE_SIZE, 
                            sigma_mult=SIGMA_MULTIPLIER
                        )
                        module.weight.data.copy_(deq_w)
                        
                        total_model_bytes += bytes_used
                        total_int8_tiles += i8_cnt
                        total_int16_tiles += i16_cnt
                        quantized_layer_count += 1
                else:
                    # Unquantized linear layers store in standard BF16 (2 bytes per param)
                    total_model_bytes += module.weight.numel() * 2
    else:
        # Full BF16 baseline memory
        for name, module in model.named_modules():
            if isinstance(module, torch.nn.Linear):
                total_model_bytes += module.weight.numel() * 2

    # Calculate model size and tile percentages
    model_size_mb = total_model_bytes / (1024 ** 2)
    grand_total_tiles = total_int8_tiles + total_int16_tiles
    
    pct_i8 = (total_int8_tiles / grand_total_tiles * 100) if grand_total_tiles > 0 else 0.0
    pct_i16 = (total_int16_tiles / grand_total_tiles * 100) if grand_total_tiles > 0 else 0.0
    
    print(f"Quantized Layers: {quantized_layer_count}", flush=True)
    print(f"Model Storage Size: {model_size_mb:.2f} MB", flush=True)
    if grand_total_tiles > 0:
        print(f"Global Tile Distribution: INT8 = {pct_i8:.2f}% | INT16 = {pct_i16:.2f}%", flush=True)

    # --- PERPLEXITY EVALUATION ---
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
    print(f"Result PPL: {ppl:.4f}", flush=True)
    
    delta_ppl = "N/A"
    if "1_Baseline_BF16" in results:
        delta = ppl - results["1_Baseline_BF16"]["PPL"]
        delta_ppl = f"{delta:+.4f}"
        
    results[config_name] = {
        "PPL": ppl, 
        "Delta": delta_ppl, 
        "Size_MB": model_size_mb,
        "INT8_pct": pct_i8,
        "INT16_pct": pct_i16
    }
    
    # Wipe GPU Memory for next sweep iteration
    del model
    gc.collect()
    torch.cuda.empty_cache()
    time.sleep(2) 

# ==========================================
# --- SUMMARY TABLE ---
# ==========================================
print("\n=========================================================================", flush=True)
print("             CUSTOM OUTLIER-AWARE QUANTIZATION SUMMARY TABLE             ", flush=True)
print("=========================================================================", flush=True)
print(f"{'Configuration':<30} | {'PPL':<7} | {'Delta PPL':<9} | {'Size (MB)':<9} | {'INT8 %':<6} | {'INT16 %':<7}")
print("-" * 80)
for name, data in results.items():
    print(f"{name:<30} | {data['PPL']:.4f}  | {data['Delta']:<9} | {data['Size_MB']:<9.1f} | {data['INT8_pct']:<6.1f} | {data['INT16_pct']:<7.1f}")
print("=========================================================================\n", flush=True)