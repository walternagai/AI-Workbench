# awbw.ps1 - AI-Workbench CLI passthrough for Windows.
#
# Forwards commands to scripts/awb inside the WSL2 distro prepared by
# setup-awb.ps1. The `--cd` flag of wsl.exe accepts a ~ path and resolves it
# in the WSL home, and the arguments are kept as a plain argv array, so no
# shell quoting games are involved.
#
# One Windows-native branch: the Python benchmark layer
#   awbw benchmark embeddings --native [args]
#   awbw benchmark vision --native [args]
# runs the benchmark scripts with the Windows venv built by pyenv-awb.ps1,
# no WSL involved (and, with onnxruntime-directml, the iGPU may be used —
# see docs/windows.md). Everything else goes to WSL verbatim.

[CmdletBinding()]
param(
    # Position = 0 is load-bearing: without it PowerShell binds the first
    # positional argument to $Distro (next decl), so `awbw.ps1 doctor`
    # searched for a distro named "doctor" (WSL_E_DISTRO_NOT_FOUND).
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$PassArgs = @(),
    [string]$Distro = "Ubuntu-24.04",
    [string]$WslRepoDir = "~/work/AI-Workbench"
)

$ErrorActionPreference = "Stop"

function Die($m) { Write-Host "[FATAL] $m" -ForegroundColor Red; exit 1 }

$RepoWin = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path

if (-not $PassArgs -or $PassArgs.Count -eq 0) {
    # No arguments: forward to awb, whose no-argument behavior is to print
    # its usage header - one source of truth for the help text.
    & wsl.exe -d $Distro --cd $WslRepoDir -- ./scripts/awb
    exit $LASTEXITCODE
}

# --- Windows-native benchmark branch ---------------------------------------
if ($PassArgs[0] -eq "benchmark" -and $PassArgs.Count -ge 2) {
    $rest = $PassArgs[1..($PassArgs.Count - 1)]
    $native = $false
    $clean = @()
    foreach ($a in $rest) {
        if ($a -eq "--native") { $native = $true } else { $clean += $a }
    }
    if ($native) {
        if (-not $clean) {
            Die "usage: awbw benchmark <embeddings|vision> --native [args]"
        }
        $target = $clean[0]
        $benchArgs = @()
        if ($clean.Count -gt 1) { $benchArgs = $clean[1..($clean.Count - 1)] }
        switch -Exact ($target) {
            "embeddings" { $script = Join-Path $RepoWin "benchmarks\embeddings\bench_embeddings.py" }
            "vision"     { $script = Join-Path $RepoWin "benchmarks\vision\bench_onnx.py" }
            default {
                Die "no Windows-native benchmark for '$target' (native supports: embeddings, vision)"
            }
        }
        $py = Join-Path $env:LOCALAPPDATA "awb\venv\Scripts\python.exe"
        if (-not (Test-Path $py)) {
            Die "Windows venv missing: create it with scripts\windows\pyenv-awb.ps1 first."
        }
        & $py $script @benchArgs
        exit $LASTEXITCODE
    }
}

# --- Default: forward to the framework inside WSL ---------------------------
$null = & wsl.exe -d $Distro -u root -- true 2>&1
if ($LASTEXITCODE -ne 0) {
    Die "WSL distro '$Distro' is not ready. Run scripts\windows\setup-awb.ps1 first."
}

& wsl.exe -d $Distro --cd $WslRepoDir -- ./scripts/awb @PassArgs
exit $LASTEXITCODE
