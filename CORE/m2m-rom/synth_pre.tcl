set cur_dir [pwd]
# ../../CORE/CORE-R6.runs/synth_1/

# CPC4MEGA65: Vivado corre nativo en Windows, pero qasm/qasm2rom (M2M/QNICE/tools) son
# binarios ELF de Linux sin build para Windows, y la deteccion de SO de make_rom.sh
# (M2M/QNICE/tools/detect.include) tampoco reconoce el $OSTYPE de MSYS/Git Bash - por eso
# el reensamblado tiene que pasar por WSL, no por un "exec" directo del .sh (mismo hallazgo
# que QL4M65, ver .research/build-toolchain.md de ese proyecto). El "2>&1" es necesario
# porque exec trata cualquier salida por stderr como fallo aunque el proceso acabe con
# codigo 0, y los avisos del preprocesador sobre apostrofes en comentarios .asm van a
# stderr por diseno de esa herramienta.
# CPC4MEGA65 M5001: ESTA COPIA VIVE EN EL WORKTREE dev-m5 Y APUNTA A EL, NO A core/.
# La ruta es absoluta y si se deja la del arbol principal, este hook reconstruye el firmware
# DEL OTRO HILO y la build de aqui se lleva una m2m-rom.rom que no corresponde a su config.vhd
# - que es justo el fallo que el comentario de arriba advierte para el caso de no regenerarla.
# Al fusionar dev-m5 hay que devolver esta linea a core/ o parametrizarla.
exec wsl.exe -d Ubuntu -- bash -c "cd /mnt/e/CPC4MEGA65/core-m5/CORE/m2m-rom && ./make_rom.sh 2>&1"

cd $cur_dir

