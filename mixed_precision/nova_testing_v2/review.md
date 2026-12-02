# nova_testing_v2 — review and re-run guide

This folder follows up `nova_testing/` and the October report
(`nova_testing.pdf`). It holds the array that NOVA4 now ships, the
testbenches that check it, and the steps to re-measure area and power.
The full write-up, with the maths and every run, is
`report/nova_mp_verification.pdf`.

**Verdict in one paragraph.** The operand-isolated MAC from October is
correct in all four precisions: every k-bit pair was checked exhaustively,
and a proof is in report §2. It is kept here **unchanged**. The array and PE
around it were not. Their tile-done flag network only works when there is a
single tile, and the v1 accuracy bench could not have run, because it never
drives `ce`. Put into NOVA4, that array returned wrong results in columns 1–7
and hung every GEMM and convolution, even at INT8. The fix restores NOVA4's
flag network and adds the `mode` port. It costs **2 flip-flops and 1 OR gate
per PE** (+0.27 % cells), and the critical path is unchanged. Area and timing
should reproduce. The **dynamic-power savings should come out a few points
smaller** (≈ −20 / −38 / −55 % instead of −21 / −41 / −59 %), because the
October stimulus never restarted 56 of the 64 accumulators (§7).

---

## 1. Folder layout

```
nova_testing_v2/
├── review.md                      this file
├── rtl/
│   ├── mac.sv                     October operand-isolated MAC, byte-identical to nova_testing/mac.sv
│   ├── pe.sv                      FIXED: forwards both flags, dd = a_nd | b_nd, + mode port
│   └── array.sv                   FIXED: row flag east, column flag south, + mode broadcast
├── tb/
│   ├── tb_mac_mp.sv               MAC alone: exhaustive per mode + junk LSBs + chains + §5 vectors
│   ├── tb_sysarray_accuracy.sv    v2 of the October accuracy bench (one 8x8 tile per mode)
│   ├── tb_sysarray_mp.sv          300 back-to-back random tiles per mode, stalls, clean/junk LSBs
│   └── tb_sysarray_power.sv       v2 of tb_sysarray_baseline.sv (same data, NOVA4 flag protocol)
├── scripts/
│   ├── run_all.sh                 every check + the four power VCDs (Icarus)
│   └── vcd_toggles.py             switching activity per register group from any VCD
├── report/
│   ├── nova_mp_verification.pdf   the report
│   └── nova_mp_verification.tex   its source (needs ../rtl and ../nova4)
└── nova4/
    ├── nova4_mixed_precision.patch   the whole NOVA4 change (RTL + SoC test cases)
    ├── integration_only.diff         decode / wiring only (nova_conv_ctrl, nova_accel, im2col)
    └── mac_mp_tb.sv, mesh_mp_tb.sv   the NOVA4-tree versions of the benches
```

## 2. What changed relative to `nova_testing/`

| file | v1 (`nova_testing/`) | v2 (here) | why |
| --- | --- | --- | --- |
| `mac.sv` | operand-isolated MAC | **same file** | it is correct (report §2, run R1) |
| `pe.sv` | forwards one flag `dd` south | forwards `a_new_data` east and `b_new_data` south; `dd = a_nd \| b_nd` | NOVA4's belts skew the flags by row and column (report §3) |
| `array.sv` | `dd[0][c] = a_new_data[0] & b_new_data[c]` | each PE gets its row flag after `c` hops and its column flag after `r` hops | the AND is never true for `c ≥ 1`, so 7 of 8 columns never flip their bank |
| `tb_sysarray_accuracy.sv` | `ce` undriven; `new_data` held high on every element; `signed [..]` declarations without `logic`; 2-bit test used only {−1,0,1} | `ce = 1`; one-cycle flag after the last element; full k-bit range; legal SV | v1 cannot pass on any array (Icarus: `ce = x`, so `if (ce)` never fires) |
| `tb_sysarray_baseline.sv` → `tb_sysarray_power.sv` | flags at `(i+r)%16==15` / `(i+c)%16==15` | one tile per 16 slots, flag skewed like the data; `+ORIG_FLAGS` restores v1 | v1's pattern only exercised column 0's bank logic |

The port list of `sysarray` is **unchanged**, so any existing bench or
synthesis wrapper still connects.

## 3. Install

```bash
cd tile_analysis_mixed_precision
cp -r <this folder> nova_testing_v2
cp nova_testing/real_*_int?.hex nova_testing_v2/     # 8 files, power stimulus
chmod +x nova_testing_v2/scripts/*.sh
```

