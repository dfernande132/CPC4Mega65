#!/bin/bash
# CPC4MEGA65 M5018: ejecuta los bancos de pruebas de CORE/sim con GHDL.
#   uso: wsl -d Ubuntu -- bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/run_sim.sh
set -u
ROOT=${ROOT:-/mnt/e/CPC4MEGA65/core-m5/CORE}     # mutate.sh lo apunta a una copia mutada
cd "$ROOT" || exit 1
W=${WORK:-/tmp/m5_sim}
rm -rf "$W"; mkdir -p "$W"
G="ghdl -a --std=08 --workdir=$W -frelaxed"
fail=0
for tb in ${TBS:-tb_disk_ident tb_mask tb_mount tb_live}; do
   srcs=""
   case $tb in
      tb_disk_ident) srcs="vhdl/disk_ident.vhd sim/tb_disk_ident.vhd";;
      tb_mount) srcs="vhdl/mount_ctrl.vhd sim/u765_model.vhd sim/tb_mount.vhd";;
      tb_mask) srcs="vhdl/req_mask.vhd sim/tb_mask.vhd";;
      tb_fdc_phys) srcs="vhdl/floppy_phys.vhd vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd sim/drive_model.vhd sim/tb_fdc_phys.vhd";;
      tb_fdd_util) srcs="vhdl/floppy_phys.vhd vhdl/fdd_mfm_rx.vhd vhdl/fdd_mfm_tx.vhd vhdl/fdc_phys.vhd vhdl/fdd_util.vhd vhdl/cpc_fdd.vhd sim/drive_model.vhd sim/tb_fdd_util.vhd";;
      tb_live) srcs="vhdl/disk_ident.vhd vhdl/live_glue.vhd vhdl/mount_ctrl.vhd vhdl/wb_trigger.vhd vhdl/req_mask.vhd vhdl/floppy_phys.vhd vhdl/floppy_scan.vhd vhdl/floppy_copy.vhd sim/u765_model.vhd sim/tb_live.vhd";;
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
