# setup-awb.ps1 - Windows bootstrap for AI-Workbench (WSL2 path).
#
# The AI-Workbench framework is a bash product for Linux (see
# docs/windows.md): on a Windows machine, the supported shape is WSL2 + an
# Ubuntu distro, which gives the framework a real Linux userland (apt, sudo,
# systemd, /proc). This script prepares exactly that base, is safe to re-run
# at any point, and by default stops short of running the installer itself.
#
# Usage (PowerShell, from a checkout of this repository):
#   .\scripts\windows\setup-awb.ps1                 # prepare WSL2 + clone
#   .\scripts\windows\setup-awb.ps1 -Install        # also runs ./install.sh
#   .\scripts\windows\setup-awb.ps1 -Distro Ubuntu-22.04
#
# Idempotency contract:
#   - already-installed steps are detected and skipped, never re-applied;
#   - an existing WSL clone is left untouched (a re-clone would destroy
#     uncommitted work inside it) - remove $WslRepoDir manually to reset;
#   - after a reboot, running this script again resumes where it stopped.

[CmdletBinding()]
param(
    # Ubuntu distro to install/use. The framework targets Ubuntu
    # (validation.sh only admits ubuntu|pop|linuxmint), so Pop!_OS works too
    # when installed manually; 22.04+ images are supported.
    [string]$Distro = "Ubuntu-24.04",
    # Where the repository lives INSIDE WSL. Deliberately never /mnt/c:
    # drvfs is an order of magnitude slower and does not enforce the
    # chmod 600 that config.local.env requires (lib/utils.sh load_local_env).
    [string]$WslRepoDir = "~/work/AI-Workbench",
    # After the environment is ready, also run ./install.sh inside WSL.
    # Omitted by default: the full install is long, interactive (sudo) and
    # machine-scoped; make it opt-in.
    [switch]$Install
)

$ErrorActionPreference = "Stop"

function Info($m) { Write-Host "[INFO] $m" }
function Ok($m)   { Write-Host "[OK]   $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[WARN] $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[FATAL] $m" -ForegroundColor Red; exit 1 }

# Repo root on the Windows side (this script lives in scripts/windows/).
$RepoWin = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path

# --- 1. Windows build gate -------------------------------------------------
# WSL2 ship in Windows 10 2004 (build 19041) onward; modern Store-based WSL
# is what `wsl --install` targets.
$build = [System.Environment]::OSVersion.Version.Build
if ($build -lt 19041) {
    Die "Windows build $build is too old for WSL2 (need 10.0 build 19041+). Update Windows first."
}
Ok "Windows build $build"

# --- 2. wsl.exe present at all? --------------------------------------------
if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    Die "wsl.exe not found. Install WSL from an admin shell (wsl --install) and reboot."
}

# --- 3. Is the target distro runnable? --------------------------------------
# Probing `wsl -d <distro> -- true` is more reliable than parsing the
# UTF-16-padded output of `wsl -l -v`: it fails exactly when the distro is
# missing or not yet usable.
function Test-Distro([string]$d) {
    $null = & wsl.exe -d $d -u root -- true 2>&1
    return ($LASTEXITCODE -eq 0)
}

