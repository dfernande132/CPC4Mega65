# CPC4MEGA65 (v1.6): repite SOLO la implementacion (mismo synth_1) con otra estrategia.
#
# Es el script con el que salio el .cor R6 de la 1.6 (M10003): la build normal con las directivas
# de la M5003 fallaba hold en la HyperRAM (WHS -0,056 ns) y Performance_Explore cumplio timing
# (WNS +0,045 / WHS +0,052). Antes vivia suelto en BUILDS\v1.6 con una ruta absoluta a una copia
# vieja del repo; aqui las rutas salen de la carpeta de este fichero (CORE/).
#
# Hace falta una sintesis ya hecha (build_core.tcl antes). Uso:
#   vivado -mode batch -source CORE/impl_only.tcl -tclargs <estrategia> [placa] [place_directive]
#   vivado -mode batch -source CORE/impl_only.tcl -tclargs Performance_Explore R6
# Para una build completa con estrategia en un solo paso:
#   vivado -mode batch -source CORE/build_core.tcl -tclargs Performance_Explore
set_param general.maxThreads 8
set core_dir [file normalize [file dirname [info script]]]
set strategy  [lindex $argv 0]
set board     [lindex $argv 1]
set place_dir [lindex $argv 2]
if {$strategy eq ""} { puts "Uso: -tclargs <estrategia> \[R3|R6\] \[place_directive\]"; exit 1 }
if {$board eq ""} { set board R6 }
open_project "$core_dir/CORE-$board.xpr"
puts "SYNTH_STATUS=[get_property STATUS [get_runs synth_1]]"
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} { puts "RESULT=NO_SYNTH (lanza antes build_core.tcl)"; close_project; exit 1 }
set_property strategy $strategy [get_runs impl_1]
if {$place_dir ne ""} {
    set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE $place_dir [get_runs impl_1]
}
puts "IMPL board=$board strategy=$strategy place=[get_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE [get_runs impl_1]] route=[get_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE [get_runs impl_1]]"
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
puts "IMPL_STATUS=[get_property STATUS [get_runs impl_1]]"
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} { puts "RESULT=IMPL_FAILED"; close_project; exit 1 }
open_run impl_1 -name impl_1
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
puts "TIMING: WNS=$wns ns  WHS=$whs ns"
if {$wns < 0 || $whs < 0} { puts "RESULT=TIMING_FAILED"; close_project; exit 1 }
puts "RESULT=BUILD_OK"
close_project
exit 0
