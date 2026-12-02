# Tile Analysis for Mixed-Precision LLM Accelerators

Research code for studying **tile-level mixed-precision quantization** of LLM weights and activations, and for designing and evaluating **precision-scalable MAC hardware** that exploits it.

The workload studied is [`bharatgenai/Param-1-7B`](https://huggingface.co/bharatgenai/Param-1-7B), a 7B mixture-of-experts model. The work has two halves:

1. **Software analysis (PyTorch).** Profile weight and activation distributions, split values into INT2 / INT4 / INT8 / INT16 buckets using σ-based thresholds over 16-element tiles, and measure the perplexity cost of each split.
2. **Hardware (Verilog / SystemVerilog).** Build MAC lanes, adder trees, accumulators and systolic arrays that route each operand to the narrowest ALU that fits it. Then compare area and switching power against a fixed-precision baseline using real model weights as stimulus.

---

## Repository layout

| Directory | What it contains |
|---|---|
| [`weights_distribution_bharatgen_layer20_expert0/`](weights_distribution_bharatgen_layer20_expert0/) | Weight distribution of one MoE expert (layer 20, expert 0). ALU-demand plots for tile sizes 4–128, and an outlier-aware quantizer (`quantise_outlier_aware.py`) that sweeps which module groups get quantized. |
| [`global_model_analysis/`](global_model_analysis/) | Whole-model profiling with forward hooks: global weight and activation distributions (`final_alu_dist.py`), joint weight × activation precision demand (`joint_dist.py`), and accuracy runs for different ALU mixes per 16-wide tile (`run_type3_1_4_8_3`, `run_type4_2_4_8_2`, …). `job.sh` is the SLURM GPU job script. |
| [`custom_verilog_files/`](custom_verilog_files/) | First accelerator datapaths. **Option A**: a parallel MAC lane design (`top_parallel_accelerator.v`). **Option B**: a hybrid design with a dynamic MAC lane (`top_hybrid_accelerator.v`). Both include a memory payload decoder (2-bit tag + 16-bit scale + 256-bit weights), a spatial adder tree, a 32-bit temporal accumulator and a dequantization unit. |
| [`power_metrics/`](power_metrics/) | Per-precision MACs (BF16 baseline, INT16/8/4/2), a leading-zero precision tagger, a BF16→INT16 tile converter, and Yosys synthesis scripts and reports (`synth_metrics.ys`, `area_report.txt`). MAC-wise results are in `results/`. |
| [`hardware_for_int8/`](hardware_for_int8/) | INT8 accelerator with a **"fat" MAC lane**. `int8_core_extractor.v` converts each weight to sign-magnitude and tags it INT2/4/6/8 using NOR-based leading-zero checks. The fat lane enables only the matching sub-multiplier. Includes a baseline 8×8 MAC accelerator for comparison, testbenches and VCD power traces. |
| [`int8_operand_isolation/`](int8_operand_isolation/) | The same INT8 design, extended with operand isolation (data gating) on the inactive sub-multipliers. |
| [`final_area_power_metrics/`](final_area_power_metrics/) | Summary plots of area and power for the baseline, mixed-precision and operand-isolation designs. |
| [`nova_testing/`](nova_testing/) | A SystemVerilog systolic-array MAC/PE with a 2-bit `mode` input (8/6/4/2-bit) that applies an operand-isolation mask. Benchmarked at 2×2 to 8×8 array sizes against a baseline. |

---

## Flow

```
Param-1-7B weights/activations (BF16)
        │
        ├─► Python analysis ── σ-threshold bucketing per 16-wide tile
        │                       └─► ALU-demand histograms, perplexity
        │
        └─► extract_hardware_vectors.py
                 BF16 → per-tile INT8 + scales (.hex)
                        │
                        ▼
            Verilog testbench ($readmemh) ── iverilog/vvp ── VCD
                        │
                        ▼
            Yosys synthesis (area) + VCD switching activity (power)
```

### Precision tags

The hardware uses a 2-bit tag per operand:

| Tag | INT8 designs (`int8_core_extractor`) | INT16 designs (`lzd_precision_tagger`) |
|---|---|---|
| `00` | INT2 (\|w\| ≤ 3) | INT2 |
| `01` | INT4 (\|w\| ≤ 15) | INT4 |
| `10` | INT6 (\|w\| ≤ 63) | INT8 |
| `11` | INT8 | INT16 |

---

## Running

### Software analysis

You need a CUDA GPU with about 64 GB of host RAM.

```bash
pip install torch transformers==4.53.3 accelerate datasets zstandard matplotlib
cd global_model_analysis
python3 final_alu_dist.py        # or joint_dist.py, run_type*/...
# On a SLURM cluster:
sbatch job.sh
```

### Hardware simulation

Requires [Icarus Verilog](https://github.com/steveicarus/iverilog) and [Yosys](https://github.com/YosysHQ/yosys). For example, for the INT8 fat-MAC accelerator:

```bash
cd hardware_for_int8
python3 extract_hardware_vectors.py          # real_*_bf16.hex → mem_*_int8.hex + mem_scales.hex
iverilog -o sim_accel.vvp tb_accelerator_eda.v
vvp sim_accel.vvp                            # writes accelerator_power.vcd
iverilog -o sim_base.vvp tb_baseline_eda.v
vvp sim_base.vvp                             # writes baseline_power.vcd
```

For synthesis and area numbers:

```bash
cd power_metrics/verilog_files
yosys -s synth_metrics.ys
```

For the systolic-array experiments in `nova_testing/`, compile with `iverilog -g2012`. The testbench writes the output VCD to a fixed name, so update the name in the testbench for each array size.
