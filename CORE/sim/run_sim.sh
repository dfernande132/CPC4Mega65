#!/bin/bash
# CPC4MEGA65: ejecuta los bancos de pruebas VHDL de CORE/sim con GHDL (--std=08).
#   uso (desde WSL, con GHDL instalado):   bash CORE/sim/run_sim.sh
#   TBS="tb_fdc_phys"   elige bancos concretos; STOP=... cambia el tiempo maximo de simulacion
#   v1.5 (M9): tb_cpc_cart (cartucho en HyperRAM + cache de paginas), tb_cpc_plus (ASIC del 6128+, < 1 s)
#   v1.7: tb_cpc_dan (CPLD del Dandanator + page_cache, < 1 s)
#   v1.4: tb_cpc_roms (~10 s), tb_cpc_sna (~4 min) y tb_cpc_tape (~3 min) con GHDL 4.1 mcode
# Los bancos con SystemVerilog (el u765 real) van con xsim: ver run_xsim.ps1.
set -u
ROOT=${ROOT:-$(cd "$(dirname "$0")/.." && pwd)}     # la carpeta CORE de este repositorio
cd "$ROOT" || exit 1
W=${WORK:-/tmp/cpc4mega65_sim}
rm -rf "$W"; mkdir -p "$W"
G="ghdl -a --std=08 --workdir=$W -P$W -frelaxed -fsynopsys"
fail=0
# v1.4: modelos de las primitivas XPM para cpc_roms/cpc_sna/cpc_tape (ver xpm_sim.vhd)
ghdl -a --std=08 --workdir=$W -frelaxed --work=xpm sim/xpm_sim.vhd || fail=1
$G sim/xpm_sim.vhd || fail=1
# v1.7 (R4): el paquete del CSR lo usan cpc_roms, cpc_cart, cpc_tape y cpc_sna
$G vhdl/cpc_csr_pkg.vhd || fail=1
V14="../M2M/vhdl/tdp_ram.vhd ../M2M/vhdl/2port2clk_ram.vhd sim/tb_qbus_pkg.vhd"
for tb in ${TBS:-tb_fdc_phys tb_fdd_util tb_cpc_roms tb_cpc_plus tb_cpc_plus2 tb_cpc_cart tb_cpc_cart_dan tb_cpc_cart_chain tb_cpc_dan tb_cpc_sna tb_cpc_tape tb_keyboard}; do
   srcs=""
   case $tb in
      tb_cpc_roms) srcs="$V14 ../M2M/vhdl/memory/avm_fifo.vhd ../M2M/vhdl/qnice2hyperram.vhd vhdl/cpc_roms.vhd vhdl/cpc_cart.vhd sim/tb_cpc_roms.vhd";;
      tb_cpc_sna)  srcs="$V14 vhdl/cpc_sna.vhd sim/tb_cpc_sna.vhd";;
      tb_cpc_plus) srcs="vhdl/cpc_plus_unlock.vhd vhdl/page_cache.vhd vhdl/cpc_plus_spr.vhd vhdl/cpc_plus_dma.vhd vhdl/cpc_plus.vhd sim/tb_cpc_plus.vhd";;
      tb_cpc_plus2) srcs="vhdl/cpc_plus_unlock.vhd vhdl/page_cache.vhd vhdl/cpc_plus_spr.vhd vhdl/cpc_plus_dma.vhd vhdl/cpc_plus.vhd sim/tb_cpc_plus2.vhd";;
      tb_cpc_cart) srcs="$V14 ../M2M/vhdl/memory/avm_fifo.vhd ../M2M/vhdl/qnice2hyperram.vhd vhdl/cpc_plus_unlock.vhd vhdl/page_cache.vhd vhdl/cpc_plus_spr.vhd vhdl/cpc_plus_dma.vhd vhdl/cpc_plus.vhd vhdl/cpc_cart.vhd sim/tb_cpc_cart.vhd";;
      tb_cpc_cart_dan) srcs="$V14 ../M2M/vhdl/memory/avm_fifo.vhd ../M2M/vhdl/qnice2hyperram.vhd vhdl/cpc_cart.vhd sim/tb_cpc_cart_dan.vhd";;
      tb_cpc_cart_chain) srcs="$V14 ../M2M/vhdl/memory/avm_fifo.vhd ../M2M/vhdl/memory/avm_arbit.vhd ../M2M/vhdl/memory/avm_arbit_general.vhd ../M2M/vhdl/qnice2hyperram.vhd vhdl/cpc_plus_unlock.vhd vhdl/page_cache.vhd vhdl/cpc_plus_spr.vhd vhdl/cpc_plus_dma.vhd vhdl/cpc_plus.vhd vhdl/cpc_cart.vhd sim/tb_cpc_cart_chain.vhd";;
      tb_cpc_dan) srcs="vhdl/page_cache.vhd vhdl/cpc_dan.vhd sim/tb_cpc_dan.vhd";;
      tb_keyboard) srcs="vhdl/keyboard.vhd sim/tb_keyboard.vhd";;
      tb_cpc_tape) srcs="$V14 ../M2M/vhdl/memory/avm_fifo.vhd ../M2M/vhdl/memory/avm_arbit.vhd ../M2M/vhdl/qnice2hyperram.vhd Amstrad_MiSTer/rtl/tzxplayer.vhd vhdl/cpc_tape.vhd sim/tb_cpc_tape.vhd";;
      tb_fdc_phys) srcs="vhdl/floppy_phys.vhd vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd sim/drive_model.vhd sim/tb_fdc_phys.vhd";;
      tb_fdd_util) srcs="vhdl/floppy_phys.vhd vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd sim/drive_model.vhd sim/tb_fdd_util.vhd";;
      *) echo "Banco desconocido: $tb"; fail=1; continue;;
   esac
   for f in $srcs; do
      $G $f || { echo "FALLO de analisis: $f"; fail=1; }
   done
   ghdl -e --std=08 --workdir=$W -P$W -frelaxed -fsynopsys $tb || { echo "FALLO de elaboracion: $tb"; fail=1; continue; }
   echo "=== $tb ==="
   ghdl -r --std=08 --workdir=$W -P$W -frelaxed -fsynopsys $tb --ieee-asserts=disable --stop-time=${STOP:-1000sec} 2>&1 | grep -v '^$' || fail=1
   [ "${PIPESTATUS[0]}" -eq 0 ] || fail=1
done
[ $fail -eq 0 ] && echo "RESULT=SIM_OK" || echo "RESULT=SIM_FAILED"
