# M5 — La disquetera física en vivo: diseño cerrado

**Rama `dev-m5`, base `9eb151d`. Propuesta para revisar. No hay RTL escrito.**

Objetivo, en tus palabras: *"que lea cuando se hace un CAT o que se cargue algo con el LOAD,
no como ahora, que tenemos que leer el disco entero al principio"*, sin perder la lectura de
`.dsk` desde la SD.

---

## 1. La propuesta en una página

**Relleno perezoso por pista.** El `u765` no se toca. Lo único que cambia es *cuándo* se
rellena cada pista del buffer de montaje: hoy las 40 al montar, con esto la que haga falta
cuando haga falta.

```
  el u765 pide el TrackInfo de la pista T   (lo hace solo, tras cada seek)
            |
            v
    ¿está T en el buffer?  --si-->  servir desde RAM        (microsegundos)
            |
            no
            v
    leer T del disco físico  ->  1 vuelta (~215 ms)
    floppy_mfm la decodifica, floppy_dsk la escribe en el buffer, T pasa a presente
            |
            v
    servir desde RAM
```

**Por qué el `u765` no se toca:** no habla con la SD ni con la disquetera. Pide bloques y el
firmware QNICE se los sirve del buffer de 256 KB en BRAM (`mega65.vhd:308-310`). Y
`floppy_dsk` ya escribe en ese mismo buffer por el puerto B. La costura está entre el
firmware y el buffer, no en el FDC.

**El grueso del trabajo es firmware QNICE**, no RTL.

## 2. Por qué es viable: lo que está medido

| Pregunta | Respuesta | Cómo se supo |
|---|---|---|
| ¿Tolera AMSDOS esperas largas? | **Sí, ≥ 410 ms** | Test de estrés M4058: disco a 150 RPM, Bruce Lee carga (31 s → 53 s) |
| ¿Aborta el `u765` si el firmware tarda? | **No, espera indefinidamente** | `u765.sv:1224-1276`: el decremento de `i_timeout` vive dentro de la rama `!sd_busy_sector`, así que el contador de overrun se congela durante la espera |
| ¿Hay que construir anticipación? | **No, ya existe** | `u765.sv:570-605`: tras cada seek, `seek_state 3` pide el TrackInfo de la pista nueva **desde el reposo**, antes de que llegue ningún READ |
| ¿Cuántas pistas toca un juego? | **6-16 de 40** | Directorio CP/M de las 26 imágenes (`scratchpad/pistas.ps1`) |
| ¿Se puede corromper por bloques no alineados? | **No** | El `u765` hace read-modify-write (`EXEC5`/`EXEC7`), que preserva lo que el CPC no toca |
| ¿Se puede volcar al disco una pista mal leída? | **No** | `floppy_copy.vhd:330-333`: `wb_blk` bloquea la reescritura si `ok = 0` |

## 3. Lo que gana el usuario

| Disco | Pistas usadas | Coste perezoso | Pre-lectura de hoy |
|---|---|---|---|
| Bomb Jack | 6 / 42 | **1,5 s** | 9,0 s |
| Batman The Movie | 9 / 43 | **2,1 s** | 9,2 s |
| Bruce Lee | 11 / 40 | **2,6 s** | 8,6 s |
| Ghosts 'N' Goblins | 15 / 40 | **3,4 s** | 8,6 s |
| Green Beret | 16 / 40 | **3,7 s** | 8,6 s |
| CP/M Plus (disco lleno) | 39 / 40 | 8,6 s | 8,6 s |

Un juego gana 5-6 segundos. Un disco lleno empata **en el acumulado**, pero esa no es la
comparación que importa:

* **Hoy**: 8,6 s siempre, al montar, aunque sólo quieras hacer `CAT`.
* **Con esto**: 0,2 s para un `CAT`; después, sólo lo que uses. Y lo ya leído se queda en el
  buffer, así que la segunda pasada es gratis.

