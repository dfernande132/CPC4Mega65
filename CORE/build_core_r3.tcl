# CPC4MEGA65 - build para placa MEGA65 R3.
#
# Es build_core.tcl con el proyecto CORE-R3.xpr en vez de CORE-R6.xpr. El proyecto R3 trae su
# propio top (top_mega65-r3.vhd) y su propio .xdc; la FPGA es la misma, xc7a200tfbg484-2, asi
# que la lista de ficheros, los file_type, las directivas y la comprobacion de timing son
# identicos.
#
# Desde la v1.2 no es una copia: fija la placa y ejecuta build_core.tcl. Hasta la 1.0.1 era el
# mismo script duplicado con una linea cambiada, y la M5 demostro el riesgo: la copia del R3 se
# quedo con la lista de ficheros vieja.
#
# OJO: el WNS del R3 NO se hereda del R6. Son restricciones y pinout distintos, y el R3 ha dado
# problemas propios en este proyecto antes (el cuelgue del OSD que reporto su tester). Hay que
# mirar su timing por separado - de eso se encarga la comprobacion del final, que falla la build
# con slack negativo.
#
#   vivado -mode batch -source CORE/build_core_r3.tcl

set board R3
source [file join [file dirname [file normalize [info script]]] build_core.tcl]
