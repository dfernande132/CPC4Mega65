# CPC4MEGA65 M5100: bancos de pruebas con xsim (Vivado), para los que llevan SystemVerilog
# (el u765 real). GHDL no lee Verilog; xsim mezcla los dos lenguajes.
#   uso: powershell -File CORE\sim\run_xsim.ps1 [-Tb tb_u765_phys | tb_fdc_u765]   (Vivado 2022.2 en $bin)
# NO lanzarlo con una build de Vivado en marcha (una sola instancia a la vez).
param([string]$Tb = 'tb_u765_phys')
$ErrorActionPreference = 'Stop'
$core = Split-Path -Parent $PSScriptRoot
$bin  = 'C:\Xilinx\Vivado\2022.2\bin'
$work = Join-Path (Split-Path -Parent $core) ".research\xsim_$Tb"
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null
Push-Location $work
try {
   switch ($Tb) {
      'tb_u765_phys' {
         $sv  = @("$core\Amstrad_MiSTer\rtl\u765\u765.sv", "$core\sim\tb_u765_phys.sv")
         $vhd = @()
      }
      'tb_fdc_u765' {
         $sv  = @("$core\Amstrad_MiSTer\rtl\u765\u765.sv", "$core\sim\tb_fdc_u765.sv")
         $vhd = @("$core\vhdl\floppy_phys.vhd", "$core\vhdl\fdd_mfm_rx.vhd", "$core\vhdl\fdd_mfm_tx.vhd",
                  "$core\vhdl\fdc_phys.vhd", "$core\vhdl\fdd_util.vhd", "$core\vhdl\cpc_fdd.vhd",
                  "$core\sim\drive_model.vhd", "$core\sim\drive_model_w.vhd")
      }
   }
   & "$bin\xvlog.bat" -sv @sv 2>&1 | Out-File -Encoding ascii xvlog.txt
   if ($LASTEXITCODE -ne 0) { Get-Content xvlog.txt | Select-String 'ERROR|WARNING'; 'RESULT=SIM_FAILED'; exit 1 }
   if ($vhd.Count) {
      & "$bin\xvhdl.bat" --2008 @vhd 2>&1 | Out-File -Encoding ascii xvhdl.txt
      if ($LASTEXITCODE -ne 0) { Get-Content xvhdl.txt | Select-String 'ERROR'; 'RESULT=SIM_FAILED'; exit 1 }
   }
   & "$bin\xelab.bat" -debug off -timescale 1ns/1ps $Tb -s snap 2>&1 | Out-File -Encoding ascii xelab.txt
   if ($LASTEXITCODE -ne 0) { Get-Content xelab.txt | Select-String 'ERROR'; 'RESULT=SIM_FAILED'; exit 1 }
   & "$bin\xsim.bat" snap -R 2>&1 | Out-File -Encoding ascii xsim.txt
   $out = Get-Content xsim.txt | Where-Object { $_ -match '^(ok |FAIL|PASS|FAILED|Note:|Error:|Failure:)' -or $_ -match '\b(ok |FAIL|PASS)\b' }
   $out
   if ((Get-Content xsim.txt) -match '^PASS' -or (Get-Content xsim.txt) -match 'PASS$') { 'RESULT=SIM_OK' } else { 'RESULT=SIM_FAILED' }
} finally { Pop-Location }
