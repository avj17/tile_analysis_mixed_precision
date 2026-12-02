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
| [`nova_testing/`](nova_testing/) | October version of the unified 8×8 systolic array. The MAC/PE takes a 2-bit `mode` input (INT8/6/4/2) that applies an operand-isolation mask. VCDs are named by precision (`sysarray_unified_8x8.vcd` = INT8 mode, …). Report: [`nova_testing.pdf`](nova_testing.pdf). **Superseded by `mixed_precision/`**: its tile-done flag network fails on back-to-back tiles. |
| [`mixed_precision/nova_testing_v2/`](mixed_precision/nova_testing_v2/) | Corrected (v2) array used in NOVA4. The MAC is unchanged; the PE and array now forward a row flag east and a column flag south and OR them. Includes self-checking testbenches, `scripts/run_all.sh` (all checks + power VCDs), the Genus script `scripts/run_v2_array.tcl`, the NOVA4 integration patch, and `review.md`. Reports: [`main.tex`](main.tex) (the report with the final synthesis results; compile in Overleaf) and `NOVA4_mixed_precision_verification.pdf` (proofs and SoC integration). |

---

## Key results: unified operand-isolated 8×8 array (v2)

One fixed 8-bit array runs INT8/6/4/2 by MSB-aligning k-bit operands and masking the unused LSBs before the MAC pipeline. Synthesised with Cadence Genus 25.10 in TSMC 65 nm LP (`tcbn65lptc`) at 100 MHz, with power from 10,000-cycle real weight/activation traces. Full write-up in [`main.tex`](main.tex), the LaTeX source of the report.

| Mode | Dynamic power | Savings vs. INT8 | October v1 savings | Hardwired array (ideal) |
|---|---|---|---|---|
| INT8 (`mode=11`) | 26.39 mW | — | — | 26.58 mW |
| INT6 (`mode=10`) | 20.70 mW | **−21.6%** | −21.3% | 18.61 mW |
| INT4 (`mode=01`) | 15.44 mW | **−41.5%** | −41.2% | 12.28 mW |
| INT2 (`mode=00`) | 10.75 mW | **−59.3%** | −59.0% | 8.02 mW |

| | Hardwired 8-bit | Unified v1 (Oct.) | **Unified v2 (Dec.)** |
|---|---|---|---|
| Cells | 35,264 | 36,095 | **36,224** |
| Area (µm²) | 156,072.96 | 156,927.24 | **157,800.96** (+1.1% vs. hardwired, +0.56% vs. v1) |
| Timing slack @ 10 ns | 6,589 ps | 6,589 ps | **6,589 ps** (no degradation) |
| Correct on back-to-back tiles | — | No (columns 1–7) | **Yes** |

Full details, history and open items: [`REVIEW.md`](REVIEW.md).

Functional verification of v2 (Icarus Verilog): 107,957 exhaustive MAC checks across all modes, 64/64 exact outputs per mode on a single tile, and 8/8 runs of 300 back-to-back random tiles with stalls (19,200 checks each). All pass.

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

### Unified 8×8 array (`mixed_precision/nova_testing_v2/`): full flow

This is every command used to verify the array and get the final numbers. [`REVIEW.md`](REVIEW.md) has the background, the results and the problems hit along the way.

**1. Local: correctness and power VCDs (Icarus Verilog ≥ 12, Python 3)**

```bash
cd mixed_precision/nova_testing_v2
cp ../../nova_testing/real_*_int?.hex .        # power stimulus (from nova_testing/generate_datasets.py)
chmod +x scripts/*.sh
./scripts/run_all.sh correctness               # ~1-2 min, must end with "ALL CHECKS PASSED"
./scripts/run_all.sh power                     # ~2.5 min: sysarray_v2_{8x8,6x6,4x4,2x2}.vcd (~100-160 MB each)
gzip -k sysarray_v2_*.vcd                      # ~130 MB total, for transfer and for git
```

In the VCD names, `8x8`, `6x6` and so on mean INT8, INT6, …: they are precision modes, not array sizes.

**2. Copy to the Genus server (sarcs1)**

```bash
ssh sarcs@10.1.73.64 'mkdir -p ~/Documents/nova_testing_v2'
scp rtl/mac.sv rtl/pe.sv rtl/array.sv scripts/run_v2_array.tcl sysarray_v2_*.vcd.gz \
    sarcs@10.1.73.64:~/Documents/nova_testing_v2/
```

**3. On sarcs1: synthesise once, then annotate each precision's VCD**

```bash
cd ~/Documents/nova_testing_v2
gunzip -f sysarray_v2_*.vcd.gz

# array.sv defaults to 4x4. Set it to 8x8 (do NOT use elaborate -parameters, see below)
sed -i 's/parameter int ROWS *= *4/parameter int ROWS       = 8/; s/parameter int COLS *= *4/parameter int COLS       = 8/' array.sv
grep -n "parameter int ROWS\|parameter int COLS" array.sv     # both must say 8

rm -f power_v2_*.txt area_v2.txt timing_v2.txt sysarray_v2_netlist.v
genus -f run_v2_array.tcl | tee genus_v2.log
```

**4. On sarcs1: read the results**

```bash
grep -m1 "^sysarray" power_v2_8x8.txt power_v2_6x6.txt power_v2_4x4.txt power_v2_2x2.txt   # leakage / dynamic / total (nW)
head -n 14 area_v2.txt                       # must list row[7].col[7]; total ~157,801 um^2
grep -A3 "Timing slack" timing_v2.txt        # 6,589 ps
grep -A3 "Asserted sequential" genus_v2.log  # ~96.6% of flops annotated from the VCD
```

**Genus pitfalls**

- **`array.sv` defaults to 4×4.** With a plain `elaborate sysarray`, Genus builds 16 PEs (9,024 cells, 39,116 µm², about 6.5 mW at INT8). Check that the area report reaches `row[7].col[7]`.
- **Don't use `elaborate sysarray -parameters {8 8 8 32 3}`.** It renames the design (`sysarray_ROWS8_…`), which breaks the `/designs/sysarray/subdesigns/` path in the TCL's `execute_jobs` workaround, and `syn_map` segfaults.
- **The VCD scope is `tb_sysarray_power/uut`.** The October bench used `tb_sysarray_baseline/uut`. With the wrong scope, Genus silently uses default toggle rates.
- **`TUI-94` warnings on `a_out` are harmless.** They come from the forwarding outputs of the east-edge PEs, which connect to nothing.

**5. Report**

[`main.tex`](main.tex) is the report source, with the final numbers, figures and the compiler–hardware contract. Compile it in Overleaf.

Raw `.vcd` files are git-ignored because they exceed GitHub's 100 MB limit. Each one is committed compressed as `.vcd.gz`; restore it with `gunzip -k <file>.vcd.gz`.
