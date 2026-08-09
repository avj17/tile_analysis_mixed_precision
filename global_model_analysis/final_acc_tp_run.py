import torch
import time
import gc
import numpy as np
import matplotlib.pyplot as plt
from transformers import AutoModelForCausalLM, AutoTokenizer
from datasets import load_dataset

model_id = "bharatgenai/Param-1-7B"

# ==========================================
# --- CONFIGURATION & HARDWARE DIALS ---
# ==========================================
PPL_TEXT_ROWS = 1000  
TILE_SIZE = 16         

# Standardized CDF Z-Scores for a 1-4-8-3 Hardware Target
SIGMA_INT2  = 0.08      # Target: Extreme center (6.25%)
SIGMA_INT4  = 0.40      # Target: Next chunk (25%)
SIGMA_INT16 = 1.32      # Target: Massive RMS Norm Outliers (18.75%)

# Functional groups to protect in INT16
PROTECTED_FAMILIES = [
    "lm_head", 
    "q_proj", "k_proj", "v_proj", 
    "o_proj",                      
    "gate", "router"               
]

sweep_configs = {
    "1_Unquantized_BF16_Baseline": [],
    "2_Naive_4Tier_Tile_Quant_All": ["ALL"], 
    "3_Sensitivity_Protected_4Tier": ["PROTECTED_ONLY"] 
}

# ==========================================
# --- EVALUATION LOGIC ---
# ==========================================
def quantize_matrix_4tier_outlier_aware(weight_tensor, tile_size=16, s_int2=0.08, s_int4=0.40, s_int16=1.32):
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
    
    # 4-WAY ROUTING LOGIC
    is_int2  = tile_max_vals <= (s_int2 * global_std)
    is_int4  = (tile_max_vals > (s_int2 * global_std)) & (tile_max_vals <= (s_int4 * global_std))
    is_int16 = tile_max_vals > (s_int16 * global_std)
    is_int8  = ~(is_int2 | is_int4 | is_int16) 
    
    # QUANTIZATION BOUNDS
    q_max = torch.where(is_int16, 32767.0, 
            torch.where(is_int8, 127.0, 
            torch.where(is_int4, 7.0, 1.0)))
            
    q_min = torch.where(is_int16, -32768.0, 
            torch.where(is_int8, -128.0, 
            torch.where(is_int4, -8.0, -2.0)))
    
    scale = q_max / tile_max_vals
    
    tiles_q = torch.clamp(torch.round(tiles * scale), q_min, q_max)
    tiles_deq = tiles_q / scale
    
    flat_deq = tiles_deq.view(-1)
    if pad_size > 0:
        flat_deq = flat_deq[:-pad_size]
        
    dequantized_W = flat_deq.view(original_shape).to(dtype=dtype)
    
    # PHYSICAL FOOTPRINT (BYTES)
    cnt_int2  = is_int2.sum().item()
    cnt_int4  = is_int4.sum().item()
    cnt_int8  = is_int8.sum().item()
    cnt_int16 = is_int16.sum().item()
    
    b_int2  = cnt_int2  * (tile_size * 0.25 + 2.0 + 0.25)
    b_int4  = cnt_int4  * (tile_size * 0.50 + 2.0 + 0.25)
    b_int8  = cnt_int8  * (tile_size * 1.00 + 2.0 + 0.25)
    b_int16 = cnt_int16 * (tile_size * 2.00 + 2.0 + 0.25)
    
    total_bytes = b_int2 + b_int4 + b_int8 + b_int16
    
    return dequantized_W, total_bytes, cnt_int2, cnt_int4, cnt_int8, cnt_int16

print("=================================================================", flush=True)
print("=== SENSITIVITY-AWARE 4-TIER QUANTIZATION (1-4-8-3 TARGET) ===", flush=True)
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
            is_sensitive = any(fam in name for fam in PROTECTED_FAMILIES)
            
            if mode == []: 
                total_model_bytes += weight.numel() * 2
            elif mode == ["ALL"] or (mode == ["PROTECTED_ONLY"] and not is_sensitive):
                with torch.no_grad():
                    deq_w, bytes_used, c2, c4, c8, c16 = quantize_matrix_4tier_outlier_aware(
                        weight, TILE_SIZE, SIGMA_INT2, SIGMA_INT4, SIGMA_INT16
                    )
                    module.weight.data.copy_(deq_w)
                    total_model_bytes += bytes_used
                    t_int2 += c2; t_int4 += c4; t_int8 += c8; t_int16 += c16
                    quant_layer_cnt += 1
            else:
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

    # PERPLEXITY EVALUATION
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
    
    del model
    gc.collect()
    torch.cuda.empty_cache()
    time.sleep(2) 

