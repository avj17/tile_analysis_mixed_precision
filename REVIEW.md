# Review: Unified Operand-Isolated 8×8 Systolic Array

This file collects everything about the mixed-precision systolic array in one place. It covers the design, the compiler–hardware split, the bug that was fixed, verification, synthesis results, every command used, the problems hit during the re-run, and open items. The report [`main.tex`](main.tex) has the polished version of the results. This file also holds what the report leaves out.

Last updated: December 2, 2026.

---

## 1. Summary

- One fixed 8-bit 8×8 output-stationary systolic array runs INT8, INT6, INT4 and INT2.
- The compiler places k-bit operands in the top k bits of the byte (MSB alignment). In each MAC, an AND mask zeroes the unused low bits before the first pipeline register.
- **It is functionally correct in every mode:** 107,957 exhaustive MAC checks, plus 8 runs of 300 back-to-back tiles with random stalls. Everything passes.
- **Synthesis** (Cadence Genus 25.10, TSMC 65 nm LP `tcbn65lptc`, 100 MHz):

| | Value |
|---|---|
| Area | 157,800.96 µm², +1.11% vs. the hardwired 8-bit array |
| Cells | 36,224, +2.72% vs. hardwired |
| Timing slack | 6,589 ps, the same as hardwired; critical path 3,411 ps |
| Dynamic power INT8 / INT6 / INT4 / INT2 | 26.39 / 20.70 / 15.44 / 10.75 mW |
| Savings vs. INT8 | **−21.6% / −41.5% / −59.3%** |

---

## 2. How the design works

### 2.1 MSB alignment and masking

For precision k ∈ {8, 6, 4, 2}, let s = 8 − k.

- A k-bit signed value A goes on the 8-bit bus as Ã = A·2^s, i.e. the value in the top k bits with zeros below. For INT4, a weight is sent as `wwww_0000`.
- The mask is `0xFF << s`. The MAC computes on `a & mask`.

| mode[1:0] | Precision | Mask | Active partial products | Frozen | Output scale |
|---|---|---|---|---|---|
| `11` | INT8 | `1111_1111` | 64/64 | 0% | ≫ 0 |
| `10` | INT6 | `1111_1100` | 36/64 | 43.75% | ≫ 4 |
| `01` | INT4 | `1111_0000` | 16/64 | 75% | ≫ 8 |
| `00` | INT2 | `1100_0000` | 4/64 | 93.75% | ≫ 12 |

**Why the result is exact:**
- Ã·B̃ = 2^(2s)·A·B, and |Ã·B̃| ≤ 2^14, which fits the 16-bit signed product.
- For tiles up to 576 elements, |acc| < 2^23.2, so the 32-bit accumulator never overflows.
- On aligned data the mask changes nothing. It rounds any byte down to a multiple of 2^s, so if junk bits arrive in the low positions, they are cleared.

**Mixed widths (e.g. W4A8):** each operand is aligned by its own shift. The mode must be that of max(k_w, k_a); a narrower mode would erase real bits of the wider operand.

**NOVA4 zero point:** NOVA4 stores a uint8 activation as `u ^ 0x80`, read as the signed value u − 128. A k-bit activation code stored as q·2^s stays a k-bit, MSB-aligned signed value, so the same arithmetic applies. The zero point becomes an aligned constant that the compiler absorbs into the bias.

### 2.2 Who does the shifting (compiler vs. hardware)

| Shift | Hardware? | Who does it |
|---|---|---|
| **Left shift** (aligning to the top bits) | **None** | The compiler stores and sends values already aligned, e.g. INT4 weight `wwww_0000`. |
| **Right shift** (undoing the 2^n scale on the accumulator) | **Nothing new.** It uses the shifter the requantiser already has for INT8. | The compiler programs a larger shift: bias b → b·2^n, shift t → t + n, with n = s_w + s_a. This is exact, with no extra rounding. |
| **AND mask** | **Yes, the only new datapath hardware** | Each MAC, before `a_pipe0`/`b_pipe0`. |

