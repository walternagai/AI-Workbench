# detect_wsl.bats - is_wsl() and the WSL-aware GPU detection branch.
#
# Hermetic: /proc/version is overridden through AWB_PROC_VERSION (the same
# trick AWB_OS_RELEASE uses in lib/validation.sh), nvidia-smi is stubbed in
# a throwaway PATH directory, and every test runs in its own subshell so
# the exported variables can't leak between tests.

AWB_REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
FAKE_BIN="${BATS_TEST_DIRNAME}/.fake-wsl-bin"

setup() {
    export PATH="${FAKE_BIN}:/usr/bin:/bin"
    export AWB_ROOT="${AWB_REPO}"
    mkdir -p "${FAKE_BIN}"
    source "${AWB_REPO}/lib/colors.sh"
    source "${AWB_REPO}/lib/logger.sh"
    source "${AWB_REPO}/detect.sh"
}

teardown() {
    rm -rf "${FAKE_BIN}"
}

@test "is_wsl: true with a WSL /proc/version stub" {
    export AWB_PROC_VERSION="${BATS_TEST_TMPDIR}/proc-version"
    printf 'Linux version 6.6.75.104-microsoft-standard-WSL2 (microsoft.com)\n' >"${AWB_PROC_VERSION}"
    run is_wsl
    [ "${status}" -eq 0 ]
}

@test "is_wsl: false with a bare-metal /proc/version stub" {
    export AWB_PROC_VERSION="${BATS_TEST_TMPDIR}/proc-version"
    printf 'Linux version 6.8.0-51-generic (buildd@lcy02-amd64-045)\n' >"${AWB_PROC_VERSION}"
    run is_wsl
    [ "${status}" -eq 1 ]
}

@test "is_wsl: false when the file does not exist" {
    export AWB_PROC_VERSION="${BATS_TEST_TMPDIR}/does-not-exist"
    run is_wsl
    [ "${status}" -eq 1 ]
}

@test "detect_gpu under WSL exports an NVIDIA GPU from the nvidia-smi stub" {
    export AWB_PROC_VERSION="${BATS_TEST_TMPDIR}/proc-version"
    printf 'Linux version 6.6.75.104-microsoft-standard-WSL2\n' >"${AWB_PROC_VERSION}"
    cat >"${FAKE_BIN}/nvidia-smi" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    *query-gpu=name*) echo "NVIDIA GeForce RTX 4060" ;;
    *) exit 0 ;;
esac
EOF
    chmod +x "${FAKE_BIN}/nvidia-smi"
    detect_gpu >/dev/null 2>&1
    [ "${GPU_VENDOR}" = "NVIDIA" ]
    [ "${HAS_NVIDIA_GPU}" = "true" ]
    [ "${GPU_MODEL}" = "NVIDIA GeForce RTX 4060" ]
}

@test "detect_gpu under WSL without nvidia-smi stays none and resolve_platform_target stays cpu" {
    export AWB_PROC_VERSION="${BATS_TEST_TMPDIR}/proc-version"
    printf 'Linux version 6.6.75.104-microsoft-standard-WSL2\n' >"${AWB_PROC_VERSION}"
    # The PATH in setup is throwaway-only, so this box has no nvidia-smi
    # and no lspci: both WSL paths must degrade gracefully.
    detect_gpu >/dev/null 2>&1
    [ "${GPU_VENDOR}" = "none" ]
    [ "${HAS_NVIDIA_GPU}" = "false" ]
    resolve_platform_target >/dev/null 2>&1
    [ "${PLATFORM_TARGET}" = "cpu" ]
}

@test "resolve_platform_target: CUDA without PCI enumeration routes to nvidia" {
    export GPU_VENDOR="none"
    export HAS_NVIDIA_GPU="false"
    export HAS_AMD_GPU="false"
    export HAS_CUDA="true"
    resolve_platform_target >/dev/null 2>&1
    [ "${PLATFORM_TARGET}" = "nvidia" ]
}

@test "detect_gpu with a bare-metal /proc/version stub runs the PCI branch (lspci missing -> limited)" {
    export AWB_PROC_VERSION="${BATS_TEST_TMPDIR}/proc-version"
    printf 'Linux version 6.8.0-51-generic\n' >"${AWB_PROC_VERSION}"
    detect_gpu >"${BATS_TEST_TMPDIR}/out.log" 2>&1
    [ "${GPU_VENDOR}" = "none" ]
    [ "${HAS_INTEL_ARC}" = "false" ]
    grep -q 'lspci not found' "${BATS_TEST_TMPDIR}/out.log"
}