**Límite conocido de esta tabla:** cuenta sólo las pistas que el directorio CP/M declara.
Prince de Perse sale con 1 pista y Dynamite 4 con 1, ocupando ambos el disco entero: son
trackloaders que leen por firmware fuera del sistema de ficheros. **Las cifras son un límite
inferior**, y por eso el instrumento 3 sigue mereciendo la pena — es el único que los ve.

## 4. Presupuesto de latencia

| Concepto | Sin seguimiento de cabeza | Con seguimiento |
|---|---|---|
| Seek físico | 3 ms × pistas | ya hecho, en paralelo |
| Asentamiento | 15 ms | ya hecho |
| Una vuelta | 200 ms | 200 ms |
| **Peor caso** | **~430 ms** | **~215 ms** |

El `u765` hace el seek paso a paso temporizado (`fast => '0'`, `main.vhd:1467`). Si
`floppy_phys` sigue ese movimiento en paralelo, cuando llegue la petición de TrackInfo la
cabeza ya está colocada. Eso mete el peor caso **por debajo de los 410 ms demostrados**, en
vez de justo por encima.

Segunda vuelta (+200 ms) sólo si faltan sectores, que es la lógica de `expect_i` (M4022) y ya
existe.

## 5. Componentes

| # | Qué | Dónde | Tamaño |
|---|---|---|---|
| 1 | Mapa de pistas presentes (40 bits) + invalidación | RTL nuestro | pequeño; `ok_map_o` ya es casi esto |
| 2 | Modo "lee sólo la pista T" | `floppy_scan.vhd` | cambio de secuenciador, no de decodificación |
| 3 | **Enmascarado de `sd_rd`/`sd_wr` mientras la pista falte** | `main.vhd` / `mega65.vhd` | **el mecanismo clave — ver §5.1** |
| 4 | Disparo de la lectura y traducción LBA→pista | RTL nuestro (o el hook ya existente) | mediano |
| 5 | Seguimiento de cabeza (opcional, §4) | `floppy_phys` + `pcn` del `u765` | amplía una excepción existente |
| 6 | Árbitro de la cabeza | ver §7 | mediano |

**Qué NO cambia:** `floppy_mfm`, `floppy_write`, `floppy_copy`, el `u765`, **M2M**, y el
camino de las imágenes desde la SD. Si la unidad no es la física, no pasa nada distinto de
hoy — tu restricción se cumple por construcción.

### 5.1 Cómo se retrasa la petición SIN tocar M2M

El sistema de vdrives vive en el framework: `M2M/rom/vdrives.asm`, llamado desde
`HANDLE_IO` (`shell.asm:179`). O sea que **quien sirve los bloques al `u765` es el Shell de
M2M, no nuestro firmware**. La conclusión natural sería que hay que modificar M2M para que
espere. No hace falta, por dos razones.

**Primera: la petición se puede retener antes de que el Shell la vea.** Las señales
`qnice_sd_rd` / `qnice_sd_wr` salen del `u765`, pasan por `main.vhd` y llegan a `vdrives`
(`mega65.vhd:546-551`). Son **cables nuestros**. Basta con enmascararlas mientras la pista
pedida no esté en el buffer:

> **Dónde exactamente: `main.vhd`, en dominio core, ANTES del CDC.** El cruce
> `main → qnice` es `i_cdc_u765_main2qnice` (`main.vhd:1540-1555`) y se alimenta de
> `u765_sd_rd` / `u765_sd_wr` / `u765_sd_lba`, todas en `clk_main_i`. Enmascarar ahí tiene
> tres ventajas: el mapa de presentes vive en el mismo dominio que `floppy_phys`,
> `floppy_mfm` y `floppy_scan` (cero CDC nuevo); `u765_sd_lba` *"se fija en el MISMO ciclo
> que sd_rd/sd_wr"* (comentario de `main.vhd:1534`), así que la pista se puede traducir en
> el instante de decidir; y **`mega65.vhd` no se toca**, lo que evita chocar con la v1.1
> del flicker-free, que toca `clk.vhd` y `mega65.vhd`.

