param([string]$DartSdk)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$installRoot = Join-Path $root 'tool\librespot-build'
$version = '0.8.0'
if (-not $DartSdk -and $env:FLUTTER_ROOT) {
  $DartSdk = Join-Path $env:FLUTTER_ROOT 'bin\dart.bat'
}
if (-not $DartSdk -or -not (Test-Path -LiteralPath $DartSdk -PathType Leaf)) {
  $DartSdk = (Get-Command dart -ErrorAction SilentlyContinue).Source
}
if (-not $DartSdk) { throw 'No encuentro Dart en el SDK de Flutter ni en el PATH.' }
$fuente = & $DartSdk (Join-Path $PSScriptRoot 'prepare_librespot.dart')
if ($LASTEXITCODE -ne 0 -or -not $fuente) { throw 'No se pudo preparar librespot.' }
$features = 'native-tls,rodio-backend'

function Limpiar-CacheCargo {
  $homes = @($env:CARGO_HOME, (Join-Path $env:USERPROFILE '.cargo'), 'C:\ci\cargo') |
    Where-Object { $_ -and (Test-Path $_) } |
    Select-Object -Unique
  foreach ($h in $homes) {
    foreach ($sub in @('registry\cache', 'registry\src')) {
      $dir = Join-Path $h $sub
      if (Test-Path $dir) {
        Write-Host "Limpiando caché de Cargo corrupta en $dir..."
        $apartado = "$dir.corrupt-$PID"
        cmd /c "move `"$dir`" `"$apartado`" 2>nul" | Out-Null
        $global:LASTEXITCODE = 0
        $borrar = if (Test-Path $apartado) { $apartado } else { $dir }
        Remove-Item -LiteralPath $borrar -Recurse -Force -ErrorAction SilentlyContinue
      }
    }
  }
  $target = $env:CARGO_TARGET_DIR
  if ($target -and (Test-Path $target)) {
    Write-Host "Limpiando CARGO_TARGET_DIR corrupto en $target..."
    $apartadoTarget = "$target.corrupt-$PID"
    cmd /c "move `"$target`" `"$apartadoTarget`" 2>nul" | Out-Null
    $global:LASTEXITCODE = 0
    if (Test-Path $apartadoTarget) {
      Remove-Item -LiteralPath $apartadoTarget -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $target) {
      Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $target) {
      $env:CARGO_TARGET_DIR = "$target-$PID"
      New-Item -ItemType Directory -Force -Path $env:CARGO_TARGET_DIR | Out-Null
      Write-Host "Aislando CARGO_TARGET_DIR en $($env:CARGO_TARGET_DIR)"
    }
  }
}

$argsCargo = @(
  'install', '--path', $fuente, '--force',
  '--locked',
  '--no-default-features',
  '--features', $features,
  '--root', $installRoot
)

$prevOptLevel = $env:CARGO_PROFILE_RELEASE_OPT_LEVEL
$prevLto = $env:CARGO_PROFILE_RELEASE_LTO
$prevStrip = $env:CARGO_PROFILE_RELEASE_STRIP
$env:CARGO_PROFILE_RELEASE_OPT_LEVEL = 'z'
$env:CARGO_PROFILE_RELEASE_LTO = 'thin'
$env:CARGO_PROFILE_RELEASE_STRIP = 'symbols'

try {
  $ErrorActionPreference = 'Continue'
  if ($env:CI -eq 'true') {
    & cargo test --locked --manifest-path (Join-Path $fuente 'Cargo.toml') -p librespot-playback --lib --no-default-features --features $features
    if ($LASTEXITCODE -ne 0) { throw 'Fallaron las pruebas del motor de audio.' }
  }
  & cargo @argsCargo
  $codigoCargo = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($codigoCargo -ne 0) {
    Limpiar-CacheCargo
    $ErrorActionPreference = 'Continue'
    & cargo @argsCargo
    $codigoCargo = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($codigoCargo -ne 0) { throw "Falló cargo install librespot (código $codigoCargo)" }
  }
} finally {
  $env:CARGO_PROFILE_RELEASE_OPT_LEVEL = $prevOptLevel
  $env:CARGO_PROFILE_RELEASE_LTO = $prevLto
  $env:CARGO_PROFILE_RELEASE_STRIP = $prevStrip
}

$exe = Join-Path $installRoot 'bin\librespot.exe'
if (-not (Test-Path $exe)) {
    throw "La compilacion termino pero no aparece $exe"
}

$size = [math]::Round((Get-Item $exe).Length / 1MB, 1)
Write-Output "librespot $version listo en $exe ($size MB)"

Write-Output ""
Write-Output "Compilando el sidecar de metadatos..."

$manifestSidecar = Join-Path $root 'tool\metadata-sidecar\Cargo.toml'
$ErrorActionPreference = 'Continue'
& cargo build --release --manifest-path $manifestSidecar
$codigoSidecar = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($codigoSidecar -ne 0) {
  Limpiar-CacheCargo
  $ErrorActionPreference = 'Continue'
  & cargo build --release --manifest-path $manifestSidecar
  $codigoSidecar = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($codigoSidecar -ne 0) { throw "Falló cargo build metadata-sidecar (código $codigoSidecar)" }
}

$sidecarBuild = if ($env:CARGO_TARGET_DIR) {
  Join-Path $env:CARGO_TARGET_DIR 'release\metadata-sidecar.exe'
} else {
  Join-Path $root 'tool\metadata-sidecar\target\release\metadata-sidecar.exe'
}
if (-not (Test-Path $sidecarBuild)) {
    throw "La compilacion termino pero no aparece $sidecarBuild"
}

$sidecar = Join-Path $root 'tool\metadata-sidecar\target\release\metadata-sidecar.exe'
if ($env:CARGO_TARGET_DIR) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $sidecar) | Out-Null
  Copy-Item $sidecarBuild $sidecar -Force
}

$sizeSidecar = [math]::Round((Get-Item $sidecar).Length / 1MB, 1)
Write-Output "metadata-sidecar listo en $sidecar ($sizeSidecar MB)"
Write-Output ""
Write-Output "Compilando audio-fallback-sidecar..."

$manifestFallback = Join-Path $root 'tool\audio-fallback-sidecar\Cargo.toml'
$ErrorActionPreference = 'Continue'
& cargo build --release --manifest-path $manifestFallback
$codigoFallback = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($codigoFallback -ne 0) {
  Limpiar-CacheCargo
  $ErrorActionPreference = 'Continue'
  & cargo build --release --manifest-path $manifestFallback
  $codigoFallback = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($codigoFallback -ne 0) { throw "Falló cargo build audio-fallback-sidecar (código $codigoFallback)" }
}

$fallbackBuild = if ($env:CARGO_TARGET_DIR) {
  Join-Path $env:CARGO_TARGET_DIR 'release\audio-fallback-sidecar.exe'
} else {
  Join-Path $root 'tool\audio-fallback-sidecar\target\release\audio-fallback-sidecar.exe'
}
if (-not (Test-Path $fallbackBuild)) {
  throw "La compilacion termino pero no aparece $fallbackBuild"
}

$fallback = Join-Path $root 'tool\audio-fallback-sidecar\target\release\audio-fallback-sidecar.exe'
if ($env:CARGO_TARGET_DIR) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $fallback) | Out-Null
  Copy-Item $fallbackBuild $fallback -Force
}

$sizeFallback = [math]::Round((Get-Item $fallback).Length / 1MB, 1)
Write-Output "audio-fallback-sidecar listo en $fallback ($sizeFallback MB)"
Write-Output ""
Write-Output "Listo. Ahora: flutter build windows --release"
