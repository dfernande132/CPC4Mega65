set cur_dir [pwd]
# ../../CORE/CORE-R6.runs/synth_1/

# CPC4MEGA65 (v1.2): las rutas salen de la ubicacion de este mismo script, no van escritas.
# Antes eran absolutas (E:/CPC4MEGA65/core/...) y el worktree de desarrollo necesitaba su propia
# copia editada; peor, una copia sin editar reconstruia el firmware DEL OTRO arbol. Vivado hace
# "source" de este hook, asi que [info script] es su ruta. Si por lo que sea no lo fuera, la
# comprobacion de fechas de mas abajo lo detecta: no deja pasar un firmware rancio.
set m2m_rom_dir [file normalize [file dirname [info script]]]
set core_vhdl   [file normalize [file join $m2m_rom_dir .. vhdl]]

# Ruta de WSL: "E:/x/y" -> "/mnt/e/x/y".
if {![regexp {^([A-Za-z]):(.*)$} $m2m_rom_dir -> unidad resto]} {
   error "CPC4MEGA65: no se reconoce la ruta $m2m_rom_dir como ruta de Windows."
}
set m2m_rom_wsl "/mnt/[string tolower $unidad]$resto"

# v1.7 (R9, A4-03): la distro de WSL sale de la variable de entorno CPC4MEGA65_WSL_DISTRO
# (por defecto "Ubuntu", la de siempre). Asi el build funciona en otra maquina sin editar nada.
if {[info exists ::env(CPC4MEGA65_WSL_DISTRO)] && $::env(CPC4MEGA65_WSL_DISTRO) ne ""} {
   set wsl_distro $::env(CPC4MEGA65_WSL_DISTRO)
} else {
   set wsl_distro Ubuntu
}

# CPC4MEGA65: Vivado corre nativo en Windows, pero qasm/qasm2rom (M2M/QNICE/tools) son
# binarios ELF de Linux sin build para Windows, y la deteccion de SO de make_rom.sh
# (M2M/QNICE/tools/detect.include) tampoco reconoce el $OSTYPE de MSYS/Git Bash - por eso
# el reensamblado tiene que pasar por WSL, no por un "exec" directo del .sh (mismo hallazgo
# que QL4M65, ver .research/build-toolchain.md de ese proyecto). El "2>&1" es necesario
# porque exec trata cualquier salida por stderr como fallo aunque el proceso acabe con
# codigo 0, y los avisos del preprocesador sobre apostrofes en comentarios .asm van a
# stderr por diseno de esa herramienta.
#
# Ojo con lo que ese "2>&1" hace y lo que NO hace: suprime el pseudo-error "el hijo ha
# escrito en stderr", nada mas. Un codigo de salida distinto de cero SIGUE reventando el
# exec. Por eso el catch de aqui abajo sirve de algo.
if {[catch {exec wsl.exe -d $wsl_distro -- bash -c "cd \"$m2m_rom_wsl\" && ./make_rom.sh 2>&1"} salida]} {
   puts $salida
   error "CPC4MEGA65: make_rom.sh ha fallado. El firmware QNICE no se ha regenerado."
}
puts $salida

# CPC4MEGA65: comprobar el RESULTADO, no el proceso.
#
# Un fallo del ensamblado NO se ve en el WNS: el contenido de init de una BRAM no pasa por
# ningun camino critico, asi que la build sale con timing impecable y firmware rancio. Y lo
# que se queda rancio es osm_const.asm, el mapa de indices del menu, que make_rom.sh saca
# de mega65.vhd. Su propio comentario lo dice: un indice corrido no da error de compilacion,
# solo selecciona la linea equivocada. En este core esa linea puede ser FORMAT WHOLE DISK.
#
# De ahi que no baste con mirar si el script devolvio 0. Se mira si el .rom es realmente
# posterior a todo aquello de lo que depende.
set rom $m2m_rom_dir/m2m-rom.rom

if {![file exists $rom]} {
   error "CPC4MEGA65: no existe $rom. El firmware QNICE no se ha generado."
}

# v1.5 (M9101): en un clon nuevo, sin el dist_kit de QNICE (monitor/compile_and_distribute.sh),
# make_rom.sh ensambla 0 lineas y deja un .rom vacio pero con fecha nueva. El core saldria sin
# menu. Un firmware real ocupa unos 427 KB.
if {[file size $rom] < 100000} {
   error "CPC4MEGA65: $rom ocupa [file size $rom] bytes: el firmware QNICE ha salido vacio.\
 En un clon nuevo hay que ejecutar antes QNICE/monitor/compile_and_distribute.sh."
}

foreach fuente [list \
      $m2m_rom_dir/m2m-rom.asm \
      $core_vhdl/mega65.vhd \
      $core_vhdl/menu_pkg.vhd \
      $core_vhdl/globals.vhd] {
   if {[file mtime $rom] < [file mtime $fuente]} {
      error "CPC4MEGA65: $rom es anterior a $fuente. El firmware QNICE esta rancio:\
             el mapa de indices del menu no corresponde al VHDL que se va a sintetizar."
   }
}

puts "CPC4MEGA65: firmware QNICE regenerado y al dia."

# v1.7 (auditoria A4-08): el menu tiene que caber en el heap del OSM. Si no cabe, la build sale
# perfecta y el core muere al abrir el menu (ERR_FATAL_HEAP1/2, como en la M5003). heap_check.py
# hace las dos cuentas de M2M/rom/options.asm con config.vhd, globals.vhd y menu.asm, y sale
# con 1 si no cabe. Se exige un margen minimo de 32 palabras para no ir al limite. Tambien
# cruza los C_MENU_* de menu_pkg.vhd con las marcas "<- C_MENU_*" de OPTM_ITEMS (R5).
if {[catch {exec wsl.exe -d $wsl_distro -- bash -c "cd \"$m2m_rom_wsl\" && python3 -I heap_check.py --min-margin 32 2>&1"} salida]} {
   puts $salida
   error "CPC4MEGA65: heap_check.py ha fallado: el menu no cabe en el heap del OSM o un C_MENU_* de\
 menu_pkg.vhd no apunta a su linea de OPTM_ITEMS (config.vhd). Mira la salida de arriba."
}
puts $salida

cd $cur_dir
