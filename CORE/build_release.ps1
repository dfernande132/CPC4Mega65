# CPC4MEGA65 (v1.7, auditoria R9): build de una release con un solo comando.
#
# Hasta la v1.6 el build de una release eran varios pasos a mano: lanzar Vivado por placa,
# repetir el R6 con Performance_Explore cuando fallaba el hold de la HyperRAM (A4-01), copiar
# los informes, pasar bit2core, renombrar y calcular los SHA-256. Este script hace todo eso
# y deja en BUILDS\<version>\release-<version>-<build>\ lo mismo que se guardaba a mano:
#   CPC4MEGA65-CoreCPC-<version>-<build>_r3.cor / _r6.cor
#   reports\R3|R6\ (timing, utilizacion, CDC, metodologia, check_timing, summary.txt)
#   build_R3.log / build_R6.log, SHA256SUMS.txt y BUILD-INFO.txt (commit, estrategia, timing)
#
# Uso (PowerShell, desde cualquier carpeta):
#   .\CORE\build_release.ps1 -Version v1.7 -Build M17001
#   .\CORE\build_release.ps1 -Version v1.7 -Build M17001 -Boards R6 -Strategy Performance_Explore
#
# Estrategia: por defecto la de siempre (directivas de M5003). Si una placa falla el timing,
# se repite SOLO la implementacion con Performance_Explore (CORE\impl_only.tcl), que es como
# salio el R6 de la 1.6. Con -NoRetry no se repite.
#
# Requisitos: Vivado 2022.2 (ruta en $env:CPC4MEGA65_VIVADO o la de por defecto) y bit2core.exe
# de mega65-tools (ruta en $env:CPC4MEGA65_BIT2CORE o E:\QL_MEGA65\Mega65Tools\bit2core.exe).
#
# OJO: comprobar la primera vez que -CoreName coincide con lo que se usaba en bit2core_r6.txt
# de BUILDS (el nombre sale en el menu de cores del MEGA65).

param(
   [Parameter(Mandatory = $true)] [string] $Version,
   [Parameter(Mandatory = $true)] [string] $Build,
   [string[]] $Boards = @('R6', 'R3'),
   [string] $Strategy = '',
   [switch] $NoRetry,
   [string] $CoreName = 'CPC4MEGA65',
   [string] $OutRoot = ''
)

$ErrorActionPreference = 'Stop'
$core = $PSScriptRoot
$repo = Split-Path $core -Parent
if ($OutRoot -eq '') { $OutRoot = Join-Path (Split-Path $repo -Parent) 'BUILDS' }
$out = Join-Path $OutRoot "$Version\release-$Version-$Build"
New-Item -ItemType Directory -Force -Path $out | Out-Null

$vivado = $env:CPC4MEGA65_VIVADO
if (-not $vivado) { $vivado = 'C:\Xilinx\Vivado\2022.2\bin\vivado.bat' }
$bit2core = $env:CPC4MEGA65_BIT2CORE
if (-not $bit2core) { $bit2core = 'E:\QL_MEGA65\Mega65Tools\bit2core.exe' }
if (-not (Test-Path $bit2core)) { throw "CPC4MEGA65: no encuentro bit2core.exe en $bit2core" }

$commit = (git -C $repo rev-parse --short HEAD).Trim()
$dirty = (git -C $repo status --porcelain --untracked-files=no)
$info = @("version=$Version", "build=$Build", "commit=$commit", "fecha=$(Get-Date -Format s)")
if ($dirty) { $info += 'AVISO: el arbol tenia cambios sin commit, el .cor no se puede regenerar desde el commit' }

foreach ($board in $Boards) {
   $script = if ($board -eq 'R3') { 'build_core_r3.tcl' } else { 'build_core.tcl' }
   $log = Join-Path $out "build_$board.log"
   $vargs = @('-mode', 'batch', '-nojournal', '-log', $log, '-source', (Join-Path $core $script))
   if ($Strategy -ne '') { $vargs += @('-tclargs', $Strategy) }
   Write-Host "CPC4MEGA65: build $board ($(if ($Strategy) { $Strategy } else { 'por defecto' }))"
   & $vivado @vargs | Out-Host
   $result = (Select-String -Path $log -Pattern '^RESULT=' | Select-Object -Last 1).Line
   $used = if ($Strategy) { $Strategy } else { 'por defecto (M5003)' }

   if ($result -eq 'RESULT=TIMING_FAILED' -and -not $NoRetry) {
      Write-Host "CPC4MEGA65: $board falla timing, repito la implementacion con Performance_Explore"
      $log2 = Join-Path $out "build_${board}_explore.log"
      & $vivado -mode batch -nojournal -log $log2 -source (Join-Path $core 'impl_only.tcl') -tclargs Performance_Explore $board | Out-Host
      $result = (Select-String -Path $log2 -Pattern '^RESULT=' | Select-Object -Last 1).Line
      $used = 'Performance_Explore (reintento)'
   }
   $info += "$board estrategia=$used $result"
   if ($result -ne 'RESULT=BUILD_OK') { throw "CPC4MEGA65: $board no ha salido bien ($result). Mira $log" }

   # Informes
   $rdst = Join-Path $out "reports\$board"
   New-Item -ItemType Directory -Force -Path $rdst | Out-Null
   Copy-Item (Join-Path $core "reports\$board\*") $rdst -Force
   $info += (Get-Content (Join-Path $rdst 'summary.txt') | ForEach-Object { "$board $_" })

   # bit2core.exe de mega65-tools (el de las releases 1.5/1.6). El de M2M/QNICE/tools/bit2core.c
   # es antiguo: no admite bitstreams de mas de 4 MB (los nuestros son ~5,2 MB) y no escribe ni
   # la placa ni el CRC32 en la cabecera. Version en la cabecera como en la 1.6: "v1.6 (M10004)".
   $top = if ($board -eq 'R3') { 'mega65_r3' } else { 'mega65_r6' }
   $target = if ($board -eq 'R3') { 'mega65r3' } else { 'mega65r6' }
   $bit = Join-Path $core "CORE-$board.runs\impl_1\$top.bit"
   $cor = Join-Path $out "CPC4MEGA65-CoreCPC-$Version-${Build}_$($board.ToLower()).cor"
   # bit2core escribe avisos por stderr: con 'Stop' Windows PowerShell los convertiria en error.
   $ErrorActionPreference = 'Continue'
   & $bit2core $target $bit $CoreName "$Version ($Build)" $cor 2>&1 | ForEach-Object { "$_" } |
      Tee-Object -FilePath (Join-Path $out "bit2core_$($board.ToLower()).txt") | Out-Host
   $ErrorActionPreference = 'Stop'
   if (-not (Test-Path $cor)) { throw "CPC4MEGA65: bit2core no ha generado $cor" }
}

# Hashes e informacion del build
Get-ChildItem $out -Filter *.cor | ForEach-Object {
   "$((Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower())  $($_.Name)"
} | Set-Content (Join-Path $out 'SHA256SUMS.txt') -Encoding ascii
$info | Set-Content (Join-Path $out 'BUILD-INFO.txt') -Encoding utf8
Write-Host "CPC4MEGA65: release en $out"
Get-Content (Join-Path $out 'BUILD-INFO.txt'), (Join-Path $out 'SHA256SUMS.txt')
