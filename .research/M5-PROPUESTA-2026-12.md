# M5 — Revisión de M2M y de dos cores nuevos, y propuesta de rediseño (2026-12-09)

Fuentes leídas (clones en el scratchpad, no en el repo):
- `sy2002/MiSTer2MEGA65`, rama `develop` (86de3aa, 2026-11-22) frente a nuestra base V2.0.1.
- `TiwazM/z486MEGA65` (2026-11-30): `doc/design.md` («The internal floppy drive as a PC drive»),
  `doc/disks.md`, `README.md` y la cabecera de `CORE/vhdl/fdd_phys.vhd`.
- `johansmolinski/Megamiga` (fork de AExp de sy2002, 2026-11-26): `doc/hardware_floppy.md` y la
  cabecera de `CORE/vhdl/physical_fdd/physical_fdd_top.vhd`. El camino de escritura no lo he
  leído en detalle.

## 1. M2M

No hay release nueva: la última sigue siendo V2.0.1 (2025-02-22). `develop` prepara la **V2.1.0**
(sin fecha). Lo que nos afecta:

| Cambio en develop | ¿Nos afecta? |
|---|---|
| pblock de HyperRAM restaurado en R3–R6 (`a005873`) | **Sí.** Nuestro `MEGA65-R6.xdc` no lo tiene, y el camino crítico de todas nuestras builds es justo ese (hr_rwds, 2 ns). Debería subir el margen. |
| QNICE V1.61 con arreglos de FAT32 (#51, #84) y corrupción silenciosa al escribir imágenes (buffer de sector robado al abrir fichero/directorio mientras una unidad vacía su caché) | **Sí** para las imágenes `.dsk` de la SD, el `m2mcfg` y el volcado de diagnóstico. |
| Cuelgue del Shell al cerrar el menú con ≥2 vdrives y persistencia (#58) | **Ya lo tenemos**: nuestro `options.asm` lleva el mismo arreglo (línea 829). |
| Comprobación de tamaño del OSM (error fatal en vez de menú corrupto) | Útil, sin urgencia. |
| `img_mounted_toggle_o` en vdrives | Opcional. |
| HDMI fitting, reshaper VGA, tablas NTSC, `make_release.py` | No nos hacen falta ahora. |

Propuesta: traer ahora solo el pblock de HyperRAM y el submódulo QNICE (con nuestras excepciones
de `doc/m2m/exceptions.md` reaplicadas), y la actualización completa cuando salga la V2.1.0.

## 2. z486MEGA65: el modelo que buscamos

Hace exactamente lo que queremos para el CPC: la disquetera interna **es** la unidad A: o B: del
PC. Sin SD, sin imagen, sin pre-lectura.

- El controlador emulado (`floppy.v`, parcheado) pide **por cilindro, cabeza y sector** a
  `fdd_phys.vhd`, que le devuelve el sector o un error real (ST1/ST2 de un 82077).
- **Buffer de UNA pista**: la que está bajo la cabeza. Una vuelta lee la pista entera y las
  siguientes peticiones salen del buffer. Se vacía al cambiar de pista o al activarse DSKCHG.
- **Escritura sector a sector**, en el momento: busca el ID del sector, cuenta 22 bytes de gap 2 y
  escribe el campo de datos encima, con precompensación. **El comando del PC se retiene hasta que
  el sector está en el disco.** Nada pendiente, nada que volcar después.
- **FORMAT**: el controlador le pasa los ID uno a uno y luego escribe la pista entera desde el índice.
- La cabeza sigue al cilindro actual del controlador, el motor al del PC, el WP y DSKCHG se leen
  con la unidad seleccionada y se pasan al controlador como en un PC real.
- Lector MFM con DPLL (el diseño de AExp, que sustituyó a un clasificador de huecos en discos viejos).
- Límite declarado: solo sectores de 512 bytes (nada de protecciones).
- Simulación contra un modelo de unidad (HD/DD, jitter, ±2 % de velocidad, sector perdido, CRC,
  pasos perdidos, cambio de disco, escritura decodificada desde WDATA, FORMAT, WP).

## 3. Megamiga (AExp): útil, pero no como modelo

El Amiga lee MFM crudo (Paula), así que allí la disquetera física va **en flujo directo**, sin
sectores ni buffer. El CPC tiene un uPD765, controlador de sectores, así que ese modelo no encaja.
Lo aprovechable:
- Front-end analógico y separador de datos DPLL, probado en discos viejos.
- Lecciones de hardware de la misma mecánica: INDEX va condicionado a /SEL; READY se sintetiza
  (el conector de 34 pines no lo tiene) y se mantiene mientras gira; la expulsión se detecta con
  /DSKCHG; la mecánica a veces arranca «confundida» y solo se recupera apagando.

## 4. Diagnóstico de nuestro diseño actual

Hoy emulamos una imagen EDSK entera en RAM y la rellenamos por pistas (live), con escritura
diferida de pistas enteras. Eso obliga a mantener: mapa de pistas válidas, mapa de pistas sucias,
detección de identidad del disco (cambio en frío/caliente), disparo de reescritura con rechazos,
montajes y flushes de la caché del u765, máscara de peticiones por LBA y arbitraje de la cabeza.
**Todos los fallos de M5013–M5022 han salido de esa maquinaria**, no de leer o escribir el disco.

El planteamiento de z486 no necesita casi nada de eso: si solo se guarda la pista bajo la cabeza y
se escribe en el momento, no hay identidad del disco que vigilar, ni nada pendiente, ni remontajes.

## 5. Propuesta para M5 (reencauzada)

**Opción recomendada (B): la disquetera interna como en z486.** Parchear el u765 para que, en la
unidad física, las órdenes vayan por sector a un bloque `fdd_phys` del CPC en vez de por LBA a la imagen.

1. **M2M**: pblock de HyperRAM + QNICE (arriba).
2. **Interfaz en el u765** (excepción documentada): para la unidad física, READ DATA / READ
   DELETED / WRITE DATA / READ ID / FORMAT TRACK piden por (C, H, R, N) con retención hasta la
   respuesta; los errores reales vuelven como ST1/ST2. SEEK/RECALIBRATE mueven la cabeza.
   SENSE DRIVE STATUS con WP y TRK0 reales.
3. **`fdd_phys` del CPC, solo lectura**: buffer de la pista actual (32 huecos de 512), lector MFM
   (el nuestro o el DPLL de AExp/z486, ambos GPL v3 como el nuestro), errores de verdad. Esto ya
   puede salir como prerelease.
4. **Escritura de sector** con empalme tras el ID, precompensación, WP, retención hasta escrito.
5. **FORMAT** desde el CPC (traspaso de los ID, gap 3 del comando).
6. **Limpieza**: fuera live/ok_map/dirty/wb_trigger/mount_ctrl/disk_ident/req_mask para la unidad
   física. Copy image→disc y Format del menú pueden quedarse como utilidades aparte.
7. Simulación con modelo de unidad (como `run_fdd_phys.sh` de z486) antes de cada build.

Límites asumidos: sectores de 512 bytes (Data, System, IBM); protecciones no (como hoy).

**Opción A (no recomendada): evolucionar lo actual** hacia buffer de una pista y escritura
inmediata, manteniendo el u765 con su imagen EDSK. Menos cirugía en el u765, pero conserva la
traducción LBA↔pista, la caché de Track-Info del u765 y su escaneo de montaje: justo la parte frágil.