```
  u765  --sd_rd-->  [máscara: ¿está la pista?]  --sd_rd-->  vdrives (M2M)  -> Shell
                            |  no
                            v
                    dispara la lectura física de esa pista
```

El Shell **nunca llega a ver la petición**, así que no hay nada que enseñarle a esperar. El
`u765` se queda con `sd_busy_sector = 1` esperando un ack que no llega, y eso ya sabemos que
tolera indefinidamente (§2, traza en el apéndice). Cuando la pista está cargada se levanta la
máscara, el Shell atiende como siempre y lee del buffer, que ya tiene los datos buenos.

Es el mismo punto donde M4018 insertaba su retardo artificial, sólo que condicionado a la
presencia de la pista en vez de a un temporizador.

**Segunda: si hiciera falta tiempo de CPU, el enganche ya existe.** `HANDLE_CORE_IO` es la
excepción `core-io-hook` que este proyecto ya tiene documentada (tomada de AExp) y que se
llama en **cada** iteración de `HANDLE_IO`, justo antes del bucle de vdrives
(`shell.asm:_HANDLE_IO_0`). Da una rodaja de tiempo en el bucle principal y también en los
bucles de espera bloqueantes.

**Conclusión: cero excepciones nuevas al framework.** M2M se queda intacto, que es
exactamente la disciplina de AExp — su excepción 7 (`floppy-pins`) routea los pines
*board top → core*, dejando `framework.vhd` sin tocar.

#### Por qué el enmascarado es seguro sobre estas señales

El handshake `fdc` ↔ `sdcontrol` es de **niveles mantenidos hasta el acuse**, no de pulsos
(`DECISIONES.md`, análisis de dominios de M2; y en el código: `sd_rd` sólo baja con
`ack[5:4] == 2'b10`, `u765.sv:287-291`). Un nivel se puede retener y soltar sin perder la
petición; un pulso no. Esto es lo que hace viable el mecanismo, y hay que reverificarlo si
alguna vez se toca ese handshake.

#### PLAN B: tocar M2M (decidido: sólo si el enmascarado se atasca)

Acordado con el usuario el 2026-09-21: **plan A el enmascarado, plan B modificar
`vdrives.asm`** para que el Shell sepa esperar. El plan B costaría una excepción nueva en
`doc/m2m/exceptions.md` y haría el framework más difícil de actualizar, así que sólo se
activa con causa. Los disparadores, pre-registrados para que la decisión no sea a ojo:

| Disparador | Qué lo delataría |
|---|---|
| El Shell pierde peticiones al soltar la máscara | el `u765` se queda colgado con `sd_busy_sector = 1` y el CPC no avanza |
| Hace falta distinguir el tipo de bloque y el LBA no basta | no se puede saber si una petición es de TrackInfo o de sector sin mirar `sd_buff_type`, que es interno del `u765` |
| El bucle de vdrives reacciona mal a una petición retenida y liberada | mount o cambio de imagen se rompen |

#### Tres salvaguardas obligatorias en el plan A

**S1. Dejar pasar siempre el escaneo de montaje.** El `u765` pide el LBA 0 con
`sd_rd_mount` (§5.2). Si se enmascara, el disco no monta nunca. La máscara sólo puede
aplicarse a peticiones que se traduzcan a una pista concreta.

**S2. La traducción LBA→pista se hace una vez y se comprueba** (invariante I4). Enmascarar
la petición equivocada cuelga la máquina o sirve otra pista.

**S3. EL ENMASCARADO NECESITA TOPE DE TIEMPO.** Si la lectura física no termina nunca — sin
disquete, error de recalibrado, motor que no arranca — la máscara no se levanta, el `u765`
espera indefinidamente (que es justo lo que lo hacía viable) y **el CPC se cuelga sin salida**.

Este proyecto ya cometió exactamente este fallo una vez, en `floppy_write.vhd:175-193`
(M4052):