The requantiser sits outside `sysarray`, so it isn't in the synthesised area or power numbers at all.

**Real cost of this scheme:** an INT4 value still takes a full byte in SRAM and on the forwarding belts. The zero bits don't toggle, so the power cost is small, but the 2× storage and bandwidth saving of packing two INT4 values per byte is lost. Packing would need an unpacker, which isn't modelled here.

**Is the mask strictly needed?** If the compiler always sends clean zeros, the mask is redundant. It protects against junk low bits; the junk-LSB tests check exactly this. Removing it would save a little area at the cost of relying completely on the compiler.

### 2.3 Compiler–hardware contract (also Table "contract" in the report)

| The compiler promises | The hardware promises |
|---|---|
| **MSB alignment:** each k-bit operand is sent as A·2^(8−k), with zero low bits. | **Exact arithmetic** in every mode; no 32-bit overflow for tiles ≤ 576 elements. |
| **One mode per launch,** set via the CSR before the launch; max(k_w, k_a) for mixed widths. | **The mode is stable for a whole launch:** commands are decoded only when idle, and the array is cleared at each launch. |
| **Output scale folded into requant:** b·2^n and t + n. | **LSB isolation:** the mask clears junk low bits before the pipeline. |
| **Tile framing:** a one-cycle tile-done flag, skewed like the data; tiles may be back-to-back. | **Correct bank switching** at each PE's own tile boundary, including under stalls. |
| **Hidden activations stay 8-bit** until the requantiser can write k-bit outputs. | **No timing cost:** 6,589 ps slack in every mode. |

### 2.4 Array and PE

- **Dataflow:** activations enter from the west, skewed r cycles for row r. Weights enter from the north, skewed c cycles for column c. All 64 PEs stay active in every mode.
- **Ping-pong accumulators:** `acc0`/`acc1` are 32-bit each. While one bank accumulates the current tile, the other holds the finished tile for a full tile period and is read out through `rd_phase`.
- **Tile-done flags:** the row flag `a_new_data` moves east and the column flag `b_new_data` moves south. Both reach PE[r][c] at T + B + r + c, with that PE's last operands. The PE computes `dd_in = a_nd_in | b_nd_in`, which goes through `dd_pipe0/1` and switches the bank.
- **Per-PE cost of the flag network:** 2 flip-flops (`a_new_data_out`, `b_new_data_out`) and 1 OR gate.
- **Mode encoding in NOVA4:** the instruction field code is (8 − k)/2, where 0 = INT8 is the safe default. `arr_mode = ~code` keeps the array's table (`11` = INT8). The field is `nv.cfg.shape rs2[19:18]` or `nv.matmul rs2[11:10]`, decoded in `nova_conv_ctrl`.

---

## 3. The bug that was fixed (October array → final array)

The report presents only the final design. This is the history behind it.

- **The October array (`nova_testing/array.sv`)** computed `dd[0][c] = a_new_data[0] & b_new_data[c]` and sent it south only. With skewed flags, `a_new_data[0]` is high only at T + B and `b_new_data[c]` only at T + B + c. So the AND is always 0 for c ≥ 1: **columns 1–7 never switched accumulator banks.**
- **Measured:** with back-to-back tiles, column 0 was always right and columns 1–7 were wrong on every tile (about 87% of outputs). Inside NOVA4, every GEMM and convolution hung, even at INT8.
- **Why the October tests missed it:** with a single tile after reset, a column that never switches simply keeps the tile in bank 0, and reading bank 0 gives the right answer. Also, the October `tb_sysarray_accuracy.sv` never drove `ce`. Under Icarus it stayed `x`, the mesh never advanced, and the bench could not pass on any array.
- **The fix (final `rtl/pe.sv`, `rtl/array.sv`):** NOVA4's own flag network, with the row flag east, the column flag south, and the two ORed in each PE. Plus the `mode` port and its broadcast. `mac.sv` is byte-identical to October.
- **To reproduce the bug:**
  ```bash
  cd mixed_precision/nova_testing_v2
  iverilog -g2012 -o v1.vvp ../../nova_testing/mac.sv ../../nova_testing/pe.sv ../../nova_testing/array.sv tb/tb_sysarray_mp.sv
  vvp -n v1.vvp +KBITS=8 +NTILES=150      # -> FAILED, ~8400 of 9600 mismatches
  ```

