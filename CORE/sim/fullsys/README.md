# Simulación del sistema completo (v1.7)

Simula `main.vhd` entero (CPC, CPC+, Dandanator, ROMs, SNA, u765) y el cargador real de
cartuchos `cpc_cart.vhd` con Verilator. Con ella se encontraron los fallos de Pang, Burnin'
Rubber, ALCON (v1.5) y Sonic (v1.6). Hasta la v1.7 estaba fuera del repositorio y se perdió
(auditoría de la 1.6, A2-17). Esta versión se ha rehecho desde cero.

## Requisitos

GHDL 4 (vale `ghdl-mcode`), Verilator 5, Python 3 y g++. Funciona en Linux o WSL. En Ubuntu:
`apt install ghdl-mcode verilator` (con `ghdl` apuntando a `ghdl-mcode` si hace falta).

## Uso

```
bash CORE/sim/fullsys/build.sh          # ~1 min: genera /tmp/cpc_fullsys/obj/Vfullsys
bash CORE/sim/fullsys/run_dan_test.sh   # ~12 min: prueba de extremo a extremo del Dandanator
/tmp/cpc_fullsys/obj/Vfullsys --roms CORE/Amstrad_MiSTer/releases/boot.rom \
     --frames 60 --dump 55-60 --out /tmp/f     # el 6128 llega a "Ready" hacia el cuadro 56
```

Opciones de `Vfullsys` (ver la cabecera de `sim.cpp`): `--cart`, `--syscart`, `--dan`,
`--load-at`, `--plus`, `--model`, `--key NUM@A-B`, `--joy1 MASK@A-B`, `--dump A-B`.
Cada cuadro pedido se guarda como `frame_NNNN.ppm`. Velocidad: unos 8 cuadros por minuto.

## Cómo está hecho

| Fichero | Qué hace |
|---|---|
| `gen_main_fs.py` | Copia `main.vhd` y cambia las instancias de los módulos Verilog (motherboard, color_mix, u765) por componentes, para que `ghdl --synth` los deje como cajas negras. |
| `fullsys_top.vhd` | `main` + `cpc_cart` cableados como en `mega65.vhd`. El bus de QNICE, la HyperRAM, el teclado y el vídeo salen como puertos. |
| `t80pa_wrap.v` | El T80pa que genera GHDL, con los nombres de puerto que usa el motherboard. |
| `build.sh` | GHDL → Verilog, arreglos del Verilog generado y Verilator. |
| `sim.cpp` | Relojes (64/50/100 MHz), carga de ROMs y medios por el CSR como el firmware, HyperRAM con ráfagas, teclado, PPM. |
| `make_dan_test.py`, `run_dan_test.sh` | ROM de prueba del Dandanator (slot 0 pinta de amarillo y cambia al slot 1, que pinta de verde) y la comprobación. |

Lo que no está: la cinta (`cpc_tape`), la disquetera física, el OSM y el escalador de vídeo.
Ojo: GHDL no reproduce lo que Vivado infiere mal (por ejemplo la BRAM READ_FIRST de `f_buf`
de la M9206). Para eso hay que mirar el informe de síntesis.
