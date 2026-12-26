param([string]$DartSdk)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$installRoot = Join-Path $root 'tool\librespot-build'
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

# Compila un auxiliar como DLL (examples\<nombre>.rs) y la deja en
# tool\librespot-build\bin. No son .exe a propósito: los ejecuta neofy.exe para
# que el Administrador de tareas los agrupe con la app.
function Compilar-Auxiliar($carpeta, $nombre, $opciones) {
  Write-Host "Compilando $nombre..."
  $argsCargo = @('build', '--release', '--manifest-path', (Join-Path $carpeta 'Cargo.toml'),
    '--example', $nombre) + $opciones
  $previa = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    & cargo @argsCargo
    if ($LASTEXITCODE -ne 0) {
      Limpiar-CacheCargo
      & cargo @argsCargo
    }
    $codigo = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $previa
  }
  if ($codigo -ne 0) { throw "Falló la compilación de $nombre (código $codigo)" }

  $salida = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path $carpeta 'target' }
  $dll = Join-Path $salida "release\examples\$nombre.dll"
  if (-not (Test-Path $dll)) { throw "La compilacion termino pero no aparece $dll" }
  $bin = Join-Path $installRoot 'bin'
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  Copy-Item $dll $bin -Force
  $mb = [math]::Round((Get-Item $dll).Length / 1MB, 1)
  Write-Host "$nombre listo ($mb MB)"
}

Copy-Item (Join-Path $PSScriptRoot 'librespot\neofy_reproductor.rs') (Join-Path $fuente 'examples') -Force
$manifiesto = Join-Path $fuente 'Cargo.toml'
if (-not (Select-String -LiteralPath $manifiesto -SimpleMatch 'neofy_reproductor' -Quiet)) {
  [IO.File]::AppendAllText($manifiesto,
    "`n[[example]]`nname = `"neofy_reproductor`"`ncrate-type = [`"cdylib`"]`n")
}

if ($env:CI -eq 'true') {
  $ErrorActionPreference = 'Continue'
  & cargo test --locked --manifest-path (Join-Path $fuente 'Cargo.toml') -p librespot-playback --lib --no-default-features --features $features
  $codigoPruebas = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($codigoPruebas -ne 0) { throw 'Fallaron las pruebas del motor de audio.' }
}

$prevOptLevel = $env:CARGO_PROFILE_RELEASE_OPT_LEVEL
$prevLto = $env:CARGO_PROFILE_RELEASE_LTO
$prevStrip = $env:CARGO_PROFILE_RELEASE_STRIP
$env:CARGO_PROFILE_RELEASE_OPT_LEVEL = 'z'
$env:CARGO_PROFILE_RELEASE_LTO = 'thin'
$env:CARGO_PROFILE_RELEASE_STRIP = 'symbols'
try {
  Compilar-Auxiliar $fuente 'neofy_reproductor' @('--locked', '--no-default-features', '--features', $features)
} finally {
  $env:CARGO_PROFILE_RELEASE_OPT_LEVEL = $prevOptLevel
  $env:CARGO_PROFILE_RELEASE_LTO = $prevLto
  $env:CARGO_PROFILE_RELEASE_STRIP = $prevStrip
}

Compilar-Auxiliar (Join-Path $PSScriptRoot 'metadata-sidecar') 'neofy_metadatos' @()
Compilar-Auxiliar (Join-Path $PSScriptRoot 'audio-fallback-sidecar') 'neofy_respaldo' @()

Write-Output ""
Write-Output "Listo. Ahora: flutter build windows --release"
