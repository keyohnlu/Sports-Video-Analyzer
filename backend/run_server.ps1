# Start Flask with a local venv so packages match the interpreter (avoids "No module named flask").
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$venvPython = Join-Path $PSScriptRoot ".venv\Scripts\python.exe"
$venvPip = Join-Path $PSScriptRoot ".venv\Scripts\pip.exe"

if (-not (Test-Path $venvPython)) {
    Write-Host "Creating virtual environment in .venv ..."
    python -m venv .venv
}

Write-Host "Installing dependencies..."
& $venvPip install -r requirements.txt

$ffmpegCheck = & $venvPython -c "from video_processor import resolve_ffmpeg_executable; print(resolve_ffmpeg_executable() or '')"
if ($ffmpegCheck) {
    Write-Host "FFmpeg found: $ffmpegCheck"
} else {
    Write-Host "WARNING: FFmpeg not found. Install with: winget install Gyan.FFmpeg"
    Write-Host "  Or run: .venv\Scripts\pip install imageio-ffmpeg  (bundled binary)"
}

Write-Host "Progress logs: backend\logs\analysis.log (and this console)"
Write-Host "Starting Flask on http://0.0.0.0:5000 ..."
& $venvPython app.py
