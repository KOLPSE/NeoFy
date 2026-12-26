# Descarga yt-dlp, QuickJS-NG y el solucionador de retos para el instalador.
$ErrorActionPreference = 'Stop'

$raiz = Split-Path -Parent $PSScriptRoot
$destino = Join-Path $raiz 'tool\ytdlp-build\bin'
New-Item -ItemType Directory -Force -Path $destino | Out-Null

function Bajar([string]$nombre, [string]$url) {
  $ruta = Join-Path $destino $nombre
  Write-Host "Descargando $url ..."
  & curl.exe --fail --silent --show-error --location --retry 3 --connect-timeout 20 --max-time 300 --output $ruta $url
  if ($LASTEXITCODE -ne 0 -or -not (Test-Path $ruta)) { throw "Falló la descarga de $nombre" }
  return $ruta
}

$ytdlp = 'https://github.com/yt-dlp/yt-dlp/releases/latest/download'
$sumas = Bajar 'SHA2-256SUMS' "$ytdlp/SHA2-256SUMS"
$exe = Bajar 'yt-dlp.exe' "$ytdlp/yt-dlp.exe"
$linea = Get-Content $sumas | Where-Object { $_ -match '^([0-9a-f]{64})\s+yt-dlp\.exe$' } | Select-Object -First 1
if (-not $linea -or (Get-FileHash -Algorithm SHA256 -LiteralPath $exe).Hash -ne $linea.Substring(0, 64)) {
  throw 'La suma de yt-dlp.exe no coincide con la publicada.'
}
Remove-Item -LiteralPath $sumas -Force

Bajar 'qjs.exe' 'https://github.com/quickjs-ng/quickjs/releases/latest/download/qjs-windows-x86_64.exe' | Out-Null
foreach ($js in 'yt.solver.lib.min.js', 'yt.solver.core.min.js') {
  Bajar $js "https://github.com/yt-dlp/ejs/releases/latest/download/$js" | Out-Null
}
