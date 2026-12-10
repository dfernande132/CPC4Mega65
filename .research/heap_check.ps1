# CPC4MEGA65 M5003b: comprobador del presupuesto de heap del menu OSD.
#
# POR QUE EXISTE: la build M5003 arrancaba y colgaba al abrir el OSD con ERR_FATAL_HEAP2.
# AExp tiene un checker equivalente (check_osm_menu.py) precisamente porque este error es
# facil de cometer y caro de diagnosticar; aqui no habia ninguno.
#
# LAS DOS COMPROBACIONES son las de M2M/rom/options.asm:
#
#   HEAP1 (options.asm:161-177, ERR_FATAL_HEAP1)
#     estructura = 19 + caracteres de OPTM_ITEMS + 1 + N*OPTM_SIZE + 1
#     y tiene que ser <= MENU_HEAP_SIZE.
#
#     OJO CON LA N: son TRES arrays de OPTM_SIZE words (items, groups, lines) MAS UNO si el
#     core usa dependencias de menu (M2M-UPSTREAM osm-deps, options.asm:140-151: el array de
#     dependencias se copia al heap tambien). Este core las usa -hay OPTM_DEP2 en
#     OPTM_GROUPS- asi que aqui N=4. Contarlo como 3 fue el error que dejo pasar M5003.
#
#   HEAP2 (options.asm:188-230, ERR_FATAL_HEAP2)  <-- EL QUE FALLO
#     OPTM_HEAP_SIZE = MENU_HEAP_SIZE - estructura       (lo que sobra)
#     demanda        = (OPTM_DX + 2) * (vdrives + submenus + CRTROM_MAN_NUM + 1)
#     y hace falta demanda <= OPTM_HEAP_SIZE.
#
#     Son los buffers donde se construyen las cadenas que sustituyen a cada "%s", uno por
#     unidad virtual, submenu y ROM manual, mas uno de scratch. Anadir UN submenu sube la
#     demanda en OPTM_DX+2 words de golpe.
param([string]$cfg = 'E:\CPC4MEGA65\core-m5\CORE\vhdl\config.vhd',
      [string]$asm = 'E:\CPC4MEGA65\core-m5\CORE\m2m-rom\m2m-rom.asm')

$lines = Get-Content $cfg
$size = 0; $dx = 0; $dy = 0
foreach ($l in $lines) {
  if ($l -match 'OPTM_SIZE\s*:\s*natural\s*:=\s*(\d+)') { $size = [int]$matches[1] }
  if ($l -match 'OPTM_DX\s*:\s*natural\s*:=\s*(\d+)')   { $dx   = [int]$matches[1] }
  if ($l -match 'OPTM_DY\s*:\s*natural\s*:=\s*(\d+)')   { $dy   = [int]$matches[1] }
}

# OPTM_ITEMS
$in = $false; $items = @(); $chars = 0
foreach ($l in $lines) {
  if (-not $in) { if ($l -match 'constant\s+OPTM_ITEMS') { $in = $true }; continue }
  $sin = $l -replace '--.*$',''
  foreach ($m in [regex]::Matches($sin, '"([^"]*)"')) { $items += $m.Groups[1].Value; $chars += $m.Groups[1].Value.Length }
  if ($sin -match ';\s*$') { break }
}

# OPTM_GROUPS
$in = $false; $grupos = @()
foreach ($l in $lines) {
  if (-not $in) { if ($l -match 'constant\s+OPTM_GROUPS') { $in = $true } else { continue } }
  $sin = $l -replace '--.*$',''
  if ($sin -match 'OPTM_G_') { $grupos += $sin.Trim() }
  if ($sin -match '\)\s*;\s*$') { break }
}
$vdrives  = ($grupos | Where-Object { $_ -match 'OPTM_G_MOUNT_DRV' }).Count
$submenus = (($grupos | Where-Object { $_ -match 'OPTM_G_SUBMENU' }).Count) / 2
$usaDeps  = ($grupos | Where-Object { $_ -match 'OPTM_DEP' }).Count -gt 0
$narr     = if ($usaDeps) { 4 } else { 3 }

$menuHeap = 0
foreach ($l in (Get-Content $asm)) { if ($l -match 'MENU_HEAP_SIZE\s+\.EQU\s+(\d+)') { $menuHeap = [int]$matches[1]; break } }

$estructura = 19 + $chars + 1 + $narr*$size + 1
$optmHeap   = $menuHeap - $estructura
$demanda2   = ($dx + 2) * ($vdrives + $submenus + 0 + 1)

"config         : $cfg"
"OPTM_SIZE={0}  OPTM_DX={1}  OPTM_DY={2}  chars={3}" -f $size, $dx, $dy, $chars
"vdrives={0}  submenus={1}  usa OPTM_DEP={2} -> {3} arrays de OPTM_SIZE" -f $vdrives, $submenus, $usaDeps, $narr
"MENU_HEAP_SIZE : {0}" -f $menuHeap
""
"HEAP1  estructura = {0}   <= {1} ?  {2}" -f $estructura, $menuHeap, $(if ($estructura -le $menuHeap) {"OK"} else {"*** FATAL_HEAP1"})
"HEAP2  OPTM_HEAP_SIZE = {0} - {1} = {2}" -f $menuHeap, $estructura, $optmHeap
"       demanda = ({0}+2) * ({1}+{2}+0+1) = {3}   <= {4} ?  {5}" -f `
   $dx, $vdrives, $submenus, $demanda2, $optmHeap, $(if ($demanda2 -le $optmHeap) {"OK"} else {"*** FATAL_HEAP2"})
""
if ($demanda2 -le $optmHeap) { "margen libre: {0} words" -f ($optmHeap - $demanda2) }
if ($size -ne $items.Count)  { "*** OPTM_SIZE no cuadra con las lineas de OPTM_ITEMS ({0})" -f $items.Count }
if ($size -ne $grupos.Count) { "*** OPTM_SIZE no cuadra con las entradas de OPTM_GROUPS ({0})" -f $grupos.Count }
