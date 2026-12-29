# pyenv-awb.ps1 - Windows-native Python environment for AI-Workbench.
#
# The Python layer of the project (benchmarks/ and tests/) is platform
# independent and proven to run on Windows (pytest, coverage gate >= 80).
# This script builds the dedicated venv at %LOCALAPPDATA%\awb\venv from
# requirements-test.txt, so it coexists with the WSL environments instead
# of competing with them.
#
# Usage:
#   .\scripts\windows\pyenv-awb.ps1              # standard (CPU onnx)
#   .\scripts\windows\pyenv-awb.ps1 -DirectML    # swap to onnxruntime-directml
#
# The -DirectML switch replaces the plain onnxruntime wheel with
# onnxruntime-directml, which talks to the Intel Arc iGPU (and other
# DX12 adapters) from Windows. bench_onnx.py picks it up automatically
# through ort.get_available_providers() - no code change needed.

[CmdletBinding()]
param(
    [string]$VenvDir = (Join-Path $env:LOCALAPPDATA "awb\venv"),
    [switch]$DirectML
)

$ErrorActionPreference = "Stop"

function Ok($m)  { Write-Host "[OK]   $m" -ForegroundColor Green }
function Info($m){ Write-Host "[INFO] $m" }
function Die($m) { Write-Host "[FATAL] $m" -ForegroundColor Red; exit 1 }

$RepoWin = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    Die "python not found on PATH. Install Python (3.10+) for Windows first."
}
$null = & python -c "import sys; assert sys.version_info >= (3, 10)"
if ($LASTEXITCODE -ne 0) {
    Die "Python 3.10+ required; found something else."
}

if (-not (Test-Path (Join-Path $VenvDir "Scripts\python.exe"))) {
    Info "Creating venv at $VenvDir ..."
    & python -m venv $VenvDir
    if ($LASTEXITCODE -ne 0) { Die "python -m venv failed (exit $LASTEXITCODE)." }
} else {
    Ok "Existing venv found at $VenvDir (install is idempotent)."
}

$venvPy = Join-Path $VenvDir "Scripts\python.exe"
Info "Installing/refreshing requirements-test.txt ..."
& $venvPy -m pip install --upgrade pip --quiet
if ($LASTEXITCODE -ne 0) { Die "pip upgrade failed." }
& $venvPy -m pip install -r (Join-Path $RepoWin "requirements-test.txt")
if ($LASTEXITCODE -ne 0) { Die "pip install failed (exit $LASTEXITCODE)." }

if ($DirectML) {
    Info "Replacing onnxruntime with onnxruntime-directml (Intel Arc via DirectML)..."
    & $venvPy -m pip uninstall -y onnxruntime | Out-Null
    & $venvPy -m pip install onnxruntime-directml
    if ($LASTEXITCODE -ne 0) { Die "onnxruntime-directml install failed (exit $LASTEXITCODE)." }
}

Ok "Python venv ready: $VenvDir"
Write-Host "  Run a benchmark natively:"
Write-Host "    scripts\windows\awbw.ps1 benchmark embeddings --native"
Write-Host "    scripts\windows\awbw.ps1 benchmark vision --native model.onnx"
if ($DirectML) {
    Write-Host "  With onnxruntime-directml installed, the vision benchmark"
    Write-Host "  uses the iGPU (DirectML provider) on Windows."
}