Requires Icarus Verilog ≥ 12 (`iverilog -g2012`) and Python 3. Verilator ≥ 5
also works with `--binary --timing`.

## 4. Re-run correctness (≈ 2 minutes)

```bash
cd nova_testing_v2
./scripts/run_all.sh correctness
```

Expected output, abridged:

```
== 1. MAC alone: exhaustive in every mode ==
T1 mode=11 k=8 : 65536 aligned pairs, PASS        (… T1–T3 for k = 6, 4, 2 …)
T4 co-design readme sanity vectors: PASS
MAC MP CHECK PASSED  (107957 checks, 0 errors)
== 2. 8x8 array, one tile per mode (the paper's accuracy test, fixed) ==
8-bit (mode=11): 64/64 outputs exact (raw = 2^0 x gold)  PASS
6-bit (mode=10): 64/64 outputs exact (raw = 2^4 x gold)  PASS
4-bit (mode=01): 64/64 outputs exact (raw = 2^8 x gold)  PASS
2-bit (mode=00): 64/64 outputs exact (raw = 2^12 x gold)  PASS
== 3. 8x8 array, 300 back-to-back random tiles per mode, clean and junk LSBs ==
MESH MP CHECK k=8 PASSED  (300 tiles, 19200 checks, …)     × 8 runs
ALL CHECKS PASSED
```

**Re-checking the bug yourself.** Compile bench 3 against the v1 array:

```bash
iverilog -g2012 -o v1.vvp ../nova_testing/mac.sv ../nova_testing/pe.sv ../nova_testing/array.sv tb/tb_sysarray_mp.sv
vvp -n v1.vvp +KBITS=8 +NTILES=150      # -> MESH MP CHECK k=8 FAILED, ~8400 of 9600 mismatches
```

Bench 2 passes on the v1 array too. A single tile cannot expose the bug,
which is why the October runs did not see it.

## 5. What each check proves

| bench | proves | would catch |
| --- | --- | --- |
| `tb_mac_mp` T1 | raw = 2^(2s)·A·B for **every** k-bit pair; `>>> 2s` is exact | wrong product, sign handling, mode decode |
| `tb_mac_mp` T2 | the mask zeroes exactly the s LSBs (it is a floor) | a wrong mask; aligned data alone **cannot** catch it |
| `tb_mac_mp` T3 | 600-long dot products accumulate exactly, with bank flips | accumulator / ping-pong errors |
| `tb_sysarray_accuracy` | the mesh skew + MAC + bank 0 for one tile, all modes | dataflow / skew errors |
| `tb_sysarray_mp` | back-to-back tiles, random stalls, the bank of every tile, clean and junk LSBs | flag-network errors (the v1 bug), stall handling |

## 6. Regenerate the power stimulus

```bash
./scripts/run_all.sh power            # 4 VCDs: sysarray_v2_{8x8,6x6,4x4,2x2}.vcd, ~200 MB each
# CYCLES=2000 ./scripts/run_all.sh power   for a quick look
```

Options of `tb_sysarray_power.sv`: `+BITS=8|6|4|2`, `+CYCLES=n`, `+VCD`,
and `+ORIG_FLAGS` (the v1 flag pattern; to reproduce the October condition
exactly, run it with the v1 array from `../nova_testing`). The VCD scope of the array is
`tb_sysarray_power.uut` (it was `tb_sysarray_baseline.uut`). Update the
`read_vcd -vcd_scope` / `-module` argument in your Genus script.

`scripts/vcd_toggles.py` prints flip-flop toggles per group (operand
pipeline, forwarding, accumulator, flags) from any of these VCDs or from
the October ones. Use it to sanity-check a Genus result before you trust it.

**Keep `rtl/mac.sv` (scalar `a_pipe0`, `acc0`, …).** Icarus does not dump
unpacked arrays to VCD. NOVA4's own generic MAC keeps its pipeline and
accumulators in arrays (`a_pipe[0:1]`, `acc[0:1]`), so with Icarus those
flops would be missing from the VCD and Genus would fill them with default
activity. The two MACs behave identically at `MAC_STAGES = 3`.

## 7. Will the power and area numbers come out the same?

**Area and timing: yes, to within about 0.3 %.**

| | v1 PE (Oct.) | v2 PE | Δ |
| --- | --- | --- | --- |
| Yosys generic cells / PE | 1,118 | 1,121 | +3 (+0.27 %) |
| flip-flops / PE | 111 | 113 | +2 (`a_nd_out`, `b_nd_out` replace `dd_reg`) |
| MAC | 1,106 | 1,106 | identical file |
| critical path | `b_pipe1 → mul → add → acc1` | same | the flag logic is off this path |

