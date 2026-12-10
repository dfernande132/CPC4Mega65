#!/bin/bash
# CPC4MEGA65 M5018: PRUEBA DE MUTACIONES. Reintroduce a proposito, uno a uno, los fallos que
# costaron builds en hardware y comprueba que las simulaciones los DETECTAN. Si una mutacion
# sobrevive (la simulacion sigue pasando), esa simulacion no protege contra ese fallo.
#   uso: wsl -d Ubuntu -- bash /mnt/e/CPC4MEGA65/core-m5/CORE/sim/mutate.sh [rapido]
#   "rapido" omite las mutaciones que necesitan tb_live (~3,5 min cada una).
set -u
SRC=/mnt/e/CPC4MEGA65/core-m5/CORE
RUN=$SRC/sim/run_sim.sh
fast=${1:-}
killed=0; survived=0; total=0

mutate() {   # nombre  fichero  sed  banco  descripcion
   local name=$1 file=$2 expr=$3 tb=$4 desc=$5
   if [ -n "${ONLY:-}" ] && ! echo " $ONLY " | grep -q " $name "; then return; fi
   local d=/tmp/mut/$name
   rm -rf "$d"; mkdir -p "$d"; cp -r "$SRC/vhdl" "$SRC/sim" "$d/"
   sed -i -E "$expr" "$d/$file"
   if diff -q "$SRC/$file" "$d/$file" >/dev/null; then
      echo "[$name] ERROR: la mutacion no cambio nada ($file)"; return
   fi
   total=$((total+1))
   local out
   out=$(ROOT=$d WORK=/tmp/mut/w_$name TBS=$tb bash "$RUN" 2>&1 | tail -1)
   if [ "$out" = "RESULT=SIM_FAILED" ]; then
      killed=$((killed+1)); echo "[$name] DETECTADA   ($tb)  $desc"
   else
      survived=$((survived+1)); echo "[$name] *** SOBREVIVE *** ($tb)  $desc"
   fi
}

echo "--- mutaciones rapidas ---"
mutate m1 vhdl/mount_ctrl.vhd 's/u765_slock_i = .0. and u765_tlock_i = .0. and u765_idle_i = .1./true/' tb_mount \
   "montaje sin esperar al reposo del u765 (el bloqueo de M5013..M5016)"
mutate m2 vhdl/req_mask.vhd 's/msk_sd_rd <= u765_sd_rd when pass_ok = .1. else "00";/msk_sd_rd <= "00" when mk_hold = '"'"'1'"'"' else u765_sd_rd;/' tb_mask \
   "peticion con glitch de 1-2 ciclos hacia el Shell (mk_hold registrado, M5001..M5017)"
mutate m5 vhdl/req_mask.vhd 's/lz_fail_v <= .0.;    -- M5018/null;/' tb_mask \
   "el fallo de una pista no se olvida al cambiar el disquete"
mutate m6 vhdl/req_mask.vhd 's/mk_iter = 8 then/mk_iter = 80000000 then/' tb_mask \
   "sin reintento de una peticion perdida (el secuenciador no la acusa)"
mutate m4 vhdl/disk_ident.vhd 's/evt_hot  <= .1.;           -- ...y con la mecanica lista se emite/null;/' tb_disk_ident \
   "sin deteccion de cambio en caliente (via indice)"
mutate m10 vhdl/disk_ident.vhd 's/if ready_i = .1. and ready_d = .0. and cold_armed = .1. then/if false then/' tb_disk_ident \
   "sin muestreo de /DSKCHG en el arranque en frio"

if [ "$fast" != "rapido" ]; then
   echo "--- mutaciones del sistema (tb_live, ~3,5 min cada una) ---"
   mutate m3 vhdl/req_mask.vhd "s/if v_lba = 0 and \(live_run = '1' or startup_i = '1'\) then/if v_lba = 0 and live_run = '1' and ok_map(0) = '0' then/" tb_live \
      "el LBA 0 pasa siempre (sirve la Track-Info del disquete anterior tras un cambio en frio)"
   mutate m7 vhdl/req_mask.vhd "s/\(floppy_ready = '0' and floppy_fmt_enable_i = '0'\)\)\) then/false)) then/" tb_live \
      "sin espera por mecanica parada (sirve del buffer antes de saber si cambiaron el disquete)"
   mutate m12 vhdl/live_glue.vhd "s/startup_o     <= live_i and enable_i and lz_first and not scan_done_i;/startup_o     <= '0';/" tb_live \
      "las peticiones del CPC se sirven durante el arranque del modo live (buffer en obras)"
   mutate m11 vhdl/wb_trigger.vhd "s/^( *)refused <= .1.;$/\1null;/" tb_live \
      "la reescritura se reintenta en bucle con el disquete protegido contra escritura"
   mutate m9 vhdl/floppy_scan.vhd "s/if disk_in_i = '0' and live_mode = '1' and \(dance_only = '1' or one_mode = '1'\) then/if false then/" tb_live \
      "sin disquete el secuenciador muere en SC_DONE en vez de esperar"
fi

echo
echo "RESULTADO: $killed de $total mutaciones detectadas, $survived sobreviven"
[ $survived -eq 0 ] && echo "RESULT=MUT_OK" || echo "RESULT=MUT_SURVIVORS"