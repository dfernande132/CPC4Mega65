#!/bin/bash
# CPC4MEGA65 (v1.7, auditoria A2-17): simulacion del sistema completo (main.vhd entero) con
# Verilator. Es la herramienta que encontro los fallos de Pang, Burnin' Rubber, ALCON y Sonic
# en la v1.5/v1.6; hasta la v1.7 vivia en contenedores temporales y se perdio.
#
#   bash CORE/sim/fullsys/build.sh            -> $OUT/obj/Vfullsys (por defecto /tmp/cpc_fullsys)
#
# Pasos:
#   1. gen_main_fs.py: copia main.vhd con los tres modulos Verilog como componentes.
#   2. ghdl --synth: main.vhd y todo el VHDL propio -> main_syn.v; T80pa -> t80pa_ghdl.v.
#   3. Arreglos del Verilog generado: nombres escapados (\reg ), "cell" (palabra reservada).
#   4. verilator --cc con el Verilog del submodulo (motherboard, GA, CRTC, PSG, u765...) y
#      sim.cpp. YM2149.sv se copia cambiando "wire volTable = '{...}" por localparam (Verilator
#      5.0 no acepta ese inicializador en una red).
# Necesita GHDL >= 4 (mcode vale) y Verilator 5. Unos 10 min en el contenedor.
set -eu
CORE=${CORE:-$(cd "$(dirname "$0")/../.." && pwd)}
OUT=${OUT:-/tmp/cpc_fullsys}
HERE=$CORE/sim/fullsys
R=$CORE/Amstrad_MiSTer/rtl
mkdir -p "$OUT"; cd "$OUT"
W=$OUT/work; rm -rf "$W"; mkdir -p "$W"
G="ghdl -a --std=08 --workdir=$W -P$W -frelaxed -fsynopsys"

python3 -I "$HERE/gen_main_fs.py" "$CORE" "$OUT/main_fs.vhd"

ghdl -a --std=08 --workdir=$W -frelaxed --work=xpm "$CORE/sim/xpm_sim.vhd"
$G "$CORE/sim/xpm_sim.vhd"   # axi_fifo (de avm_fifo) tambien en work
for f in \
   ../M2M/QNICE/vhdl/tools.vhd ../M2M/vhdl/av_pipeline/video_modes_pkg.vhd \
   ../M2M/vhdl/tdp_ram.vhd ../M2M/vhdl/2port2clk_ram.vhd \
   vhdl/globals.vhd vhdl/cpc_csr_pkg.vhd vhdl/page_cache.vhd vhdl/cpc_plus_unlock.vhd \
   vhdl/cpc_plus_spr.vhd vhdl/cpc_plus_dma.vhd vhdl/cpc_plus.vhd vhdl/cpc_dan.vhd \
   vhdl/cpc_roms.vhd vhdl/cpc_sna.vhd vhdl/keyboard.vhd vhdl/floppy_phys.vhd \
   vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd \
   ../M2M/vhdl/memory/avm_fifo.vhd ../M2M/vhdl/qnice2hyperram.vhd vhdl/cpc_cart.vhd; do
   $G "$CORE/$f"
done
$G "$OUT/main_fs.vhd"
$G "$HERE/fullsys_top.vhd"
echo "fullsys: ghdl --synth fullsys_top (main + cpc_cart)"
ghdl --synth --std=08 --workdir=$W -P$W -frelaxed -fsynopsys \
   --out=verilog fullsys_top > main_syn.v 2> synth_main.log

# T80pa: la etiqueta "alu" de T80.vhd choca en el Verilog generado con la senal ALU_Q (alu_q)
WT=$OUT/work_t80; rm -rf "$WT"; mkdir -p "$WT"
sed 's/^\talu : T80_ALU/\tu_alu : T80_ALU/' "$R/T80/T80.vhd" > T80.vhd
for f in "$R/T80/T80_Pack.vhd" "$R/T80/T80_ALU.vhd" "$R/T80/T80_MCode.vhd" "$R/T80/T80_Reg.vhd" T80.vhd "$R/T80/T80pa.vhd"; do
   ghdl -a --std=08 --workdir=$WT -frelaxed -fsynopsys "$f"
done
echo "fullsys: ghdl --synth T80pa"
ghdl --synth --std=08 --workdir=$WT -frelaxed -fsynopsys --out=verilog T80pa 2> synth_t80.log | \
   sed 's/^module T80pa$/module T80pa_ghdl/' > t80pa_ghdl.v

for f in main_syn.v t80pa_ghdl.v; do
   perl -pi -e 's/([A-Za-z0-9_]*)\\([A-Za-z_][A-Za-z0-9_]*) /$1$2_v/g; s/\bcell\b/cell_v/g' $f
done
sed "s/^wire \[7:0\] volTable\[64\] = '{/localparam logic [7:0] volTable[64] = '{/" "$R/YM2149.sv" > YM2149.sv

echo "fullsys: verilator"
verilator --cc --exe --build -j 4 -O2 --x-assign fast --x-initial fast --noassert \
   -Wno-fatal -Wno-lint -Wno-style -Wno-PINMISSING -Wno-UNOPTFLAT -Wno-MULTIDRIVEN \
   -Wno-COMBDLY -Wno-BLKANDNBLK -Wno-INITIALDLY \
   --top-module fullsys_top +1364-2005ext+v +1800-2017ext+sv \
   main_syn.v t80pa_ghdl.v "$HERE/t80pa_wrap.v" \
   "$R/Amstrad_motherboard.v" "$R/UM6845R.v" "$R/Amstrad_MMU.v" "$R/i8255.v" YM2149.sv \
   "$R/crt_filter.v" "$R/color_mix.sv" "$R/u765/u765.sv" "$R"/GA40010/*.v "$R"/GA40010/*.sv \
   "$HERE/sim.cpp" -o Vfullsys -Mdir obj > verilator.log 2>&1 || { tail -30 verilator.log; exit 1; }
echo "fullsys: listo, $OUT/obj/Vfullsys"
