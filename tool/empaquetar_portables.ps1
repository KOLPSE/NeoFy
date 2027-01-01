# Saca el contenido de instaladores ya publicados y lo deja en un .zip por
# version. NeoFy los usa para abrir una version antigua sin instalarla.
#
# Solo para vm-windows: el instalador cierra cualquier NeoFy abierto y se apunta
# en el registro. Al terminar se desinstala todo.
#
#   .\empaquetar_portables.ps1 -Versiones 0.1.0,1.0.0 -Salida C:\ci\portables
param(
  [Parameter(Mandatory)][string[]]$Versiones,
  [string]$Salida = 'C:\ci\portables',
  [string]$Origen = 'http://192.168.1.20:8080/api/v4/projects/10/packages/generic',
  [int]$Espera = 90
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$clave = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{8C3A1F52-7D64-4E9B-9A21-NEOFY0000001}_is1'
if ($Versiones.Count -eq 1) { $Versiones = $Versiones[0] -split ',' }
if (Test-Path -LiteralPath $clave) { throw 'NeoFy ya esta instalado en este equipo.' }
New-Item -ItemType Directory -Force $Salida | Out-Null

foreach ($v in $Versiones) {
  $nombre = "NeoFy-$v-windows-x64"
  $zip = Join-Path $Salida "$nombre.zip"
  if (Test-Path -LiteralPath $zip) { Write-Output "$v ya estaba"; continue }
  $trabajo = Join-Path $Salida "tmp-$v"
  $app = Join-Path $trabajo 'app'
  New-Item -ItemType Directory -Force $trabajo | Out-Null
  $exe = Join-Path $trabajo "$nombre.exe"
  $paquete = if ($v -match '^\d+\.\d+\.\d+\.\d{3}$') { 'neofy-preview' } else { 'neofy' }
  Invoke-WebRequest -UseBasicParsing "$Origen/$paquete/$v/$nombre.exe" -OutFile $exe

  $p = Start-Process $exe -PassThru -ArgumentList @(
    '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', '/TASKS=""', "/DIR=`"$app`"")
  if (-not $p.WaitForExit($Espera * 1000)) { $p.Kill(); throw "$v no termina de instalarse" }
  # Algunos abren NeoFy al acabar.
  Get-Process neofy, librespot, metadata-sidecar, audio-fallback-sidecar -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -like "$trabajo*" } | Stop-Process -Force
  Start-Sleep -Milliseconds 400
  if (-not (Test-Path (Join-Path $app 'neofy.exe'))) { throw "$v no ha dejado neofy.exe (codigo $($p.ExitCode))" }

  & "$env:SystemRoot\System32\tar.exe" -a -c -f "$zip.part.zip" --exclude 'unins*' -C $app .
  if ($LASTEXITCODE -ne 0) { throw "$v no se ha podido comprimir" }
  Move-Item "$zip.part.zip" $zip

  $d = Start-Process (Join-Path $app 'unins000.exe') -PassThru -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART'
  [void]$d.WaitForExit(30000)
  for ($i = 0; $i -lt 40 -and (Test-Path -LiteralPath $clave); $i++) { Start-Sleep -Milliseconds 250 }
  Remove-Item -Recurse -Force $trabajo -ErrorAction SilentlyContinue
  Write-Output ("{0} {1:N1} MB" -f $v, ((Get-Item $zip).Length / 1MB))
}