### Cost of the fix (October vs. final)

| | October (v1) | Final | Δ |
|---|---|---|---|
| Cells | 36,095 | 36,224 | +129 (+0.36%) |
| Area (µm²) | 156,927.24 | 157,800.96 | +873.72 (+0.56%) |
| Interior PE | 566 cells / 2,473.92 µm² | 568 cells / 2,486.52 µm² | +2 cells |
| Slack | 6,589 ps | 6,589 ps | 0 |
| Dynamic power, INT8 / INT6 / INT4 / INT2 (mW) | 26.12 / 20.56 / 15.37 / 10.71 | 26.39 / 20.70 / 15.44 / 10.75 | +1.0 / +0.7 / +0.5 / +0.4% |
| Savings vs. INT8 | −21.3 / −41.2 / −59.0% | −21.6 / −41.5 / −59.3% | 0.3 points better |
| Correct on back-to-back tiles | No | Yes | |

**Prediction vs. result:** `NOVA4_mixed_precision_verification.pdf` predicted from toggle counts that savings would shrink to about −19.6 / −37.9 / −55.5%. Instead they came out slightly better. The final bench restarts every accumulator once per tile, which adds accumulator toggles, but most of the dynamic power is in the multiplier and operand pipeline. The mask gates those identically in both versions, so the extra accumulator and flag activity barely moves the total.

---

## 4. Functional verification (Icarus Verilog 12, `-g2012`)

| # | Bench | What it checks | Checks | Result |
|---|---|---|---|---|
| R1 | `tb/tb_mac_mp.sv` | MAC alone, all modes: every k-bit pair (T1), junk-LSB bytes floored by the mask (T2), 40 random dot products with K ≤ 600 and bank flips (T3), co-design vectors (T4) | 107,957 | PASS, 0 errors |
| R2 | `tb/tb_sysarray_accuracy.sv` | 8×8 array, one tile per mode, full k-bit range | 4 × 64 | PASS, 64/64 exact per mode |
| R3 | `tb/tb_sysarray_mp.sv` | 300 back-to-back random tiles per mode, random stalls, clean and junk low bits | 19,200 per run × 8 runs | PASS 8/8 |
| P | `tb/tb_sysarray_power.sv` | 10,000-cycle real-trace power stimulus per mode | 4 VCDs | generated |

Exact expected raw outputs: raw = 2^0, 2^4, 2^8, 2^12 × gold for INT8/6/4/2.

### Switching activity of the power VCDs (`scripts/vcd_toggles.py`)

| Mode | Operand | Forwarding | Accumulator | Flags | All flops | vs. INT8 |
|---|---|---|---|---|---|---|
| INT8 | 10,156,928 | 5,078,464 | 5,813,801 | 437,319 | 21,486,512 | — |
| INT6 | 7,676,960 | 3,838,480 | 4,602,431 | 437,319 | 16,555,190 | −23.0% |
| INT4 | 5,150,752 | 2,575,376 | 3,338,308 | 437,319 | 11,501,755 | −46.5% |
| INT2 | 2,566,528 | 1,283,264 | 1,821,349 | 437,319 | 6,108,460 | −71.6% |

These match Table 2 of the NOVA4 verification PDF exactly, which confirms the stimulus is right. Toggles are a proxy and not power: they ignore capacitance, glitches and the clock tree.

---

## 5. Synthesis results

Setup: Cadence Genus 25.10, `tcbn65lptc`, NCCOM, balanced-tree wireload, 10 ns clock, `auto_ungroup none`, legacy power engine, `read_vcd -static`, 10,000-cycle real weight and activation traces.

