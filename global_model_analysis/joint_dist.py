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

SIGMA_INT2  = 0.5      
SIGMA_INT4  = 1.0      
SIGMA_INT16 = 3.0      

global_acts = []
global_weights = []

# 4x4 Matrix for ALU calculation only (Not plotted as a heatmap)
joint_counts = torch.zeros((4, 4), dtype=torch.float64, device='cuda' if torch.cuda.is_available() else 'cpu')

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
    global joint_counts, global_acts, global_weights
    
    X = input[0]
    W = module.weight
    
    # 1. Sample raw numbers for the Gaussian Graphs (Limit to 5000 to save RAM)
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
        
    # 2. Categorize internally to calculate exact ALU requirements
    A_masks = categorize_tensor(X, SIGMA_INT2, SIGMA_INT4, SIGMA_INT16)
    W_masks = categorize_tensor(W, SIGMA_INT2, SIGMA_INT4, SIGMA_INT16)
    
    for w_idx in range(4):
        for a_idx in range(4):
            joint_counts[w_idx, a_idx] += (W_masks[w_idx].sum() * A_masks[a_idx].sum())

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
# --- GENERATING THE 3 GRAPHS ---
# ==========================================
print("Generating Plots...", flush=True)

all_acts_np = np.concatenate(global_acts)
all_weights_np = np.concatenate(global_weights)

# ---------------------------------------------------------
# GRAPH 1: Activation Distribution
# ---------------------------------------------------------
global_std = np.std(all_acts_np)
global_mean = np.mean(all_acts_np)
limit = 5 * global_std
plot_data = all_acts_np[(all_acts_np > global_mean - limit) & (all_acts_np < global_mean + limit)]

plt.figure(figsize=(10, 6), dpi=300)
plt.hist(plot_data, bins=200, density=True, color='#6c8ebf', alpha=0.9)
plt.axvline(x=SIGMA_INT2 * global_std, color='#F39C12', linestyle=':', linewidth=2, label='0.5 Sigma (INT2 Bound)')
plt.axvline(x=-SIGMA_INT2 * global_std, color='#F39C12', linestyle=':', linewidth=2)
plt.axvline(x=SIGMA_INT4 * global_std, color='#55A868', linestyle='--', linewidth=2, label='1.0 Sigma (INT4 Bound)')
plt.axvline(x=-SIGMA_INT4 * global_std, color='#55A868', linestyle='--', linewidth=2)
plt.axvline(x=SIGMA_INT16 * global_std, color='#C44E52', linestyle='-', linewidth=2, label='3.0 Sigma (INT16 Outlier Bound)')
plt.axvline(x=-SIGMA_INT16 * global_std, color='#C44E52', linestyle='-', linewidth=2)
plt.title('Global Probability Distribution of ALL Linear Activations\nModel: BharatGen Param-1-7B')
plt.xlabel('Activation Value')
plt.ylabel('Probability Density')
plt.legend()
plt.savefig('activation_distribution.png', bbox_inches='tight')
plt.close()
print("Saved: activation_distribution.png")

# ---------------------------------------------------------
# GRAPH 2: "Mixed" / Overlapping Distribution
# ---------------------------------------------------------
limit_a = 5 * np.std(all_acts_np)
plot_acts = all_acts_np[(all_acts_np > -limit_a) & (all_acts_np < limit_a)]

limit_w = 5 * np.std(all_weights_np)
plot_weights = all_weights_np[(all_weights_np > -limit_w) & (all_weights_np < limit_w)]

plt.figure(figsize=(10, 6), dpi=300)
plt.hist(plot_acts, bins=200, density=True, color='#DD8452', alpha=0.6, label='Activations')
plt.hist(plot_weights, bins=200, density=True, color='#4C72B0', alpha=0.6, label='Weights')
plt.title('Mixed Probability Distribution: Weights & Activations on Same Axis\nModel: BharatGen Param-1-7B')
plt.xlabel('Value')
plt.ylabel('Probability Density')
plt.grid(axis='y', linestyle='--', alpha=0.7)
plt.legend()
plt.savefig('mixed_distribution.png', bbox_inches='tight')
plt.close()
print("Saved: mixed_distribution.png")

# ---------------------------------------------------------
# GRAPH 3: ALU Hardware Requirements (16-Lane Mapping)
# ---------------------------------------------------------
total_macs = joint_counts.sum()
joint_prob_matrix = (joint_counts / total_macs * 100).cpu().numpy()

# Calculate physical lanes required out of the total TILE_SIZE (16)
req_int2 = joint_prob_matrix[0, 0]
req_int4 = np.sum(joint_prob_matrix[0:2, 0:2]) - req_int2
req_int8 = np.sum(joint_prob_matrix[0:3, 0:3]) - req_int4 - req_int2
req_int16 = np.sum(joint_prob_matrix) - req_int8 - req_int4 - req_int2

lanes_int2 = (req_int2 / 100) * TILE_SIZE
lanes_int4 = (req_int4 / 100) * TILE_SIZE
lanes_int8 = (req_int8 / 100) * TILE_SIZE
lanes_int16 = (req_int16 / 100) * TILE_SIZE

physical_int16 = max(1, round(lanes_int16)) # Always keep at least 1 lane for INT16 outliers
physical_int8 = round(lanes_int8)
physical_int4 = round(lanes_int4)
physical_int2 = TILE_SIZE - (physical_int16 + physical_int8 + physical_int4) # Absorb rounding

alu_labels = ['INT2 ALUs', 'INT4 ALUs', 'INT8 ALUs', 'INT16 ALUs']
alu_values = [physical_int2, physical_int4, physical_int8, physical_int16]
colors = ['#F39C12', '#55A868', '#3498DB', '#C44E52']

plt.figure(figsize=(8, 6), dpi=300)
bars = plt.bar(alu_labels, alu_values, color=colors)
plt.title(f'Optimal Hardware ALU Sizing (For a {TILE_SIZE}-Lane Tile)')
plt.ylabel('Number of Physical ALUs Required')
plt.ylim(0, TILE_SIZE)

# Add exact numbers on top of bars
for bar in bars:
    yval = bar.get_height()
    plt.text(bar.get_x() + bar.get_width()/2.0, yval + 0.3, int(yval), va='bottom', ha='center', fontsize=12, fontweight='bold')

plt.savefig('alu_requirements.png', bbox_inches='tight')
plt.close()
print("Saved: alu_requirements.png")

print("All tasks complete. Distributions and hardware metrics extracted.", flush=True)
