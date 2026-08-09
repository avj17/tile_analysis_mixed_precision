import torch
import time
import gc
import numpy as np
from transformers import AutoModelForCausalLM, AutoTokenizer
from datasets import load_dataset

model_id = "bharatgenai/Param-1-7B"

# ==========================================
# --- CONFIGURATION & HARDWARE DIALS ---
# ==========================================
PPL_TEXT_ROWS = 1000  
TILE_SIZE = 16         # Hardware tile width

# Sigma thresholds for tile-level routing on non-protected layers
SIGMA_INT2  = 0.5      # <= 0.5 * sigma -> INT2
SIGMA_INT4  = 1.0      # <= 1.0 * sigma -> INT4
SIGMA_INT16 = 3.0      # >  3.0 * sigma -> INT16 (Everything between 1.0 and 3.0 -> INT8)

# Functional groups identified from micro-architectural sweep to protect in INT16
PROTECTED_FAMILIES = [
    "lm_head", 
    "q_proj", "k_proj", "v_proj", # Attention QKV (Top Sensitivity)
    "o_proj",                      # Attention Output
    "gate", "router"               # MoE Routing Networks
]

# Sweep configurations
sweep_configs = {
    "1_Unquantized_BF16_Baseline": [],
    "2_Naive_4Tier_Tile_Quant_All": ["ALL"], # No protection (quantize everything)
    "3_Sensitivity_Protected_4Tier": ["PROTECTED_ONLY"] # Protect sensitive families in INT16, 4-tier rest
}
# ==========================================


def quantize_matrix_4tier_outlier_aware(weight_tensor, tile_size=16, s_int2=0.5, s_int4=1.0, s_int16=3.0):
    """
    4-Tier Vectorized Hardware Tile-Aware Quantizer (INT2 / INT4 / INT8 / INT16).
    Applies 1x16 tiling and dynamic 2-bit tag routing based on tile absolute maximums.
    """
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
    
    # --- 4-WAY ROUTING LOGIC ---
    is_int2  = tile_max_vals <= (s_int2 * global_std)
    is_int4  = (tile_max_vals > (s_int2 * global_std)) & (tile_max_vals <= (s_int4 * global_std))
    is_int16 = tile_max_vals > (s_int16 * global_std)
    is_int8  = ~(is_int2 | is_int4 | is_int16) # Fallback 1.0*sigma < val <= 3.0*sigma
    
    # --- QUANTIZATION BOUNDS ---
    # INT2: [-2, 1] | INT4: [-8, 7] | INT8: [-128, 127] | INT16: [-32768, 32767]
    q_max = torch.where(is_int16, 32767.0, 
            torch.where(is_int8, 127.0, 
            torch.where(is_int4, 7.0, 1.0)))
            
    q_min = torch.where(is_int16, -32768.0, 
            torch.where(is_int8, -128.0, 
            torch.where(is_int4, -8.0, -2.0)))
    
    scale = q_max / tile_max_vals
    
    # Fake quantization math: Scale -> Round -> Clamp -> De-quantize
    tiles_q = torch.clamp(torch.round(tiles * scale), q_min, q_max)
    tiles_deq = tiles_q / scale
    
    flat_deq = tiles_deq.view(-1)
    if pad_size > 0:
        flat_deq = flat_deq[:-pad_size]
        
    dequantized_W = flat_deq.view(original_shape).to(dtype=dtype)
    
    # --- PHYSICAL FOOTPRINT (BYTES) ---
    cnt_int2  = is_int2.sum().item()
    cnt_int4  = is_int4.sum().item()
    cnt_int8  = is_int8.sum().item()
    cnt_int16 = is_int16.sum().item()
    
    # 2 bits (0.25 bytes) tag per tile to encode 4 precision states (00, 01, 10, 11)
    # Tile footprint = (tile_size * bytes_per_weight) + 2.0_bytes_scale + 0.25_bytes_tag
    b_int2  = cnt_int2  * (tile_size * 0.25 + 2.0 + 0.25)
    b_int4  = cnt_int4  * (tile_size * 0.50 + 2.0 + 0.25)
    b_int8  = cnt_int8  * (tile_size * 1.00 + 2.0 + 0.25)
    b_int16 = cnt_int16 * (tile_size * 2.00 + 2.0 + 0.25)
    
    total_bytes = b_int2 + b_int4 + b_int8 + b_int16
    
    return dequantized_W, total_bytes, cnt_int2, cnt_int4, cnt_int8, cnt_int16


print("=================================================================", flush=True)
print("=== SENSITIVITY-AWARE 4-TIER QUANTIZATION (RTX 6000 Ada) ===", flush=True)
print("=================================================================\n", flush=True)

