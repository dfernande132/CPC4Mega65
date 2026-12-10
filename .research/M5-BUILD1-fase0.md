# M5 build 1 — La fase 0, construida como esqueleto del mecanismo real

**Rama `dev-m5`, base `6b1d2ee`. Especificación para revisar ANTES de escribir RTL.**
Builds: **M5001** en adelante.

---

## 1. La idea: el instrumento ES el mecanismo

El instrumento 2 que le pedí al otro hilo (retardo selectivo del TrackInfo) y el enmascarado
del diseño §5.1 son **la misma cosa con distinto disparador**:

| | Enmascarar hasta que… | Para qué |
|---|---|---|
| Build 1 (fase 0) | …pasen N ms | medir cuánto aguanta AMSDOS |
| Build final | …la pista esté cargada del disco | el relleno perezoso |

Así que se construye una vez. La build 1 lleva el temporizador; la build final sustituye el
temporizador por "pista presente" y el RTL de alrededor no cambia.

**Ventaja secundaria**: la build 1 da gratis el instrumento 3 (cuántas veces cambia de pista
un juego), que es el que ve a los trackloaders y que el análisis del directorio CP/M no puede
medir.

## 2. Qué hace exactamente

En `main.vhd`, dominio `clk_main_i`, **antes** del CDC `i_cdc_u765_main2qnice`
(`main.vhd:1540`):

```
   u765_sd_rd/wr ──►┌──────────────┐──► (al CDC, y de ahí a vdrives/Shell)
                    │   máscara    │
   u765_sd_lba ────►│              │
                    └──────┬───────┘
                           │ pista distinta de la anterior  ->  retener N ms
                           v
                    contadores de telemetría
```

Cuando llega una petición cuya **pista es distinta de la última servida**, se retiene
`sd_rd`/`sd_wr` durante N ms y luego se suelta. El resto pasan de largo sin tocar.

Eso reproduce el peor caso del relleno perezoso: se paga el retardo **una vez por cambio de
pista**, que es exactamente donde la arquitectura real lo pagará.

## 3. Traducción LBA → pista (invariante I4)

La imagen que genera `floppy_dsk` tiene tamaño de pista **fijo**:

```
C_TRACK_SIZE = 256 (Track-Info) + 9*512 (datos) = 4864
byte(pista t) = 256 + t*4864          ; los 256 primeros son la cabecera de disco
byte          = LBA * 512
```

**Sin divisores.** Dividir por 4864 es caro y no hace falta: se mantiene la pista actual con
sus límites en bytes y, cuando el LBA cae fuera, se busca incrementalmente sumando o restando
4864. Como mucho 40 iteraciones a 64 MHz = 40 ciclos, nada al lado de los 200 ms que se van a
esperar.

```
  lo = 256 + cur*4864 ;  hi = lo + 4864
  si byte < lo  -> cur = cur-1, recalcular ; repetir
  si byte >= hi -> cur = cur+1, recalcular ; repetir
  si no -> cur es la pista
```

## 4. Las tres salvaguardas (diseño §5.1)

**S1 — LBA 0 pasa SIEMPRE.** El escaneo de montaje pide ese bloque (`u765.sv:481-489`,
`sd_rd_mount`); si se enmascara, el disco no monta nunca. Además LBA 0 contiene a la vez la
cabecera de disco (bytes 0-255) y la Track-Info de la pista 0 (256-511), así que no es
atribuible a una pista concreta. Regla: **sólo se enmascara con `LBA >= 1`**.

**S2 — La traducción se hace una vez y se comprueba.** Si la búsqueda incremental no
converge en 45 iteraciones, se suelta la máscara y se cuenta el evento. Enmascarar la
petición equivocada cuelga la máquina.

**S3 — TOPE DE TIEMPO, OBLIGATORIO.** La máscara se suelta **siempre** al vencer el
temporizador, pase lo que pase. En la build 1 es trivial porque el disparador ya es un
temporizador; la regla se escribe aquí porque en la build final, cuando el disparador sea
"pista cargada", es donde está el peligro: sin disquete la carga no termina nunca, el `u765`
espera indefinidamente y **el CPC se cuelga sin salida**.

