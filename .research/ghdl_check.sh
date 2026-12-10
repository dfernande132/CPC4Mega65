#!/bin/bash
# CPC4MEGA65 M5001: analisis rapido del VHDL con GHDL, sin arrancar Vivado.
#
# POR QUE EXISTE. Vivado tarda ~1 min solo en abrir el proyecto y check_syntax otro tanto;
# GHDL hace lo mismo en segundos y con mensajes mejores. Es el filtro que AExp aplica con nvc
# antes de cada viaje a sintesis (ver su AGENTS.md, "Local static checks before any Vivado
# round-trip"). Aqui no habia analizador hasta que se instalo GHDL 4.1 el 2026-09-21.
#
# QUE CUBRE. Los ficheros que no dependen de librerias de Xilinx, que son justamente los que
# mas se tocan en M5: floppy_*.vhd y config.vhd. main.vhd y mega65.vhd instancian macros XPM
# (xpm_cdc_array_single, xpm_cdc_single) y necesitarian stubs; para esos dos sigue valiendo
# CORE/check_syntax_m5.tcl, que usa el propio Vivado.
#
# USO:  wsl -d Ubuntu -- bash /mnt/e/CPC4MEGA65/core-m5/.research/ghdl_check.sh
set -u
cd /mnt/e/CPC4MEGA65/core-m5 || exit 1

WORK=/tmp/m5_ghdl
rm -rf "$WORK"; mkdir -p "$WORK"
G="ghdl -a --std=08 --workdir=$WORK -frelaxed"

fail=0

# Paquetes primero: el orden es de dependencias, no alfabetico.
PKGS="
M2M/QNICE/vhdl/tools.vhd
M2M/vhdl/av_pipeline/video_modes_pkg.vhd
CORE/vhdl/globals.vhd
"

SRCS="
CORE/vhdl/config.vhd
CORE/vhdl/floppy_phys.vhd
CORE/vhdl/floppy_mfm.vhd
CORE/vhdl/floppy_write.vhd
CORE/vhdl/disk_ident.vhd
CORE/vhdl/req_mask.vhd
CORE/vhdl/live_glue.vhd
CORE/vhdl/mount_ctrl.vhd
CORE/vhdl/wb_trigger.vhd
CORE/vhdl/floppy_scan.vhd
CORE/vhdl/floppy_dsk.vhd
CORE/vhdl/floppy_copy.vhd
"

echo "=== paquetes ==="
for f in $PKGS; do
  [ -f "$f" ] || { echo "AUSENTE  $f"; continue; }
  if out=$($G "$f" 2>&1); then
    printf 'ok       %s\n' "$f"
  else
    printf 'FALLO    %s\n' "$f"; echo "$out" | head -15; fail=1
  fi
done

echo
echo "=== fuentes ==="
for f in $SRCS; do
  [ -f "$f" ] || { echo "AUSENTE  $f"; continue; }
  if out=$($G "$f" 2>&1); then
    printf 'ok       %s\n' "$f"
  else
    printf 'FALLO    %s\n' "$f"; echo "$out" | head -25; fail=1
  fi
done

echo
if [ $fail -eq 0 ]; then echo "RESULT=GHDL_OK"; else echo "RESULT=GHDL_FAILED"; fi
exit $fail