print("\n==========================================================================================================", flush=True)
print("                                  FINAL CO-DESIGN BENCHMARK SUMMARY                                        ", flush=True)
print("==========================================================================================================", flush=True)
print(f"{'Configuration':<32} | {'PPL':<7} | {'Delta':<8} | {'Size (MB)':<9} | {'INT2 %':<6} | {'INT4 %':<6} | {'INT8 %':<6} | {'INT16 %':<7}")
print("-" * 106)
for name, data in results.items():
    print(f"{name:<32} | {data['PPL']:.4f}  | {data['Delta']:<8} | {data['Size_MB']:<9.1f} | {data['INT2%']:<6.1f} | {data['INT4%']:<6.1f} | {data['INT8%']:<6.1f} | {data['INT16%']:<7.1f}")
print("==========================================================================================================\n", flush=True)


# ==========================================
# --- PLOTTING LOGIC (MACRO & MICRO) ---
# ==========================================
print("Loading baseline model for plotting distribution graphs...", flush=True)

global_acts = []
global_weights = []
weight_counts = torch.zeros(4, dtype=torch.float64, device='cuda' if torch.cuda.is_available() else 'cpu')

def categorize_tensor(tensor, s_int2, s_int4, s_int16):
    t_flat = tensor.detach().to(torch.float32).flatten()
    std = torch.std(t_flat).item()
    t_abs = torch.abs(t_flat)
    
    is_int2  = t_abs <= (s_int2 * std)
    is_int4  = (t_abs > (s_int2 * std)) & (t_abs <= (s_int4 * std))
    is_int16 = t_abs > (s_int16 * std)
    is_int8  = ~(is_int2 | is_int4 | is_int16)
    
    return is_int2, is_int4, is_int8, is_int16

def unified_profiling_hook(module, input, output):
    global weight_counts, global_acts, global_weights
    
    X = input[0]
    W = module.weight
    
    X_flat = X.detach().to(torch.float32).flatten()
    if X_flat.numel() > 5000:
        global_acts.append(X_flat[:5000].cpu().numpy())
    else:
        global_acts.append(X_flat.cpu().numpy())
        
    W_flat = W.detach().to(torch.float32).flatten()
    if W_flat.numel() > 5000:
        global_weights.append(W_flat[:5000].cpu().numpy())
    else:
        global_weights.append(W_flat.cpu().numpy())
        
    W_masks = categorize_tensor(W, SIGMA_INT2, SIGMA_INT4, SIGMA_INT16)
    
    weight_counts[0] += W_masks[0].sum()
    weight_counts[1] += W_masks[1].sum()
    weight_counts[2] += W_masks[2].sum()
    weight_counts[3] += W_masks[3].sum()

plot_model = AutoModelForCausalLM.from_pretrained(
    model_id, torch_dtype=torch.bfloat16, device_map="auto", trust_remote_code=True
)

handles = []
for name, module in plot_model.named_modules():
    if isinstance(module, torch.nn.Linear):
        handles.append(module.register_forward_hook(unified_profiling_hook))

print("Running Forward Pass (Profiling Data for Graphs)...", flush=True)
with torch.no_grad():
    plot_model(encodings.input_ids[:, :2048])

for handle in handles: handle.remove()
del plot_model
gc.collect()
torch.cuda.empty_cache()

print("Generating Plots...", flush=True)

total_weights_processed = weight_counts.sum().item()
pct_int2 = (weight_counts[0].item() / total_weights_processed) * 100
pct_int4 = (weight_counts[1].item() / total_weights_processed) * 100
pct_int8 = (weight_counts[2].item() / total_weights_processed) * 100
pct_int16 = (weight_counts[3].item() / total_weights_processed) * 100

colors = ['#F39C12', '#55A868', '#3498DB', '#C44E52']

# ---------------------------------------------------------
# GRAPH 1: MACRO WEIGHT DISTRIBUTION
# ---------------------------------------------------------
labels_macro = [f'INT2\n(±{SIGMA_INT2}σ)', f'INT4\n(±{SIGMA_INT4}σ)', f'INT8\n(±{SIGMA_INT16}σ)', f'INT16\n(Outliers)']
pct_values = [pct_int2, pct_int4, pct_int8, pct_int16]
raw_counts = [weight_counts[0].item(), weight_counts[1].item(), weight_counts[2].item(), weight_counts[3].item()]

