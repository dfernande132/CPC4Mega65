# M5 — Gestión del disquete en modo live: modelo, invariantes y simulación

Escrito en M5018, tras cinco builds seguidas (M5014-M5017) arreglando un síntoma y rompiendo otro.
La lección de esas builds: **el sistema tiene estado repartido en seis sitios y no se puede razonar
sobre él parche a parche.** Este documento fija el modelo; `CORE/sim/tb_live.vhd` lo comprueba.

## 1. Quién tiene qué estado

| Estado | Dónde vive | Quién lo cambia |
|---|---|---|
| Contenido del buffer (imagen EDSK de 40 pistas) | BRAM 256 KB, puerto B | `floppy_dsk` (lectura), CPC vía Shell (escritura) |
| Qué pistas son válidas (`ok_map`) | `floppy_dsk` | pista leída entera → 1; `ok_clr` / `dsk_start` → 0 |
| Qué pistas ha escrito el CPC (`dirty_map`) | `main.vhd` | escritura del u765 → 1; pista grabada o cambio de disquete → 0 |
| Cabeza (pista actual) | `floppy_phys.track` y `floppy_scan.hd_pos` | `floppy_scan` (seek) |
| Qué hace el secuenciador | `floppy_scan.state` | peticiones de `req_mask`, reinicios de `live_glue` |
| Peticiones retenidas | `req_mask.mk_state` | peticiones del u765, estado del resto |
| Caché de Track-Info y escáner de montaje | **dentro del u765** | `tinfo_flush`, `img_mounted` |

## 2. Identidad del disquete

Invariante central: **el buffer representa el disquete que hay físicamente en la unidad, pista a
pista según `ok_map`.** Si se rompe, el CPC lee el disco anterior y — peor — la reescritura graba el
contenido del anterior sobre el nuevo.

Se rompe en cuatro casos y en los cuatro se hace lo mismo (`ok_map`←0, `dirty_map`←0, flush de la
caché del u765):

1. **arranque del modo** (además, montaje);
2. **fin de un formateo o copia** (además, montaje);
3. **cambio de disquete en frío** (mecánica parada): se muestrea `/DSKCHG` **una sola vez**, en la
   primera subida de `ready` tras el arranque, antes de cualquier paso de cabeza;
4. **cambio de disquete en caliente** (mecánica girando): cambio de `disk_in` (los pulsos de
   índice desaparecen y vuelven).

`/DSKCHG` **no se mira nunca con la mecánica girando.** Es la causa de M5014-M5017: la línea solo se
borra con un paso de cabeza con disco dentro; si no se daba ninguno quedaba a nivel bajo para siempre,
no había flancos y el cambio siguiente no se detectaba, o —peor— cada subida de `ready` contaba como
un cambio nuevo. Todo esto vive en `disk_ident.vhd` (simulado en `tb_disk_ident`).

Un falso positivo de `/DSKCHG` en frío (línea no borrada) solo cuesta releer pistas. Es seguro porque
en frío no puede haber escrituras pendientes: la mecánica se mantiene encendida mientras `wb_pend`.

## 3. Reglas de la cabeza (arbitraje)

* Un solo dueño a la vez. `floppy_scan` hace tres papeles — arranque, lectura bajo demanda,
  recorrido de escritura/formateo — y se cambia de uno a otro **reiniciándolo**, no con banderas.
* `hd_pos` sobrevive a los reinicios (la cabeza no se mueve). Solo vuelve a 0 cuando la mecánica se
  para (recalibra al volver).
* La reescritura arranca tras 500 ms sin escrituras del u765, con el secuenciador libre, sin petición
  en curso, con disquete y mecánica lista. **Ya no espera a que el CPC apague el motor.**
* Mientras dura, una petición a una pista NO cargada se retiene (`MK_BUSY`, tope 3,5 s). Las cargadas
  se sirven del buffer: es RAM.
* El baile de limpieza de `/DSKCHG` (paso a la pista 1 y vuelta) se hace **una vez por arranque de
  la mecánica**, nunca disparado por un evento (eso hacía un bucle).

## 4. Montajes y caché del u765

Hallazgo que costó tres builds: **el u765 no tolera un `img_mounted` con algo en vuelo.**
`u765.sv:429-441` reinicia `image_scan_state` y `seek_state`, pero `i_scan_lock` y `tinfo_lock` solo
los suelta `reset`. Un montaje con un escaneo o una lectura de Track-Info en curso deja un cerrojo
a 1 para siempre → `image_ready` nunca sube → el `CAT` se cuelga con el motor encendido.

Reglas: (a) un solo montaje por operación; (b) solo se emite con el u765 **totalmente en reposo**
(`dbg(4)=1`, `dbg(3)=0`, `dbg(2)=0`); (c) el cambio de disquete **no remonta**, solo `tinfo_flush`,
que el u765 latchea y aplica él solo en reposo; (d) además se invalida la caché al encender el motor
del CPC (el u765 está en reposo, el CPC aún no ha lanzado el primer comando).

