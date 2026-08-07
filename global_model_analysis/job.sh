#!/bin/bash
#SBATCH --job-name=bharatgen_eval
#SBATCH --partition=u22
#SBATCH --account=priyesh.shukla
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --gres=gpu:1
#SBATCH --mem=64G
#SBATCH --time=02:00:00
#SBATCH --output=eval_output_%j.txt
#SBATCH --error=eval_error_%j.txt


# Print details about the assigned GPU for tracking
echo "=========================================="
echo "SLURM_JOB_ID = $SLURM_JOB_ID"
echo "SLURM_NODELIST = $SLURM_NODELIST"
echo "=========================================="
echo "Allocated GPU Details:"
nvidia-smi

# 1. Create a brand new virtual environment on the compute node
python3 -m venv llm_env

# 2. Activate the new environment
source llm_env/bin/activate

# 3. Upgrade pip to avoid any version bugs
pip install --upgrade pip

# 4. Uninstall any broken PyTorch packages just to be safe
pip uninstall -y torch torchvision torchaudio

# 5. CRITICAL FIX: Force install the entire PyTorch ecosystem from the cu124 index
pip install --no-cache-dir torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu124

# 6. Install the exact library versions needed for BharatGen MoE and Datasets
pip install --no-cache-dir transformers==4.53.3 accelerate bitsandbytes datasets zstandard

pip install autoawq optimum datasets --upgrade
pip install matplotlib

# 7. Run your evaluation Python script
# 7. Run your evaluation Python script
python3 quantise_outlier_aware.py
