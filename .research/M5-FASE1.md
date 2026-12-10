# M5 fase 1 — El mapa de presentes y la lectura de una pista suelta

**Rama `dev-m5`, base `6b1d2ee`. Builds M5003 en adelante.**
Especificación para revisar antes de escribir RTL.

---

## 1. Alcance: fases 1 y 2 juntas

El plan original las separaba, pero **la fase 1 sola no es verificable**: un mapa de bits que
nadie llena no se puede comprobar. Se hacen juntas:

| # | Qué | Fichero |
|---|---|---|
| 1 | Mapa de pistas presentes (40 bits) + invalidación | `main.vhd` |
| 2 | Modo "lee sólo la pista T" | `floppy_scan.vhd` |
| 3 | Los dos arreglos de instrumentación de la fase 0 | `main.vhd` |
| 4 | Telemetría del mapa | `floppy_dsk.vhd` |

**Lo que NO entra**: el relleno perezoso (fase 3). El camino de datos del CPC **no se toca**;
la máscara sigue gobernada por el temporizador del menú, no por el mapa. Todo lo nuevo está
inerte salvo que se pida a mano.

## 2. El mapa de presentes

40 bits en dominio `clk_main_i`, junto al resto de la maquinaria de disquetera.

**Se pone a 1** la pista T cuando `floppy_dsk` termina de escribirla en el buffer **y estaba
completa** — o sea, reutilizando el criterio de `ok_map`, que ya distingue "leída entera" de
"leída con huecos" (invariante I5 del diseño).

**Se pone a 0 entero** en cuatro casos:

| Evento | Por qué |
|---|---|
| Cambio de disquete (`f_diskchanged_i`) | I3: servir pistas del disco anterior |
| Desmontaje / cambio de imagen | el buffer pasa a ser otro disco |
| `FORMAT WHOLE DISK !!` | **I6**: el disquete queda vacío y el buffer conserva lo viejo |
| `COPY IMAGE TO DISK !!` | I6: idem |

Los dos últimos son el hallazgo que salió de que el usuario dijera *"pero yo formateo con la
M4 y me deja el disco formateado"*. Hoy son inocuos porque el buffer se llena entero al
montar; con relleno perezoso dejan de serlo, y el escenario es: formateas, el buffer sigue
marcando pistas presentes con el contenido antiguo, el CPC escribe, y la reescritura
**restaura datos viejos sobre un disco recién formateado**.

## 3. `floppy_scan` en modo una-pista

Hoy barre las 40 pistas de corrido. Se le añade:

```vhdl
one_trk_i   : in std_logic;                      -- pulso: lee UNA pista
one_num_i   : in std_logic_vector(6 downto 0);   -- cual
one_done_o  : out std_logic;                     -- la pista esta en el buffer
```

Es un cambio de **secuenciador**, no de decodificación: `floppy_mfm` no se toca. La pista se
lee con el mismo camino que hoy (seek, una o dos vueltas según `expect_i`, CRC por sector), y
`floppy_dsk` la escribe en su sitio del buffer.

**Cuidado con `DS_CLEAR`.** El recorrido completo empieza borrando la imagen entera a 0xE5, y
`floppy_dsk.vhd:190` explica por qué: sin eso, las zonas no escritas conservan los datos del
`.dsk` anterior y sale *"una mezcla de dos discos"*, que ya se vio en hardware. En modo
una-pista **no se puede borrar todo**, así que el borrado pasa a hacerse una sola vez al
montar/insertar, y la lectura de una pista sólo toca su Track-Info y sus datos.

## 4. Los dos arreglos de la fase 0

**`trkchg` se cuenta SIEMPRE**, también con el retardo apagado. Hoy el código cortocircuita
en `fdc_dly_i = "00"` antes de traducir el LBA, así que la medida más limpia -cuántas pistas
toca un juego sin perturbarlo- es justo la que falta. El conteo se mueve delante del
cortocircuito; la retención se queda detrás.

**Contadores separados por fase.** Un bit de "fase" conmutable desde el menú, o simplemente
un segundo juego de contadores que se congela al arrancar la carga. Objetivo: que el `CAT`,
la carga del juego y lo que pase después no se mezclen en el mismo número — en la fase 0, el
usuario tuvo que activar `Internal floppy A` al final para poder volcar, y esa actividad
también contó.

## 5. Telemetría nueva

| Registro | Qué |
|---|---|
| `tlm_present` (40 bits, 5 bytes) | el mapa de presentes en el momento del volcado |
| `tlm_onetrk` | lecturas de una pista completadas |
| `tlm_inval` | veces que se invalidó el mapa, y por cuál de los cuatro motivos |

El mapa de presentes en el volcado es lo que hace verificable toda la fase: se lee una pista
suelta y se comprueba que **ese bit y sólo ese** se encendió.

## 6. Cómo se verifica — Y AQUÍ HACE FALTA DISQUETERA

A diferencia de la fase 0, **esto no se puede probar sólo con imágenes**: hay que leer pistas
de un disquete real. No hace falta un original protegido — vale cualquier disquete de datos,
por ejemplo uno escrito con `COPY IMAGE TO DISK !!`.

| Prueba | Qué debe salir |
|---|---|
| Leer la pista 7 sola | `tlm_present` = sólo el bit 7; el resto del buffer intacto |
| Leer la 7 y luego la 20 | bits 7 y 20; las demás pistas siguen a 0xE5 |
| Expulsar y volver a meter | el mapa se vacía |
| `FORMAT WHOLE DISK !!` | el mapa se vacía (I6) |
| Recorrido completo (el de hoy) | las 40 pistas presentes, igual que antes — **prueba de no regresión** |
| Todo lo anterior con el retardo en OFF | el core se comporta como la v1.0 |

La última fila es la importante: **nada de esto debe cambiar el comportamiento actual**
mientras no se pida a mano.

## 7. Riesgos

**El `DS_CLEAR` movido.** Es el cambio con más posibilidades de romper algo que hoy funciona,
porque toca el camino del recorrido completo. La prueba de no regresión (leer el disco entero
y comparar con un volcado de la v1.0) es obligatoria antes de dar la fase por buena.

**El hold slack está en +0.001 ns** en M5002. Cualquier build nueva puede irse a negativo, así
que hay que mirar el WHS además del WNS en cada síntesis.