> *"W_WAIT_IDX espera un pulso de índice para arrancar la pista en el sitio bueno. Sin
> disquete ese pulso NO LLEGA NUNCA: el motor gira, el plato no. Y no había salida - ni por
> tiempo ni por cancelación. La cadena entera se quedaba parada … Motor girando hasta que el
> usuario lo desmarcase a mano."*

La solución de entonces sirve ahora: un tope de 1 s (cinco vueltas, imposible de confundir
con un motor lento) y una salida por la vía de error que ya existe. Al expirar, se levanta la
máscara y el Shell sirve lo que haya en el buffer; el `u765` leerá una pista vacía y dará un
error honesto al CPC, que es lo que hace un disquete ilegible de verdad. **Nunca un cuelgue.**

### 5.2 Montar sigue siendo barato: el escaneo sólo lee 512 bytes

Comprobado en `u765.sv:477-521`: al montar, `image_scan_state` lee **únicamente el primer
bloque** (`sd_rd_mount`, LBA 0) y de ahí saca la firma (`'M'`/`'E'`), el número de pistas
(0x30), las caras (0x31) y el tamaño de pista (0x33); los offsets de las 40 pistas los
**calcula aritméticamente** (`i_track_offset + i_track_size`).

**No lee ni una Track-Info ni un byte de datos.** Así que montar no dispara ninguna lectura
física: basta con que los primeros 512 bytes del buffer tengan una cabecera de disco válida,
que `floppy_dsk` ya sabe escribir (`DS_DISKHDR`) sin tocar el disquete.

Es lo que hace viable el relleno perezoso. Si el escaneo hubiese recorrido las cabeceras de
pista, montar habría cargado el disco entero y no habría nada que hacer.

## 6. Invariantes de seguridad

**I1. La unidad de carga es la pista completa: Track-Info y datos, nunca sólo la cabecera.**
Si se cargase sólo el TrackInfo, el `u765` creería conocer la pista con los datos a cero, y
una escritura del CPC entraría sobre ceros con `ok = 1`. Es la única forma de romper I2.

**I2. No se vuelca al disco ninguna pista que no se haya leído entera.** Ya implementado:
`wb_blk` (`floppy_copy.vhd:332`).

**I3. Un cambio de disco vacía el mapa de presentes.** `f_diskchanged_i` existe; el fallo
sería no usarla y servir pistas del disquete anterior.

**I4. El número de pista que pide el `u765` se traduce una sola vez y se comprueba.**
Traducir mal un LBA sirve otra pista sin ningún síntoma — la misma clase que el
`unsigned * natural` que costó *"un disco que se leía sin errores y salía vacío"*.

**I5. Una pista cargada con huecos se marca presente-pero-incompleta**, no presente a secas.
`floppy_mfm` ya publica por pista los CRC fallidos y qué sectores faltan.

**I6. Toda operación que modifique el disquete por fuera del `u765` invalida el mapa de
presentes.** Son `FORMAT WHOLE DISK !!` y `COPY IMAGE TO DISK !!`, las dos del menú.

Este invariante **no existe hoy y M5 lo hace obligatorio**. Escenario de corrupción, que es
real:

1. El CPC usa el disquete; el relleno carga las pistas 0-10 en el buffer.
2. El usuario formatea con `FORMAT WHOLE DISK !!` → el disquete físico queda vacío.
3. El buffer sigue marcando 0-10 como presentes, **con el contenido antiguo**.
4. El CPC lee y ve el disco viejo, que ya no existe.
5. Si escribe algo, esa pista se marca sucia y la reescritura la vuelca → **restaura datos
   antiguos sobre un disco recién formateado**.

Hoy este camino es benigno porque el buffer se llena entero al montar y formatear no ensucia
ninguna pista. Con relleno perezoso deja de serlo, y el arreglo es trivial: las dos acciones
del menú vacían el mapa al terminar. Lo caro sería no haberlo visto.

## 7. El riesgo nuevo: la cabeza pasa a tener dos dueños