## 4b. Hallazgos de la segunda revisión (M5018-M5020)

Encontrados por las simulaciones, NO por el hardware, y todos corregidos:

1. **La petición del u765 se colaba al Shell 1-2 ciclos** antes de que `mk_hold` (registrado) empezara
   a retenerla. El cruce al dominio de QNICE es un `xpm_cdc_array_single` plano, y un pulso de 15-30 ns
   puede ser capturado por el reloj de 50 MHz. Si vdrives lo toma por una petición, sirve el bloque del
   buffer ANTES de que la pista esté cargada. Ahora la petición está **bloqueada por defecto** y solo
   sale en `MK_PASS` (`pass_ok`), de forma combinacional, sin glitch. Es de M5001.
2. **El LBA 0 pasaba siempre a ciegas.** Lleva la Track-Info de la pista 0, y tras un cambio de
   disquete en frío el u765 lo pide nada más encenderse el motor (su recarga automática): se le servía
   la del disquete anterior. Es la causa del CAT con basura. Ahora en modo live recibe el mismo trato
   que cualquier bloque.
3. **Una petición podía perderse** si el secuenciador arrancaba un baile en el mismo ciclo. Ahora
   `floppy_scan` acusa cada petición (`lz_acc_o`) y la máscara reintenta si no ve el acuse en 8 ciclos.
4. **El fallo de una pista sobrevivía al cambio de disquete** (`lz_fail`): tras sacar y meter el
   disquete no se reintentaba. `swap_evt_i` lo borra.
5. **Disquete protegido contra escritura = bucle sin fin** (ya existía antes de M5): la reescritura
   se rechazaba, el permiso bajaba y volvía a subir al instante. `wb_trigger` no reintenta hasta que
   haya una escritura nueva del CPC, un cambio de disquete o ya no quede nada pendiente; y una
   escritura imposible ya no mantiene el motor encendido.
6. **Un fallo del propio banco de pruebas:** los errores se contaban en una señal que aún no se había
   actualizado al imprimir el resumen, así que un fallo en la última comprobación se perdía.

## 5. Qué cubre la simulación (`sim/run_sim.sh`)

Cuatro bancos: `tb_disk_ident` (detección), `tb_mask` (máscara sola con un secuenciador falso que se
porta mal), `tb_mount` (montajes contra el modelo del u765) y `tb_live` (sistema entero). `tb_live`
ejecuta las piezas reales (`req_mask`, `floppy_scan`, `floppy_phys`, `disk_ident`,
`live_glue`) con modelos de la unidad (pasos, pista 0, índice, pestillo de `/DSKCHG`), del MFM,
del escritor, del Shell y de AMSDOS (motor encendido y apagado 3 s después). 14 escenarios, con
tiempos máximos en todos: arranque, CAT de pista cargada, carga bajo demanda, arranque en frío,
cambio caliente y frío, tres cambios seguidos sin pasos de cabeza, escritura, cambio después de
escribir, SAVE en disco nuevo, petición durante una reescritura, unidad vacía, formateo/copia de
disco entero seguido de CAT, reset hard seguido de cambio de disquete.

La simulación **encontró un fallo real** que ninguna prueba en hardware había visto: tras sacar y
volver a meter el disquete, la pista que había fallado con la unidad vacía no se recargaba, porque la
máscara recordaba el fallo (`lz_fail`). Corregido con `swap_evt_i`.

### Prueba de mutaciones (`sim/mutate.sh`)

Reintroduce a propósito cada fallo histórico en una copia del código y comprueba que alguna simulación
lo detecta (montaje sin esperar al reposo, glitch de petición, LBA 0 que pasa siempre, sin espera por
mecánica parada, sin detección caliente/fría, sin reintento de petición perdida, sin olvido de fallo,
el secuenciador que muere sin disquete, el bucle con disquete protegido). Una mutación que sobrevive
significa que esa simulación no protege contra ese fallo. Resultado en `sim/mutate_report.txt`.

## 6. Lo que la simulación NO cubre

* El u765 real (comando en vuelo + `tinfo_flush`), la lógica de emisión de montajes de `main.vhd`
  (`tinfo_proc`) y `floppy_copy`/`floppy_write` reales: están modelados o ausentes.
* Que AMSDOS se entere de un cambio de disquete. Hoy se confía en que releer el directorio en cada
  `CAT` basta (en un CPC real tampoco hay señal de cambio).
* El primer comando tras un cambio **en frío** puede usar la lista de sectores vieja del u765 si el
  CPC lo lanza antes de que el motor encendido invalide la caché (sin comprobar).

## 7. Diagnóstico en el volcado

`Dump diagnostics` escribe en 0x8B.. un instantáneo (mecánica, ready, índice, `/DSKCHG`, estado de
la máscara y del secuenciador, contadores) y un anillo con los últimos 22 eventos con su tiempo.
Se lee con `.research/decode_tlm.ps1` (llama a `decode_diag.ps1`). Un solo volcado dice qué pasó y
en qué orden, sin adivinar.
