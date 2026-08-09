import torch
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

# Standardized CDF Z-Scores for a 2-4-8-2 Hardware Target
SIGMA_INT2  = 0.16      # Target: Middle 12.5% 
SIGMA_INT4  = 0.49      # Target: Next 25%
SIGMA_INT16 = 1.53      # Target: Outer 12.5% Outliers

global_acts = []
global_weights = []
weight_counts = torch.zeros(4, dtype=torch.float64, device='cuda' if torch.cuda.is_available() else 'cpu')

# ==========================================
# --- THE HARDWARE PROBE (HOOK) ---
# ==========================================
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

# ==========================================
# --- EXECUTION ---
# ==========================================
print("Loading model and dataset...", flush=True)
tokenizer = AutoTokenizer.from_pretrained(model_id, trust_remote_code=True)
if tokenizer.pad_token is None:
    tokenizer.pad_token_id = tokenizer.eos_token_id if tokenizer.eos_token_id is not None else 2

dataset = load_dataset("wikitext", "wikitext-2-raw-v1", split="test")
text = "\n\n".join(dataset["text"][:PPL_TEXT_ROWS]) 
encodings = tokenizer(text, return_tensors="pt").to("cuda")
seq_len = encodings.input_ids.size(1)

model = AutoModelForCausalLM.from_pretrained(
    model_id, torch_dtype=torch.bfloat16, device_map="auto", trust_remote_code=True
)

handles = []
for name, module in model.named_modules():
    if isinstance(module, torch.nn.Linear):
        handles.append(module.register_forward_hook(unified_profiling_hook))

print("Running Forward Pass (Profiling Data)...", flush=True)
with torch.no_grad():
    chunk_size = 2048
    for begin_loc in range(0, min(seq_len, chunk_size * 2), chunk_size): 
        end_loc = begin_loc + chunk_size
        input_ids = encodings.input_ids[:, begin_loc:end_loc]
        if input_ids.size(1) == 0: break
        model(input_ids)

for handle in handles: handle.remove()
del model
gc.collect()
torch.cuda.empty_cache()

# ==========================================
# --- GENERATING THE GRAPHS ---
# ==========================================
print("Generating Plots...", flush=True)

total_weights_processed = weight_counts.sum().item()
pct_int2 = (weight_counts[0].item() / total_weights_processed) * 100
pct_int4 = (weight_counts[1].item() / total_weights_processed) * 100
pct_int8 = (weight_counts[2].item() / total_weights_processed) * 100
pct_int16 = (weight_counts[3].item() / total_weights_processed) * 100

# ---------------------------------------------------------
# GRAPH 1: MACRO WEIGHT DISTRIBUTION (Raw % of Weights)
# ---------------------------------------------------------
labels_macro = [f'INT2\n(±{SIGMA_INT2}σ)', f'INT4\n(±{SIGMA_INT4}σ)', f'INT8\n(±{SIGMA_INT16}σ)', f'INT16\n(Outliers)']
pct_values = [pct_int2, pct_int4, pct_int8, pct_int16]
raw_counts = [weight_counts[0].item(), weight_counts[1].item(), weight_counts[2].item(), weight_counts[3].item()]
colors = ['#F39C12', '#55A868', '#3498DB', '#C44E52']

plt.figure(figsize=(9, 6), dpi=300)
bars_macro = plt.bar(labels_macro, pct_values, color=colors)
plt.title(f'Global Weight Distribution across Precision Bounds\nTotal Weights Profiled: {total_weights_processed:,.0f}')
plt.ylabel('Percentage of Total Weights (%)')
plt.ylim(0, max(pct_values) + 10)

# Annotate with both percentage and raw count
for i, bar in enumerate(bars_macro):
    yval = bar.get_height()
    label_text = f"{yval:.1f}%\n({raw_counts[i]:,.0f})"
    plt.text(bar.get_x() + bar.get_width()/2.0, yval + 1, label_text, va='bottom', ha='center', fontsize=10, fontweight='bold')

plt.savefig('global_weight_distribution.png', bbox_inches='tight')
plt.close()
print("Saved: global_weight_distribution.png")

# ---------------------------------------------------------
# GRAPH 2: MICRO ALU HARDWARE MAPPING (16-Lane Tile)
# ---------------------------------------------------------
lanes_int2 = (pct_int2 / 100) * TILE_SIZE
lanes_int4 = (pct_int4 / 100) * TILE_SIZE
lanes_int8 = (pct_int8 / 100) * TILE_SIZE
lanes_int16 = (pct_int16 / 100) * TILE_SIZE

# Translating percentages to physical integers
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
print("Saved: alu_requirements.png")

# ---------------------------------------------------------
# GRAPH 3: "Mixed" / Overlapping Distribution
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

plt.title('Mixed Probability Distribution with Target Thresholds\nModel: BharatGen Param-1-7B')
plt.xlabel('Value')
plt.ylabel('Probability Density')
plt.grid(axis='y', linestyle='--', alpha=0.7)
plt.legend(loc="upper left")
plt.savefig('mixed_distribution.png', bbox_inches='tight')
plt.close()
print("Saved: mixed_distribution.png")

print("All tasks complete. Macro distribution and micro hardware metrics extracted.", flush=True)