# CPC4MEGA65 M5018: decodifica el DIAGNOSTICO EN VIVO de un volcado .dsk (bytes 0x8B.. de la cabecera):
# un instantaneo del estado de la gestion del disquete y el anillo de los ultimos 22 eventos.
# Lo escribe floppy_dsk (DS_TLM, indices 87..197) a partir de main.vhd (trace_proc / trace_pack).
param([Parameter(Mandatory=$true)][string]$dsk)

$b = [System.IO.File]::ReadAllBytes($dsk)
if ([System.Text.Encoding]::ASCII.GetString($b, 0x34, 6) -ne "CPCTLM") { "*** sin telemetria"; exit 1 }
if ($b[0x3A] -lt 0x0A) { "(este volcado es de una build sin diagnostico en vivo)"; exit 0 }

$base = 0x8B
function E8($i)  { [int]$b[$base + $i] }
function E16($i) { [int]$b[$base + $i] + 256 * [int]$b[$base + $i + 1] }
function Bit($v, $n) { (($v -shr $n) -band 1) }

$mkNames = @('IDLE','FIND','WAIT','PASS','LAZY','SETTLE','BUSY','?')
$scNames = @('IDLE','WAIT_READY','READ_ARM','READ','EVAL','SEEK','DONE','FMT_ARM','FMT','LIVE_IDLE','?','?','?','?','?','?')

$fa = E8 0; $fb = E8 1; $sd = E8 2
""
"--- DIAGNOSTICO EN VIVO (instantaneo al volcar) ---"
"  mecanica encendida (phys_en) : {0}    lista (ready): {1}    disco (indice): {2}" -f (Bit $fa 1), (Bit $fa 2), (Bit $fa 3)
"  secuenciador libre (lz_rdy)  : {0}    modo live arrancado: {1}" -f (Bit $fa 5), (Bit $fa 0)
"  reescritura en curso         : {0}    montaje pendiente: {1}" -f (Bit $fa 6), (Bit $fa 7)
"  motor del CPC                : {0}    /DSKCHG (nivel crudo): {1}  (0 = cambiado)" -f (Bit $fb 4), (E8 3)
"  pistas sucias: {0}   sucias Y regrabables: {1}   lz_first: {2}" -f (Bit $fb 7), (Bit $fb 6), (Bit $fb 5)
"  mascara: {0}" -f $mkNames[$fb -band 7]
if ((Bit $fb 3) -eq 1) { "  *** DIAGNOSTICO CONGELADO POR TORMENTA DE PETICIONES (>12 bloques en 100 ms): el anillo y los LBA son los del INICIO de la tormenta ***" }
"  secuenciador: {0}   live_mode={1} one_mode={2} dance_only={3} cold_pend={4}" -f $scNames[$sd -band 15], (Bit $sd 4), (Bit $sd 5), (Bit $sd 6), (Bit $sd 7)
""
"  cambios de disquete  en caliente: {0}   en frio: {1}" -f (E16 4), (E16 6)
"  tinfo_flush: {0}   montajes: {1}   reescrituras: {2} iniciadas / {3} terminadas" -f (E16 8), (E16 10), (E16 12), (E16 14)
"  mascara en BUSY: {0} veces   BUSY agotado (3,5 s): {1}" -f (E16 16), (E16 18)
"  reloj del core al volcar: {0} ms" -f (E16 20)

$ptr = E8 22
$NRING = 16
$names = @{
  1='cambio de disquete CALIENTE'; 2='cambio de disquete FRIO'; 3='tinfo_flush'; 4='MONTAJE (remount)';
  5='inicio reescritura'; 6='fin reescritura'; 7='peticion de pista'; 8='pista cargada';
  9='mascara -> BUSY'; 10='BUSY agotado'; 11='LAZY agotado'; 12='secuenciador cambia';
  13='mecanica on/off'; 14='motor CPC'; 15='ready'; 16='disk_in'; 17='montaje pendiente';
  18='mapa vaciado (ok_clr)'; 19='pista reescrita'; 20='/DSKCHG crudo cambia'; 21='mascara cambia' }
""
"--- ULTIMOS EVENTOS (del mas antiguo al mas reciente) ---"
"      ms   evento"
for ($k = 0; $k -lt $NRING; $k++) {
   $slot = ($ptr + $k) % $NRING
   $code = E8 (23 + 4 * $slot); $arg = E8 (24 + 4 * $slot); $ms = E16 (25 + 4 * $slot)
   if ($code -eq 0) { continue }
   $nm = if ($names.ContainsKey($code)) { $names[$code] } else { "codigo $code" }
   $ex = ''
   switch ($code) {
      1  { $ex = "disk_in -> $arg" }
      2  { $ex = "/DSKCHG = $arg" }
      5  { $ex = "regrabables pendientes = $arg" }
      7  { $ex = "pista $arg" }
      8  { $ex = "pista $arg" }
      9  { $ex = "ready=$(($arg -shr 1) -band 1) lz_rdy=$($arg -band 1)" }
      12 { $ex = "-> " + $scNames[$arg -band 15] + " (live=$(Bit $arg 4) one=$(Bit $arg 5) dance=$(Bit $arg 6) cold=$(Bit $arg 7))" }
      13 { $ex = "-> $arg" }
      14 { $ex = "-> $arg" }
      15 { $ex = "-> $arg" }
      16 { $ex = "-> $arg" }
      19 { $ex = "pista $arg" }
      20 { $ex = "-> $arg" }
      21 { $ex = "-> " + $mkNames[$arg -band 7] }
   }
   "{0,8}   {1}  {2}" -f $ms, $nm, $ex
}

# --- bloques servidos al Shell (M5021) ---
$nb   = E16 (23 + 4 * $NRING)
$lptr = E8 (25 + 4 * $NRING)
""
"--- BLOQUES SERVIDOS AL SHELL ---"
"  total desde el arranque: $nb"
$ult = @()
for ($k = 0; $k -lt 8; $k++) {
   $slot = ($lptr + $k) % 8
   $v = E16 (26 + 4 * $NRING + 2 * $slot)
   if ($v -ne 0) { $ult += ("{0}{1}" -f $(if ($v -band 0x8000) {'W'} else {'R'}), ($v -band 0x3FF)) }
}
"  ultimos 8 (del mas antiguo al mas reciente; R=lectura W=escritura, numero = LBA): " + ($ult -join ' ')
$d2 = E16 106
if ($d2 -ne 0 -or $true) {
   ""
   "--- INTERNO DEL u765 (M5022) ---"
   "  unidad actual: {0}   sector_search: {1}   seek_state A/B: {2}/{3}   state (orden en curso): {4}  (0 = reposo)" -f (($d2 -shr 15) -band 1), (($d2 -shr 12) -band 7), (($d2 -shr 6) -band 7), (($d2 -shr 9) -band 7), ($d2 -band 63)
   "  (seek_state: 0 reposo, 3-7 recargando Track-Info; sector_search 0 reposo)"
}
"  (el LBA 0 es cabecera + Track-Info de la pista 0; pista t tiene su Track-Info en (256+t*4864)/512)"