Este proyecto ya cometió ese fallo exacto en `floppy_write.vhd:175-193` (M4052): *"Sin
disquete ese pulso NO LLEGA NUNCA … Y no había salida - ni por tiempo ni por cancelación. La
cadena entera se quedaba parada."* Tope: **1 s**, cinco vueltas, imposible de confundir con
un motor lento.

## 5. Control desde el menú

Un radio de cuatro valores, grupo nuevo:

```
 FDC block delay
   Off        (0 ms)   <- por defecto
   100 ms
   200 ms
   400 ms
```

`OPTM_SIZE` sube de 40 a 45 (título + 4 opciones) → hay que **regenerar el `m2mcfg`** y
revisar `OPTM_DY`. El `m2mcfg` viejo de 40 bytes **debe borrarse**: el precedente de
`DECISIONES.md` es un QNICE colgado con el teclado muerto que sobrevivía al reset.

## 6. Telemetría

Al bloque `CPCTLM` existente, con versión de mapa nueva:

| Registro | Qué |
|---|---|
| `tlm_trkchg` | cambios de pista detectados (= recargas que costaría el relleno perezoso) — **el instrumento 3** |
| `tlm_mask_ms` | tiempo total enmascarado, en ms |
| `tlm_mask_max` | la retención más larga, en ms |
| `tlm_lba_bad` | traducciones que no convergieron (S2); debe ser **0** |
| `tlm_delay_cfg` | el valor de retardo activo, para que el volcado sea autocontenido |

`tlm_delay_cfg` no es opcional: sin él, dentro de un mes un `.dsk` de esta tanda es
indistinguible de uno normal. Es la lección del `CYCLES` efectivo que el otro hilo ya aplicó.

## 7. Cómo se mide

Para cada valor (0 / 100 / 200 / 400), con la **misma SD y la misma imagen**:

1. Reset, seleccionar el retardo.
2. `CAT` → ¿funciona? tiempo.
3. `RUN"` de Bruce Lee, **cronómetro** → ¿carga entera? tiempo.
4. `Dump telemetry` → decodificar y anotar los cinco contadores.

**Verificar que el instrumento actúa** (lección M4023): el tiempo debe subir
aproximadamente `tlm_trkchg × retardo`. Si con 200 ms el juego tarda lo mismo que con 0, la
opción no está llegando al hardware y el resultado no vale.

## 8. Criterio de éxito

| Resultado | Qué significa |
|---|---|
| Carga bien con **400 ms** | margen de sobra. El relleno perezoso va adelante tal cual |
| Carga bien con **200 ms**, falla en 400 | justo: hace falta el seguimiento de cabeza (§4 del diseño) para bajar el peor caso de 430 a 215 ms |
| Falla ya en **100 ms** | el relleno perezoso bajo demanda no sirve; hay que **precargar** la pista siguiente mientras el CPC procesa la actual, y el diseño cambia |
| `tlm_lba_bad` ≠ 0 | la traducción está mal: arreglar antes de creerse nada de lo demás |

Y en todos los casos, `tlm_trkchg` responde por fin cuántas pistas toca un juego **de
verdad**, incluidos los trackloaders que el directorio CP/M no ve (Prince de Perse sale con
1 pista declarada ocupando el disco entero).

## 9. Lo que esta build NO lleva

Ni mapa de presentes, ni lectura física bajo demanda, ni modo una-pista de `floppy_scan`, ni
árbitro de cabeza. **Nada del camino de datos cambia**: si el retardo está en Off, la build
es funcionalmente idéntica a la v1.0. Eso es deliberado — un instrumento que altera lo que
mide no sirve.

## 10. Ficheros

| Fichero | Cambio |
|---|---|
| `main.vhd` | la máscara, la traducción, los contadores |
| `config.vhd` | el radio del menú, `OPTM_SIZE` 40→45, número de build |
| `floppy_dsk.vhd` | los cinco registros nuevos en el bloque de telemetría |
| `.research/decode_tlm.ps1` | decodificar el mapa nuevo |

**No se toca**: `u765.sv`, `mega65.vhd`, `clk.vhd`, M2M, `floppy_mfm`, `floppy_write`,
`floppy_copy`, `floppy_scan`, `floppy_phys`.

`mega65.vhd` y `clk.vhd` quedan libres a propósito: son los que toca la v1.1 del
flicker-free.