plt.figure(figsize=(9, 6), dpi=300)
bars_macro = plt.bar(labels_macro, pct_values, color=colors)
plt.title(f'Global Weight Distribution across Precision Bounds\nTotal Weights Profiled: {total_weights_processed:,.0f}')
plt.ylabel('Percentage of Total Weights (%)')
plt.ylim(0, max(pct_values) + 10)

for i, bar in enumerate(bars_macro):
    yval = bar.get_height()
    label_text = f"{yval:.1f}%\n({raw_counts[i]:,.0f})"
    plt.text(bar.get_x() + bar.get_width()/2.0, yval + 1, label_text, va='bottom', ha='center', fontsize=10, fontweight='bold')

plt.savefig('global_weight_distribution.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# GRAPH 2: MICRO ALU HARDWARE MAPPING (1-4-8-3 Target)
# ---------------------------------------------------------
lanes_int2 = (pct_int2 / 100) * TILE_SIZE
lanes_int4 = (pct_int4 / 100) * TILE_SIZE
lanes_int8 = (pct_int8 / 100) * TILE_SIZE
lanes_int16 = (pct_int16 / 100) * TILE_SIZE

physical_int16 = round(lanes_int16)
physical_int8 = round(lanes_int8)
physical_int4 = round(lanes_int4)
physical_int2 = TILE_SIZE - (physical_int16 + physical_int8 + physical_int4) 

alu_labels = ['mac_w2_a8', 'mac_w4_a8', 'mac_w8_a8', 'mac_w16_a8']
alu_values = [physical_int2, physical_int4, physical_int8, physical_int16]

plt.figure(figsize=(8, 6), dpi=300)
bars_micro = plt.bar(alu_labels, alu_values, color=colors)
plt.title(f'Projected Hardware ALU Sizing (For a {TILE_SIZE}-Lane Tile)')
plt.ylabel('Number of Physical ALUs Required')
plt.ylim(0, TILE_SIZE)

for bar in bars_micro:
    yval = bar.get_height()
    plt.text(bar.get_x() + bar.get_width()/2.0, yval + 0.3, int(yval), va='bottom', ha='center', fontsize=12, fontweight='bold')

plt.savefig('alu_requirements.png', bbox_inches='tight')
plt.close()

# ---------------------------------------------------------
# GRAPH 3: MIXED DISTRIBUTION
# ---------------------------------------------------------
all_acts_np = np.concatenate(global_acts)
all_weights_np = np.concatenate(global_weights)

limit_a = 5 * np.std(all_acts_np)
plot_acts = all_acts_np[(all_acts_np > -limit_a) & (all_acts_np < limit_a)]

limit_w = 5 * np.std(all_weights_np)
plot_weights = all_weights_np[(all_weights_np > -limit_w) & (all_weights_np < limit_w)]

plt.figure(figsize=(10, 6), dpi=300)
plt.hist(plot_acts, bins=200, density=True, color='#DD8452', alpha=0.6, label='Activations')
plt.hist(plot_weights, bins=200, density=True, color='#4C72B0', alpha=0.6, label='Weights')

global_w_std = np.std(all_weights_np)
plt.axvline(x=SIGMA_INT2 * global_w_std, color='#F39C12', linestyle=':', linewidth=2, label=f'INT2 Bound (±{SIGMA_INT2}σ)')
plt.axvline(x=-SIGMA_INT2 * global_w_std, color='#F39C12', linestyle=':', linewidth=2)
plt.axvline(x=SIGMA_INT4 * global_w_std, color='#55A868', linestyle='--', linewidth=2, label=f'INT4 Bound (±{SIGMA_INT4}σ)')
plt.axvline(x=-SIGMA_INT4 * global_w_std, color='#55A868', linestyle='--', linewidth=2)
plt.axvline(x=SIGMA_INT16 * global_w_std, color='#C44E52', linestyle='-', linewidth=2, label=f'INT16 Bound (±{SIGMA_INT16}σ)')
plt.axvline(x=-SIGMA_INT16 * global_w_std, color='#C44E52', linestyle='-', linewidth=2)

plt.title('Mixed Probability Distribution with 1-4-8-3 Thresholds\nModel: BharatGen Param-1-7B')
plt.xlabel('Value')
plt.ylabel('Probability Density')
plt.grid(axis='y', linestyle='--', alpha=0.7)
plt.legend(loc="upper left")
plt.savefig('mixed_distribution.png', bbox_inches='tight')
plt.close()

print("All tasks complete. Images saved.", flush=True)