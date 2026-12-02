#!/usr/bin/env bash
# run_all.sh -- rerun every check on the NOVA4 mixed-precision array with
# Icarus Verilog (iverilog -g2012), then produce the power-stimulus VCDs.
#
#   cd nova_testing_v2 && ./scripts/run_all.sh            # everything
#   ./scripts/run_all.sh correctness                      # skip the VCDs
#   CYCLES=2000 ./scripts/run_all.sh power                # shorter VCDs
#
# Needs: iverilog >= 12, python3. The power step needs the real_*_int?.hex
# files next to it (copied from ../nova_testing, or regenerated with
# generate_datasets.py).
set -euo pipefail
cd "$(dirname "$0")/.."
WHAT=${1:-all}
CYCLES=${CYCLES:-10000}
RTL="rtl/mac.sv rtl/pe.sv rtl/array.sv"
mkdir -p build logs
fail=0

run() {   # name, files..., -- plusargs...
  local name=$1; shift
  local files=(); while [ "$1" != "--" ]; do files+=("$1"); shift; done; shift
  iverilog -g2012 -o build/$name.vvp "${files[@]}" 2> >(grep -v 'out of bounds' >&2)
  vvp -n build/$name.vvp "$@" | tee logs/$name.log | grep -E 'PASS|FAIL|MISMATCH' || true
  if grep -qE 'FAIL' logs/$name.log; then fail=1; fi
}

if [ "$WHAT" = all ] || [ "$WHAT" = correctness ]; then
  echo "== 1. MAC alone: exhaustive in every mode =="
  run mac rtl/mac.sv tb/tb_mac_mp.sv --
  echo "== 2. 8x8 array, one tile per mode (the paper's accuracy test, fixed) =="
  run accuracy $RTL tb/tb_sysarray_accuracy.sv --
  echo "== 3. 8x8 array, 300 back-to-back random tiles per mode, clean and junk LSBs =="
  iverilog -g2012 -o build/stream.vvp $RTL tb/tb_sysarray_mp.sv 2> >(grep -v 'out of bounds' >&2)
  for k in 8 6 4 2; do for j in 0 1; do
    vvp -n build/stream.vvp +KBITS=$k +JUNK=$j +NTILES=300 | tee logs/stream_k${k}_j$j.log | grep -E 'MESH MP|mismatches'
    grep -q PASSED logs/stream_k${k}_j$j.log || fail=1
  done; done
fi

if [ "$WHAT" = all ] || [ "$WHAT" = power ]; then
  echo "== 4. power stimulus: VCD per precision ($CYCLES cycles) =="
  for f in real_activations_int8.hex real_weights_int8.hex; do
    [ -f "$f" ] || { echo "missing $f -- copy real_*_int?.hex from ../nova_testing"; exit 1; }
  done
  iverilog -g2012 -o build/power.vvp $RTL tb/tb_sysarray_power.sv 2> >(grep -v 'out of bounds' >&2)
  for k in 8 6 4 2; do
    vvp -n build/power.vvp +BITS=$k +CYCLES=$CYCLES +VCD | grep tb_sysarray_power
  done
  echo "== 5. switching activity in the array (proxy, not power) =="
  python3 scripts/vcd_toggles.py sysarray_v2_8x8.vcd sysarray_v2_6x6.vcd sysarray_v2_4x4.vcd sysarray_v2_2x2.vcd \
    | tee logs/toggles.txt
fi

[ $fail = 0 ] && echo "ALL CHECKS PASSED" || { echo "SOME CHECKS FAILED -- see logs/"; exit 1; }