Hoy el CPC lee del buffer y **la disquetera está libre**. Con M5 el CPC la usa en vivo, y la
reescritura automática puede saltar a mitad de una carga: movería la cabeza mientras el CPC
espera datos, abriría WGATE mientras el `u765` cree estar leyendo, e invalidaría la pista
recién cargada.

**Es una clase de defecto que no existe hoy y que M5 crea.** No es implementación: es un
árbitro que hay que diseñar.

El problema ya está medido para el caso actual: `tlm_gapmax_i` (M4036) es *"el hueco más
largo entre dos escrituras consecutivas del `u765`… el SUELO del plazo de espera: por debajo
de él, el automático salta a mitad de una operación del CPC"* (`floppy_dsk.vhd:108-110`).
Con M5 se agrava porque además se mueve la cabeza.

**Propuesta:** la reescritura sólo arranca con **el motor del CPC parado** (AMSDOS lo apaga
unos segundos después de acabar; el latch existe, `main_floppy_motor` en `mega65.vhd:330`), y
una vez arrancada puede **abortar** si el CPC vuelve a pedir disco. El grano de aborto es la
**pista**: abortar a mitad de una pista es seguro — queda sucia y se reintenta — pero abortar
a mitad de una escritura no lo es.

## 8. Limitaciones conocidas

**Protecciones.** El buffer es una imagen EDSK, así que sólo representa lo que EDSK
representa. La pista 1 de Dynamite 4 (campos solapados) seguirá sin funcionar. Coherente con
*"si luego no lee discos anticopia o no, eso lo iremos mejorando poco a poco"*, y el camino
queda abierto: el caché puede pasar de "EDSK por pista" a "campos crudos por pista" sin
tocar el resto.

**Formatear: hay DOS caminos y sólo uno es un no-op.** Distinción importante, que me costó
una corrección del usuario (él formatea con M4 y el disco le queda formateado — y tiene
razón):

| Camino | Quién lo dispara | Qué hace |
|---|---|---|
| `FORMAT WHOLE DISK !!` (`config.vhd:394`) | el usuario, desde el menú | `floppy_write` formatea el disquete **físico**. **Funciona** (M4C1, probado en hardware) y **no pasa por el `u765`** |
| FORMAT TRACK | una utilidad corriendo **dentro** del CPC | el `u765` lo acepta, devuelve éxito y no toca nada |

El segundo es el no-op: `u765.sv:1347` lo dice literalmente (`//doesn't modify the media`).
Consume los bytes del comando y los 4 por sector, devuelve status 0/0/0 y no escribe nada ni
marca nada sucio. Ya es así hoy y M5 no lo empeora.

Matiz: una utilidad de formateo del CPC manda FORMAT TRACK **y después escribe el directorio
vacío** con WRITE DATA, que sí funciona. Así que el disco queda "formateado" a ojos de un
`CAT` aunque los datos antiguos sigan físicamente ahí.

El primer camino **sigue funcionando igual con M5**, porque no toca el `u765`. Pero crea un
problema nuevo — ver I6.

Oportunidad apuntada, fuera de alcance: con los pasos 2-5 del copiador `floppy_write` sabrá
formatear una pista con parámetros arbitrarios, así que implementar FORMAT TRACK de verdad
sería capturar los parámetros del comando y dispararlo.

## 9. Fases

| Fase | Qué | Criterio de éxito |
|---|---|---|
| ~~0~~ | ~~Medir con el instrumento 2~~ | **SUPERADA 2026-09-22.** Con 400 ms de retardo por cambio de pista, Ghosts 'N' Goblins carga (40 s vs 31,5 s de control); `lbabad = 0`. M5 necesita ~215 ms: **factor 2 de margen**. Además se midió que el 48-100 % de la retención se **absorbe** en huecos donde el CPC ya esperaba. Detalle en `M5-FLUX.md` §sesión 6 |
| 1 | Mapa de presentes + invalidación | Telemetría: se llena al leer, se vacía al expulsar |
| 2 | `floppy_scan` modo una-pista | Leer la pista 7 sola; el buffer sólo cambia ahí |
| 3 | Firmware: relleno perezoso con espera | `CAT` funciona y el mapa marca 1-2 pistas |
| 4 | `LOAD` de un juego | Carga igual que hoy; el mapa marca las pistas que tocó |
| 5 | Árbitro de la cabeza | La reescritura no arranca con el motor en marcha, y aborta por pista |
| 6 | Escritura extremo a extremo | Guardar, expulsar, releer, comprobar que persiste |
| 7 | Quitar la pre-lectura del camino normal | Montar no lee nada; el montaje baja a cero |