tokenizer = AutoTokenizer.from_pretrained(model_id, trust_remote_code=True)
if tokenizer.pad_token is None:
    fallback_id = tokenizer.eos_token_id if tokenizer.eos_token_id is not None else 2
    tokenizer.pad_token_id = fallback_id

dataset = load_dataset("wikitext", "wikitext-2-raw-v1", split="test")
text = "\n\n".join(dataset["text"][:PPL_TEXT_ROWS]) 
encodings = tokenizer(text, return_tensors="pt").to("cuda")
seq_len = encodings.input_ids.size(1)

results = {}

for config_name, mode in sweep_configs.items():
    print(f"\n---> [EVALUATING CONFIG]: {config_name} <---", flush=True)
    
    model = AutoModelForCausalLM.from_pretrained(
        model_id,
        torch_dtype=torch.bfloat16,
        device_map="auto",
        trust_remote_code=True,
        attn_implementation="sdpa"
    )
    
    total_model_bytes = 0
    t_int2, t_int4, t_int8, t_int16 = 0, 0, 0, 0
    quant_layer_cnt = 0
    protected_layer_cnt = 0

    for name, module in model.named_modules():
        if isinstance(module, torch.nn.Linear):
            weight = module.weight.data
            
            # Check if this layer belongs to a protected sensitive family
            is_sensitive = any(fam in name for fam in PROTECTED_FAMILIES)
            
            if mode == []: # Baseline
                total_model_bytes += weight.numel() * 2
            elif mode == ["ALL"] or (mode == ["PROTECTED_ONLY"] and not is_sensitive):
                # Apply 4-tier tile quantization
                with torch.no_grad():
                    deq_w, bytes_used, c2, c4, c8, c16 = quantize_matrix_4tier_outlier_aware(
                        weight, TILE_SIZE, SIGMA_INT2, SIGMA_INT4, SIGMA_INT16
                    )
                    module.weight.data.copy_(deq_w)
                    total_model_bytes += bytes_used
                    t_int2 += c2; t_int4 += c4; t_int8 += c8; t_int16 += c16
                    quant_layer_cnt += 1
            else:
                # Force INT16 (Pass-through high precision for protected family)
                # Stored as 16-bit tiles or native 16-bit floating point
                total_model_bytes += weight.numel() * 2
                protected_layer_cnt += 1

    model_size_mb = total_model_bytes / (1024 ** 2)
    grand_total_tiles = t_int2 + t_int4 + t_int8 + t_int16
    
    p2 = (t_int2 / grand_total_tiles * 100) if grand_total_tiles > 0 else 0.0
    p4 = (t_int4 / grand_total_tiles * 100) if grand_total_tiles > 0 else 0.0
    p8 = (t_int8 / grand_total_tiles * 100) if grand_total_tiles > 0 else 0.0
    p16 = (t_int16 / grand_total_tiles * 100) if grand_total_tiles > 0 else 0.0
    
    print(f"Quantized Layers: {quant_layer_cnt} | Protected INT16 Layers: {protected_layer_cnt}", flush=True)
    print(f"Physical Memory Footprint: {model_size_mb:.2f} MB", flush=True)
    if grand_total_tiles > 0:
        print(f"Tile Breakdown (Non-Protected Layers): INT2={p2:.1f}% | INT4={p4:.1f}% | INT8={p8:.1f}% | INT16={p16:.1f}%", flush=True)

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
    if "1_Unquantized_BF16_Baseline" in results:
        delta = ppl - results["1_Unquantized_BF16_Baseline"]["PPL"]
        delta_ppl = f"{delta:+.4f}"
        
    results[config_name] = {
        "PPL": ppl, 
        "Delta": delta_ppl, 
        "Size_MB": model_size_mb,
        "INT2%": p2, "INT4%": p4, "INT8%": p8, "INT16%": p16
    }
    
    # Clean GPU memory for next iteration
    del model
    gc.collect()
    torch.cuda.empty_cache()
    time.sleep(2) 

# ==========================================
# --- SUMMARY TABLE ---
# ==========================================
print("\n==========================================================================================================", flush=True)
print("                                  FINAL CO-DESIGN BENCHMARK SUMMARY                                        ", flush=True)
print("==========================================================================================================", flush=True)
print(f"{'Configuration':<32} | {'PPL':<7} | {'Delta':<8} | {'Size (MB)':<9} | {'INT2 %':<6} | {'INT4 %':<6} | {'INT8 %':<6} | {'INT16 %':<7}")
print("-" * 106)
for name, data in results.items():
    print(f"{name:<32} | {data['PPL']:.4f}  | {data['Delta']:<8} | {data['Size_MB']:<9.1f} | {data['INT2%']:<6.1f} | {data['INT4%']:<6.1f} | {data['INT8%']:<6.1f} | {data['INT16%']:<7.1f}")
print("==========================================================================================================\n", flush=True)