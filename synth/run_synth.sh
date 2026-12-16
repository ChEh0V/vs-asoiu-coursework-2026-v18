#!/bin/sh
# run_synth.sh — синтез SoC с прошивкой крестиков-ноликов.
#  1) Yosys, Xilinx Artix-7 (xc7): занимаемые ресурсы LUT / FF / BRAM;
#  2) Yosys + nextpnr, Lattice iCE40 HX8K: размещение, трассировка и Fmax
#     (для Artix-7 открытой трассировки нет, Fmax там считает только Vivado).
set -e
cd "$(dirname "$0")"
mkdir -p out
SRC="../rtl/alu.v ../rtl/register_file.v ../rtl/program_counter.v ../rtl/win_detect.v \
     ../rtl/control_unit.v ../rtl/cpu_core.v ../rtl/memory_top.v ../rtl/mmio.v ../rtl/soc_top.v fpga_top.v"

echo "== Yosys: Artix-7 =="
yosys -q -l out/xc7.log -p "read_verilog -I../rtl $SRC; synth_xilinx -family xc7 -top fpga_top -flatten; \
    tee -o out/xc7_stat.txt stat" >/dev/null
sed -n '/Number of cells/,/^$/p' out/xc7_stat.txt | head -40 | tee out/xc7_summary.txt

echo "== Yosys + nextpnr: iCE40 HX8K =="
yosys -q -l out/ice40.log -p "read_verilog -I../rtl $SRC; synth_ice40 -top fpga_top -flatten -json out/ice40.json; \
    tee -o out/ice40_stat.txt stat" >/dev/null
nextpnr-ice40 --hx8k --package ct256 --json out/ice40.json --asc out/ice40.asc \
    --pcf-allow-unconstrained --freq 50 --seed 1 --report out/ice40_report.json \
    > out/nextpnr.log 2>&1
sed -n '/Device utilisation/,/^Info: *$/p' out/nextpnr.log | head -12 | tee out/ice40_summary.txt
grep -E "Max frequency" out/nextpnr.log | tail -1 | tee -a out/ice40_summary.txt