### Stage 1: isolated hardwired MAC (October, unchanged)

| Metric | 8-bit | 6-bit | 4-bit | 2-bit |
|---|---|---|---|---|
| Cells | 460 | 382 | 325 | 336 |
| Area (µm²) | 2,080.08 | 1,767.24 | 1,522.08 | 1,337.04 |
| Dynamic power (µW) | 515.83 | 434.10 | 319.45 | 163.93 |
| Leakage (nW) | 99.62 | 82.64 | 68.46 | 48.58 |
| Slack (ps) | 6,494 | 7,010 | 7,373 | 7,301 |

### Stage 2: hardwired 8×8 arrays (October, unchanged)

| Metric | 8-bit | 6-bit | 4-bit | 2-bit |
|---|---|---|---|---|
| Cells | 35,264 | 31,648 | 28,096 | 26,912 |
| Area (µm²) | 156,072.96 | 134,150.40 | 114,992.64 | 100,949.76 |
| Per-PE cells / area | 553 / 2,459.52 | 496 / 2,111.76 | 440 / 1,807.20 | 421 / 1,582.56 |
| Per-MAC cells / area | 533 / 2,268.36 | 480 / 1,962.36 | 428 / 1,699.56 | 413 / 1,516.68 |
| Dynamic power (mW) | 26.58 | 18.61 | 12.28 | 8.02 |
| Leakage (µW) | 7.65 | 6.34 | 5.07 | 4.28 |
| Slack (ps) | 6,589 | 7,070 | 7,670 | 7,843 |
| Ideal reduction vs. 8-bit | — | −29.9% | −53.8% | −69.8% |

### Stage 3: unified operand-isolated 8×8 array (final, Dec 2, 2026)

| Metric | INT8 (`11`) | INT6 (`10`) | INT4 (`01`) | INT2 (`00`) |
|---|---|---|---|---|
| Cells | 36,224 (+2.72% vs. hardwired 8-bit) | | | |
| Area (µm²) | 157,800.96 (+1,728.00 / +1.11%) | | | |
| Interior PE | 568 cells / 2,486.52 µm²; MAC 548 cells / 2,295.36 µm² | | | |
| Slack | 6,589 ps (critical path 3,411 ps, `b_pipe1_reg[1]` → mul → add → `acc1_reg[30]`) | | | |
| Dynamic power (mW) | 26.39 | 20.70 | 15.44 | 10.75 |
| Leakage (µW) | 7.74 | 7.58 | 7.44 | 7.28 |
| Total power (mW) | 26.40 | 20.71 | 15.45 | 10.76 |
| Average per PE (mW) | ≈0.41 | ≈0.32 | ≈0.24 | ≈0.17 |
| Hardwired ideal (mW) | 26.58 | 18.61 | 12.28 | 8.02 |
| Flexibility "tax" (mW) | −0.19 | +2.09 | +3.16 | +2.73 |
| **Savings vs. INT8** | — | **−21.6%** | **−41.5%** | **−59.3%** |

Raw Genus `sysarray` rows (nW: leakage / dynamic / total):
```
power_v2_8x8.txt: 36224  7737.366  26388857.359  26396594.725
power_v2_6x6.txt: 36224  7582.497  20701761.466  20709343.964
power_v2_4x4.txt: 36224  7439.295  15441333.770  15448773.065
power_v2_2x2.txt: 36224  7280.256  10750321.466  10757601.722
```

**Where the flexibility tax comes from:**
- un-gated low-bit wires on the forwarding belts (`a_out`, `b_out`) before the mask;
- clock pin capacitance on all the 8-bit pipeline flops;
- the larger wire capacitance of the full 8×8 multiplier.

**Fixed floor:** 64 PEs × two 32-bit accumulators = 4,096 accumulator flops. This floor is why power and area never scale to zero as precision shrinks.

**Annotation:** 7,360 of 7,616 sequential outputs (96.6%) got activity from the VCD in every mode. That leaves 4 flops per PE unannotated; Genus probably split or renamed a few registers. They get default activity. The effect is small and the same in every mode, so the savings comparison holds.

