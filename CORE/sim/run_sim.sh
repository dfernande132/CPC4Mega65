#!/bin/bash
# CPC4MEGA65: ejecuta los bancos de pruebas VHDL de CORE/sim con GHDL (--std=08).
#   uso (desde WSL, con GHDL instalado):   bash CORE/sim/run_sim.sh
#   TBS="tb_fdc_phys"   elige bancos concretos; STOP=... cambia el tiempo maximo de simulacion
# Los bancos con SystemVerilog (el u765 real) van con xsim: ver run_xsim.ps1.
set -u
ROOT=${ROOT:-$(cd "$(dirname "$0")/.." && pwd)}     # la carpeta CORE de este repositorio
cd "$ROOT" || exit 1
W=${WORK:-/tmp/cpc4mega65_sim}
rm -rf "$W"; mkdir -p "$W"
G="ghdl -a --std=08 --workdir=$W -frelaxed"
fail=0
for tb in ${TBS:-tb_fdc_phys tb_fdd_util}; do
   srcs=""
   case $tb in
      tb_fdc_phys) srcs="vhdl/floppy_phys.vhd vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd sim/drive_model.vhd sim/tb_fdc_phys.vhd";;
      tb_fdd_util) srcs="vhdl/floppy_phys.vhd vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd sim/drive_model.vhd sim/tb_fdd_util.vhd";;
      *) echo "Banco desconocido: $tb"; fail=1; continue;;
   esac
   for f in $srcs; do
      $G $f || { echo "FALLO de analisis: $f"; fail=1; }
   done
   ghdl -e --std=08 --workdir=$W -frelaxed $tb || { echo "FALLO de elaboracion: $tb"; fail=1; continue; }
   echo "=== $tb ==="
   ghdl -r --std=08 --workdir=$W -frelaxed $tb --stop-time=${STOP:-1000sec} 2>&1 | grep -v '^$' || fail=1
   [ "${PIPESTATUS[0]}" -eq 0 ] || fail=1
done
[ $fail -eq 0 ] && echo "RESULT=SIM_OK" || echo "RESULT=SIM_FAILED"
