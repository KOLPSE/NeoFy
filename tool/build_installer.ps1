
param([switch]$NoCerrarProcesos)
$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
Set-Location $raiz

function Paso($texto) { Write-Host "`n=== $texto ===" -ForegroundColor Cyan }

$auxiliares = @('neofy_reproductor', 'neofy_metadatos', 'neofy_respaldo') |
  ForEach-Object { "tool\librespot-build\bin\$_.dll" }

$flutter = (Get-Command flutter -ErrorAction SilentlyContinue).Source
if (-not $flutter -and $env:FLUTTER_ROOT) {
  $candidato = Join-Path $env:FLUTTER_ROOT 'bin\flutter.bat'
  if (Test-Path $candidato) { $flutter = $candidato }
}
if (-not $flutter) {
  foreach ($c in @('C:\src\flutter\bin\flutter.bat',
                   'C:\flutter\bin\flutter.bat',
                   "$env:LOCALAPPDATA\flutter\bin\flutter.bat")) {
    if (Test-Path $c) { $flutter = $c; break }
  }
}
if (-not $flutter) {
  throw 'No encuentro Flutter. Añádelo al PATH o define FLUTTER_ROOT con la ' +
        'carpeta donde lo tengas (la que contiene bin\flutter.bat).'
}
Paso "Compilando los sidecars"
$dartSdk = Join-Path (Split-Path -Parent $flutter) 'dart.bat'
& powershell -ExecutionPolicy Bypass -File tool\build_librespot.ps1 -DartSdk $dartSdk
if ($LASTEXITCODE -ne 0) { throw "Falló la compilación de los sidecars" }
foreach ($f in $auxiliares) {
  if (-not (Test-Path $f)) { throw "No se encuentra $f" }
}

Paso "Preparando el audio de YouTube"
& powershell -NoProfile -ExecutionPolicy Bypass -File tool\fetch_ytdlp.ps1
if ($LASTEXITCODE -ne 0) { throw 'Falló fetch_ytdlp.ps1' }
$prevPref = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'Falló flutter pub get' }
# Si YouTube no responde, la app lo analiza por su cuenta la primera vez.
& $dartSdk run tool/preparar_reto.dart
if ($LASTEXITCODE -ne 0) { Write-Host 'AVISO: el instalador no incluye el reproductor analizado' -ForegroundColor Yellow }
$ErrorActionPreference = $prevPref

Paso "Compilando NeoFy"
if (-not $NoCerrarProcesos) {
  foreach ($n in @('neofy', 'librespot', 'metadata-sidecar', 'audio-fallback-sidecar')) {
    Get-Process $n -ErrorAction SilentlyContinue | Stop-Process -Force
  }
}

$prevPref = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
  & $flutter build windows --release
  $codigoFlutter = $LASTEXITCODE
  if ($codigoFlutter -ne 0) {
    Write-Host "`n=== Reintentando tras limpiar ephemeral y forzar precache de Windows ===" -ForegroundColor Yellow
    foreach ($d in @('windows\flutter\ephemeral', 'build\windows')) {
      if (Test-Path -LiteralPath $d) {
        cmd /c "rmdir /s /q `"$d`" 2>nul"
        $global:LASTEXITCODE = 0
      }
    }
    & $flutter precache --windows --force
    & $flutter build windows --release --verbose 2>&1 | ForEach-Object { Write-Host $_ }
    $codigoFlutter = $LASTEXITCODE
    if ($codigoFlutter -ne 0) {
      throw "Falló la compilación de Flutter (código $codigoFlutter)"
    }
  }
} finally {
  $ErrorActionPreference = $prevPref
}

$release = "build\windows\x64\runner\Release"

Paso "Copiando los sidecars junto al ejecutable"
Copy-Item $auxiliares $release -Force
foreach ($f in $auxiliares) {
  $n = Split-Path -Leaf $f
  if (-not (Test-Path (Join-Path $release $n))) { throw "No llegó $n al Release" }
}
foreach ($n in @('yt-dlp.exe', 'qjs.exe', 'yt.solver.lib.min.js', 'yt.solver.core.min.js')) {
  if (-not (Test-Path (Join-Path $release $n))) { throw "No llegó $n al Release" }
}
# Un .exe suelto volvería a salir aparte en el Administrador de tareas. yt-dlp y
# qjs son de terceros y solo se ejecutan unos segundos.
$sueltos = Get-ChildItem $release -Filter *.exe | Where-Object Name -notin 'neofy.exe', 'yt-dlp.exe', 'qjs.exe'
if ($sueltos) { throw "Sobran ejecutables en el Release: $($sueltos.Name -join ', ')" }
Get-ChildItem $release -File | Where-Object { $_.Extension -in '.exe', '.dll' } | ForEach-Object {
  "  {0,-24} {1,7:N1} MB" -f $_.Name, ($_.Length / 1MB)
}

Paso "Generando el instalador"
$iscc = @(
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $iscc) {
  throw "Falta Inno Setup 6. Instálalo con: winget install JRSoftware.InnoSetup"
}

$fuente = Get-Content "lib\core\app_config.dart" -Raw
if ($fuente -notmatch "kVersion\s*=\s*'([^']+)'") {
  throw "No encuentro kVersion en lib\core\app_config.dart"
}
$version = $Matches[1]
Write-Host "  version: $version (leída de app_config.dart)"

New-Item -ItemType Directory -Force -Path dist | Out-Null
& $iscc /Q "/DVersion=$version" "installer\neofy.iss"
if ($LASTEXITCODE -ne 0) { throw "ISCC falló" }

Paso "Listo"
Get-ChildItem dist -Filter *.exe | ForEach-Object {
  "  {0}  ({1:N1} MB)" -f $_.Name, ($_.Length / 1MB)
}
