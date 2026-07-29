import torch
import numpy as np
import matplotlib.pyplot as plt
import gc
from transformers import AutoModelForCausalLM

model_id = "bharatgenai/Param-1-7B"

print(f"Loading {model_id} for Global Histogram Accumulation...")
model = AutoModelForCausalLM.from_pretrained(
    model_id, 
    device_map="auto", 
    torch_dtype=torch.bfloat16,
    trust_remote_code=True
)

# 1. Define the static bins for the histogram
# The vast majority of weights are within -0.3 to 0.3
hist_min = -0.3
hist_max = 0.3
num_bins = 500
global_hist = torch.zeros(num_bins, dtype=torch.float64, device='cuda')

total_weights_counted = 0
global_sum = 0.0
global_sq_sum = 0.0

print("\nIterating through all linear layers...")

# 2. Iterate, tally, and immediately delete to save memory
for name, module in model.named_modules():
    if isinstance(module, torch.nn.Linear):
        W = module.weight.data.flatten().to('cuda').to(torch.float32)
        
        # Accumulate sums for Global Standard Deviation
        total_weights_counted += W.numel()
        global_sum += W.sum().item()
        global_sq_sum += (W ** 2).sum().item()
        
        # Calculate histogram for this specific layer and add to the global tally
        layer_hist = torch.histc(W, bins=num_bins, min=hist_min, max=hist_max)
        global_hist += layer_hist
        
        # Wipe the memory immediately
        del W
        torch.cuda.empty_cache()

# 3. Calculate Global Statistics
mean = global_sum / total_weights_counted
variance = (global_sq_sum / total_weights_counted) - (mean ** 2)
global_std = np.sqrt(variance)

print(f"\nAnalyzed {total_weights_counted:,} parameters.")
print(f"Global Mean: {mean:.6f}")
print(f"Global Standard Deviation (1 Sigma): {global_std:.6f}")

# 4. Plotting the Global Distribution
global_hist_np = global_hist.cpu().numpy()
bin_edges = np.linspace(hist_min, hist_max, num_bins + 1)
bin_centers = (bin_edges[:-1] + bin_edges[1:]) / 2

# Convert raw counts to probability density
bin_width = bin_edges[1] - bin_edges[0]
density = global_hist_np / (total_weights_counted * bin_width)

plt.figure(figsize=(12, 7))
plt.bar(bin_centers, density, width=bin_width, color='#4C72B0', alpha=0.8)

# Add hardware threshold boundaries
plt.axvline(global_std, color='#55A868', linestyle='dashed', linewidth=2, label='1 Sigma (INT4 Bound)')
plt.axvline(-global_std, color='#55A868', linestyle='dashed', linewidth=2)
plt.axvline(3*global_std, color='#C44E52', linestyle='dashed', linewidth=2, label='3 Sigma (INT16 Outlier Bound)')
plt.axvline(-3*global_std, color='#C44E52', linestyle='dashed', linewidth=2)

plt.title('Global Probability Distribution of ALL Linear Weights\nModel: BharatGen Param-1-7B')
plt.xlabel('Weight Value')
plt.ylabel('Probability Density')
plt.legend()
plt.grid(axis='y', linestyle='--', alpha=0.7)

plt.xlim([-0.15, 0.15]) # Zoom in on the critical cluster

plt.savefig('global_7B_distribution.png', dpi=300, bbox_inches='tight')
print("\n[+] Global distribution saved as 'global_7B_distribution.png'")