if (Test-Distro $Distro) {
    Ok "WSL distro '$Distro' is installed and runnable."
} else {
    # wsl --install needs elevation; tell the user before it fails with a
    # cryptic access error.
    $isAdmin = ([Security.Principal.WindowsPrincipal] `
        [Security.Principal.WindowsIdentity]::GetCurrent()
        ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Die "Distro '$Distro' is missing and installing it needs elevation. Re-run this script from an elevated PowerShell, or run 'wsl --install -d $Distro' yourself, reboot, and run this script again."
    }
    Info "Installing WSL distro '$Distro' (one time)..."
    & wsl.exe --install -d $Distro --no-launch 2>&1 | ForEach-Object { $_.ToString() }
    if ($LASTEXITCODE -ne 0) {
        Die "wsl --install failed (exit $LASTEXITCODE). Run 'wsl --install -d $Distro' manually, reboot if Windows asks, then run this script again."
    }
    Warn "WSL/distro install was requested. If Windows asks for a REBOOT, restart and run this script again."
    if (-not (Test-Distro $Distro)) {
        Info "Distro not ready yet: run 'wsl -d $Distro' once to complete its first-time setup (it may ask for a username/password), then run this script again."
        exit 0
    }
    Ok "WSL distro '$Distro' is now runnable."
}

# --- 4. Clone the repository INSIDE the WSL home ----------------------------
# Clone as the distro's DEFAULT user: `~` must resolve to their home, never
# to root's (a -u root clone would put the repo under /root/work while
# awbw.ps1 runs without -u and would look at the wrong tree). The default
# user only exists after OOBE; if it doesn't, guide the user and stop -
# resuming later is the idempotent path.
$defaultUser = (& wsl.exe -d $Distro -- id -un 2>$null)
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace("$defaultUser") -or "$defaultUser" -eq "root") {
    Info "First-time setup of '$Distro' is not completed yet (no default user)."
    Info "Run 'wsl -d $Distro' once to finish it (asks for a username/password), then run this script again."
    exit 0
}
Ok "Default WSL user: $defaultUser"

# git is not guaranteed in a fresh distro; ensure it before cloning.
Info "Ensuring git inside the distro (idempotent)..."
& wsl.exe -d $Distro -u root -- bash -c "command -v git >/dev/null 2>&1 || { apt-get update -qq && apt-get install -y -qq git; }"
if ($LASTEXITCODE -ne 0) {
    Die "Could not ensure git inside WSL (exit $LASTEXITCODE)."
}

$target = "$WslRepoDir"
$exists = & wsl.exe -d $Distro -- test -d "$target/.git"
if ($LASTEXITCODE -eq 0) {
    Ok "Existing clone found at $WslRepoDir (left untouched; remove it manually to force a fresh clone)."
} else {
    $origin = git -C $RepoWin remote get-url origin 2>$null
    if ([string]::IsNullOrWhiteSpace($origin)) {
        Die "No 'origin' remote on this checkout and the WSL copy does not exist yet. Add an origin, or clone manually inside WSL: wsl -d $Distro -- git clone <url> $WslRepoDir"
    }
    Info "Cloning ($origin) into WSL:$WslRepoDir (user: $defaultUser) ..."
    & wsl.exe -d $Distro -- bash -c "rm -rf ${target}.tmp && git clone --depth 1 -- '$origin' ${target}.tmp && mv ${target}.tmp $target"
    if ($LASTEXITCODE -ne 0) {
        Die "git clone inside WSL failed (exit $LASTEXITCODE). Check that the distro has git (wsl -d $Distro -u root -- apt-get install -y git)."
    }
    Ok "Cloned into WSL:$WslRepoDir"
}

# --- 5. Optional: run the installer ----------------------------------------
if ($Install) {
    Info "Running ./install.sh inside WSL (long, interactive - sudo prompts expected)..."
    & wsl.exe -d $Distro --cd $WslRepoDir -- bash -lc "./install.sh"
    if ($LASTEXITCODE -ne 0) { Die "install.sh exited with $LASTEXITCODE - check WSL logs/ dir." }
    Ok "AI-Workbench installed inside WSL."
} else {
    Info "Skipping ./install.sh (pass -Install to run it after the environment is ready)."
}

# --- 6. Next steps ---------------------------------------------------------
Write-Host ""
Ok "Environment ready."
Write-Host "  PowerShell CLI:      scripts\windows\awbw.ps1 doctor"
Write-Host "                       scripts\windows\awbw.ps1 info"
Write-Host "  Run the installer:   .\scripts\windows\setup-awb.ps1 -Install"
Write-Host "  Native Python layer: .\scripts\windows\pyenv-awb.ps1   (benchmarks/tests)"
Write-Host ""
Write-Host "  Acceleration note: inside WSL2 the iGPU/NPU are NOT visible"
Write-Host "  (CPU-only). For iGPU/NPU acceleration, run the framework on"
Write-Host "  the native Linux boot - see docs/windows.md."