**La fase 0 decide si esto sigue adelante tal cual.**

## 10. Lo que queda por medir

1. **La fase 0**, y es bloqueante. El test de estrés midió la espera *rotacional* dentro del
   `u765` (`RW_DATA_EXEC3`). Aquí la espera es la de un **bloque** (`sd_busy_sector`), que es
   otro punto del protocolo. El `u765` no aborta —está trazado— pero AMSDOS puede tener otro
   timeout. El instrumento 2 mide exactamente ese punto, y no por casualidad: el retardo
   selectivo del TrackInfo **es** el coste de esta arquitectura, medido donde se paga.
2. **Instrumento 3**: cuántas pistas toca un trackloader de verdad. Decide si el relleno
   perezoso basta para Prince de Perse y compañía.
3. **`tlm_gapmax_i` con el CPC usando la disquetera en vivo**: dimensiona el árbitro de §7.

---

## Apéndice: evidencia

Trazas y cálculos que sostienen lo de arriba, por si hay que revisarlos.

**El `u765` no aborta esperando un bloque** — `u765.sv:1224-1276`:

```verilog
COMMAND_RW_DATA_EXEC6:
if (!sd_busy_sector & sd_rd_sector == 2'b00 & sd_wr_sector == 2'b00) begin
   ...
   end else if (!i_timeout) begin
      status[1] <= 8'h10;              // overrun
   ...
   end else begin
      i_timeout <= i_timeout - 1'd1;   // el UNICO decremento
   end
end else begin                         // aqui cae mientras sd_busy_sector = 1
   sd_rd_sector <= 0;
   sd_wr_sector <= 0;
end
```

`sd_busy_sector` sube al lanzar la petición (línea 308) y sólo baja con el flanco del ack
(287-291). No hay otra salida. El `OVERRUN_TIMEOUT` de 1 ms es del lado CPU y sólo corre
cuando el bloque ya está.

**La anticipación ya existe** — `u765.sv:570-605`: `seek_state 1` marca
`image_trackinfo_dirty` al empezar a mover la cabeza; `seek_state 0` dispara `seek_state <= 3`
en cuanto esa marca está puesta, **desde el reposo**; `seek_state 3` pide el bloque de
TrackInfo. Secuencia real: SEEK → cabeza moviéndose → TrackInfo → READ.

**Los sectores no están alineados a 512**:

```
offset(sector s, pista t) = 512 + t*4864 + s*512      ;  4864 mod 512 = 256
```

Pistas pares alineadas, impares desplazadas 256 B. El read-modify-write del `u765` lo
absorbe (§2), pero explica por qué `EXEC7` parte los sectores y por qué existe
`i_write_prev`.

**El reloj del modelo rotacional es correcto** — `u765.sv:464-473`: `i_current_drive` alterna
en cada pulso de `ce` y el contador sólo avanza en uno de cada dos, así que la base de tiempo
es `ce/2` = 4 MHz con `cen_u765` a 8 MHz (`main.vhd:828`). Con `CYCLES = 4000`: byte de
32 µs, vuelta de 205 ms, 300 RPM. Correcto.

**Herramientas** (en el scratchpad de la sesión; mover a `.research/` si han de sobrevivir):
`edsk.ps1` (decodificador EDSK por sector), `anomalas.ps1` (pistas fuera del formato DATA con
presupuesto de bytes), `barrido.ps1` (clasificación de la colección), `pistas.ps1` (pistas
tocadas por fichero vía directorio CP/M).