---

## 6. What happened during the re-run (problems and fixes)

1. **First Genus run built a 4×4 array.** The final `array.sv` defaults to `ROWS = COLS = 4`, while the October one defaulted to 8. A plain `elaborate sysarray` gave 9,024 cells, 39,116.16 µm² and 6.53 mW at INT8, about a quarter of the expected values. The 4×4 savings (−21.1 / −41.7 / −58.7%) had the right trend but weren't usable.
2. **`elaborate sysarray -parameters {8 8 8 32 3}` segfaulted in `syn_map`.** The parameters rename the design to `sysarray_ROWS8_…`, and the TCL's `execute_jobs` override hard-codes `/designs/sysarray/subdesigns/$j`. The crash was in `condense_lflhs_in_parallel`, and no new reports were written; the old 4×4 reports were still on disk.
3. **The fix:** set the defaults to 8 with `sed` in the server copy of `array.sv`, keep `elaborate sysarray` with no parameters, and delete the stale reports before rerunning.
4. **VCD scope changed** from `tb_sysarray_baseline/uut` (October bench) to `tb_sysarray_power/uut`.
5. **`TUI-94` warnings** about undriven hierarchical pin `a_out` are harmless. They come from the east-edge PEs' forwarding outputs, which connect to nothing.
6. **`head -n 12 power_*.txt`** shows only the header. Use `grep -m1 "^sysarray"` to get the totals.

---

## 7. Every command used

### 7.1 Local machine

```bash
cd tile_analysis_mixed_precision/mixed_precision/nova_testing_v2
cp ../../nova_testing/real_*_int?.hex .
chmod +x scripts/*.sh
./scripts/run_all.sh correctness        # MAC, single tile, 8 streaming runs -> "ALL CHECKS PASSED"
./scripts/run_all.sh power              # 4 VCDs + toggle table (logs/toggles.txt)
gzip -k -f sysarray_v2_*.vcd

ssh sarcs@10.1.73.64 'mkdir -p ~/Documents/nova_testing_v2'
scp rtl/mac.sv rtl/pe.sv rtl/array.sv scripts/run_v2_array.tcl sysarray_v2_*.vcd.gz \
    sarcs@10.1.73.64:~/Documents/nova_testing_v2/
```

The original stimulus came from `nova_testing/generate_datasets.py`, which turns `real_weights.hex` and `real_activations.hex` into `real_*_int{8,6,4,2}.hex`. The power testbench MSB-aligns those values itself with its `align()` function, outside the DUT.

### 7.2 Server (sarcs1)

```bash
cd ~/Documents/nova_testing_v2
gunzip -f sysarray_v2_*.vcd.gz
sed -i 's/parameter int ROWS *= *4/parameter int ROWS       = 8/; s/parameter int COLS *= *4/parameter int COLS       = 8/' array.sv
grep -n "parameter int ROWS\|parameter int COLS" array.sv
rm -f power_v2_*.txt area_v2.txt timing_v2.txt sysarray_v2_netlist.v
genus -f run_v2_array.tcl | tee genus_v2.log

grep -m1 "^sysarray" power_v2_8x8.txt power_v2_6x6.txt power_v2_4x4.txt power_v2_2x2.txt
head -n 14 area_v2.txt
grep -A3 "Timing slack" timing_v2.txt
grep -A3 "Asserted sequential" genus_v2.log
```

### 7.3 Genus TCL (`scripts/run_v2_array.tcl`, as run)

