#!/usr/bin/env bats
# Module contract (AGENTS.md § Module contract): runtimes/<name>/install.sh
# exposes install_<name>(), optionally update_<name>() and remove_<name>(),
# with dots in the directory name translated to underscores
# (llama.cpp -> install_llama_cpp).
#
# `awb runtime <cmd> <name>` derives the function name from the directory and
# nothing else, so a module that names its functions after the upstream project
# (whisper.cpp -> install_whisper_cpp, openvino -> install_openvino_runtime) is
# silently unreachable from the CLI: every call dies with
# "does not implement". These two tests pin the derived name for every runtime,
# so the mismatch fails in CI instead of at the prompt.

setup() {
    RUNTIMES="${BATS_TEST_DIRNAME}/../../runtimes"
}

@test "runtimes: every module exposes install_<name>() for its directory" {
    local dir name module
    for dir in "$RUNTIMES"/*/; do
        name="$(basename "$dir")"
        name="${name//./_}"
        module="${dir}install.sh"
        [ -f "$module" ] || { echo "missing ${module}"; return 1; }
        grep -qE "^install_${name}\(\)" "$module" \
            || { echo "${module}: expected install_${name}() (CLI derives it from the directory name)"; return 1; }
    done
}

@test "runtimes: update_/remove_ reuse the directory name when they exist" {
    local dir name module fn
    for dir in "$RUNTIMES"/*/; do
        name="$(basename "$dir")"
        name="${name//./_}"
        module="${dir}install.sh"
        for fn in update remove; do
            # Only modules that implement the verb are constrained; both are optional.
            grep -qE "^${fn}_[A-Za-z0-9_]+\(" "$module" || continue
            grep -qE "^${fn}_${name}\(\)" "$module" \
                || { echo "${module}: defines a ${fn}_ function but not ${fn}_${name}()"; return 1; }
        done
    done
}