For the full 8×8 array, expect roughly +64 to +128 flip-flops and +64 OR
gates on 36,095 cells. Genus should report about 157.3–157.7 k µm²
(+0.2–0.5 %) against 156,927 µm², with the same 6,589 ps slack.

**Dynamic power: close, but not identical. The savings shrink by a few
points.** Measured flip-flop toggles under the identical 10,000-cycle real
traces (Verilator toggle coverage, confirmed with `vcd_toggles.py` on your
October VCDs):

| | INT8 | INT6 | INT4 | INT2 |
| --- | ---: | ---: | ---: | ---: |
| A: v1 array, v1 flags (October) | 19.81 M | 14.85 M (−25.0 %) | 9.81 M (−50.5 %) | 4.73 M (−76.1 %) |
| C: v2 array, v2 flags | 21.49 M | 16.56 M (−23.0 %) | 11.50 M (−46.5 %) | 6.11 M (−71.6 %) |
| operand + forwarding toggles | identical | identical | identical | identical |

Why: under the v1 bench only column 0 ever flipped banks. The other 56
PEs summed all 10,000 products into one accumulator and never restarted.
In v2 every PE starts a new tile every 16 cycles, as NOVA4 really runs,
so the accumulator high bits and the two flag flops per PE toggle more.

Scaling the published savings by the ratio of the proxy savings:

| | INT8 | INT6 | INT4 | INT2 |
| --- | ---: | ---: | ---: | ---: |
| October (published) | 26.12 mW | −21.3 % | −41.2 % | −59.0 % |
| **expected v2** | a few % higher | **≈ −19.6 %** | **≈ −37.9 %** | **≈ −55.5 %** |

These are estimates. Toggles ignore capacitance, glitching and the clock
tree, so only Genus settles it. If Genus lands within ±3 points of the
expected row, everything is consistent.

Do not use `+ORIG_FLAGS` on the v2 array as a baseline. On the corrected
network the v1 pattern flips most PEs twice per 16 cycles at unrelated
times: 22.0 M flop toggles at INT8, 6.2 M of them in the accumulators
against 4.5 M in October. The October baseline is row A: the v1 array
with the v1 flags.

### Steps to re-measure in Genus

1. Same library and setup as October: `tcbn65lptc`, 10 ns, NCCOM,
   `auto_ungroup none`.
2. `read_hdl -sv rtl/mac.sv rtl/pe.sv rtl/array.sv`, then
   `elaborate sysarray -parameters {8 8 8 32 3}`, synthesise as before.
3. Record area and timing (expect the table above).
4. For each k, run `read_vcd sysarray_v2_<k>x<k>.vcd -vcd_scope tb_sysarray_power.uut`
   and `report_power`.
5. Optionally repeat with VCDs from `+ORIG_FLAGS` to separate the
   stimulus effect from the hardware effect.
6. Check that the annotation coverage reported by `read_vcd` is close
   to 100 % of the flops. If it is not, see the Icarus note in §6.

## 8. Review: open items and recommendations

- **The October MAC needs no change.** The research array/PE should not be
  used outside a bench that pre-skews a single tile.
- **NOVA4 integration (done, uncommitted on `feature/compiler-mp_new`):**
  - The precision code rides in `nv.cfg.shape rs2[19:18]` /
    `nv.matmul rs2[11:10]`, with 0 = INT8 as the safe default.
  - `nova_conv_ctrl` decodes it, and `arr_mode = ~code` keeps this MAC's
    `11 = INT8` table.
  - Commands are decoded only when the accelerator is idle, and the array is
    cleared at each launch, so one launch always runs at one mode.
  - Verified with 25/25 SoC `make matmul` cases (10 of them mixed precision),
    the ECG model, and a new ResNet-8 with a real INT4 launch.
- **Missing for real power savings in compiled models:** requant writing
  k-bit, MSB-aligned activations (`rs2[21:20]` / `rs2[13:12]`). Until it
  exists, hidden activations are 8-bit and a layer runs at INT8 mode unless
  its input is already low-bit.
- **Bench hygiene for the future:**
  - Always drive `ce`.
  - Test back-to-back tiles.
  - Include junk-LSB stimulus: it is the only stimulus that catches a wrong
    mask or an unconnected `mode`.
  - Declare multi-dimensional outputs as `wire` (Icarus).
  - Dump scalar register names for power.