```tcl
set_db common_ui false
set_attribute power_engine legacy /
set_attribute auto_super_thread false /
set_attribute super_thread_servers {} /
set_attribute auto_ungroup none /
catch { ::rc_st::fg::execute_jobs }
namespace eval ::rc_st::fg {
    proc execute_jobs {send_cmd pass jobs keep_order fg_func fg_defs args} {
        set all_defs $fg_defs
        foreach j $jobs {
            if {[string match "/designs/*" $j]} { lappend all_defs $j } else { lappend all_defs "/designs/sysarray/subdesigns/$j" }
        }
        if {[llength $all_defs] > 0} { $fg_func $all_defs }
    }
}
set_attribute library /home/sarcs/PDK/mybox-selected/Standard_Cell/core_cell_library/9-track/tcbn65lp_220a/FE/NLDM_extracted/TSMCHOME/digital/Front_End/timing_power_noise/NLDM/tcbn65lp_220a/tcbn65lptc.lib

read_hdl -sv {mac.sv pe.sv array.sv}
elaborate sysarray
create_clock -name clk -period 10 [get_ports clk]
syn_generic
syn_map
syn_opt
write_hdl > sysarray_v2_netlist.v

read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_8x8.vcd
report_power > power_v2_8x8.txt
read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_6x6.vcd
report_power > power_v2_6x6.txt
read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_4x4.vcd
report_power > power_v2_4x4.txt
read_vcd -static -vcd_module tb_sysarray_power/uut sysarray_v2_2x2.vcd
report_power > power_v2_2x2.txt

report_area > area_v2.txt
report_timing > timing_v2.txt
exit
```

The settings that matter:
- `set_db common_ui false` and `power_engine legacy` put Genus in the legacy UI, which this flow needs.
- `auto_ungroup none` keeps the module hierarchy, so VCD signals map one-to-one onto netlist registers.
- `-vcd_module` must match the testbench/DUT path inside the VCD.

---

## 8. Files

| Path | What |
|---|---|
| `mixed_precision/nova_testing_v2/rtl/{mac,pe,array}.sv` | Final RTL. `mac.sv` is identical to October; `pe.sv`/`array.sv` have the flag fix and the `mode` port. |
| `mixed_precision/nova_testing_v2/tb/` | `tb_mac_mp`, `tb_sysarray_accuracy`, `tb_sysarray_mp`, `tb_sysarray_power` |
| `mixed_precision/nova_testing_v2/scripts/` | `run_all.sh`, `vcd_toggles.py`, `run_v2_array.tcl` |
| `mixed_precision/nova_testing_v2/sysarray_v2_*.vcd.gz` | Power VCDs (gunzip before use) |
| `mixed_precision/nova_testing_v2/nova4/` | NOVA4 integration patch, plus the mesh/MAC testbenches for the NOVA4 tree |
| `mixed_precision/nova_testing_v2/review.md` | The original verification notes that came with the RTL |
| `mixed_precision/NOVA4_mixed_precision_verification.pdf` | Proofs, SoC integration, the 25/25 SoC tests, ECG and ResNet-8 runs |
| `main.tex` | Report source (Overleaf) |
| `nova_testing/`, `nova_testing.pdf` | October version and report (superseded) |

Raw `.vcd` files are git-ignored because they exceed GitHub's 100 MB limit; only `.vcd.gz` is committed.

---

## 9. Open items

1. **k-bit requantiser output is not implemented yet.** The output-precision field (`rs2[21:20]` / `rs2[13:12]`) is ignored, so hidden activations stay 8-bit. A layer only gets a real low-bit launch when its input is already low-bit, e.g. ResNet-8's 4-bit input layer. Until this exists, compiled models see little of the power saving.
2. **Weight packing:** INT4 and INT2 still use 8 bits of storage and bandwidth each. Packing would save memory but needs an unpacker; it would be worth measuring.
3. **Possibly drop the mask:** if the compiler guarantees clean low bits, the AND gates could go. Worth measuring the area saving against the loss of protection.
4. **The 3.4% of flops not annotated** from the VCD. This could be checked with `report_sdb_annotation` or by matching names in the netlist.
5. **Overleaf compile:** `main.tex` was edited without a local LaTeX install. Check the PE figure (Fig. 2) and the contract table after compiling.
6. **Statistics:** the power numbers come from one 10,000-cycle trace per mode. More traces or layers would give error bars.
