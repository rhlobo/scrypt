# shellcheck shell=bash
# shellcheck disable=SC2154,SC2016  # status/output/stderr come from bats' run; the single-quoted pipe snippets are run by bash -c
# Shared bats helpers. Every test calls setup_env (via setup()) and runs the
# scripts only through the wrappers below, which re-check the sandbox first.

bats_require_minimum_version 1.5.0

REPO="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
STUBS="${BATS_TEST_DIRNAME}/stubs/bin"
STUB_TOOLS=(cryptsetup mount umount mountpoint blkid chown runuser ssh-add
            sshcrypt logname getent sudo doas losetup secret-tool age age-keygen)

# Abort unless the sandbox is intact: not real root, stubs first in PATH,
# HOME/_HOME inside the per-test temp dir, every stubbed tool resolving to
# the stub, no agent socket.
guard(){
    local t p
    if [ "${EUID}" -eq 0 ]; then
        echo "GUARD: refusing to run as real root" >&2; return 1
    fi
    case "${PATH}" in
    "${STUBS}":*) ;;
    *) echo "GUARD: PATH does not start with ${STUBS}" >&2; return 1 ;;
    esac
    case "${HOME}" in
    "${BATS_TEST_TMPDIR}"/*) ;;
    *) echo "GUARD: HOME=${HOME} is outside the test temp dir" >&2; return 1 ;;
    esac
    if [ -n "${_HOME:-}" ]; then
        case "${_HOME}" in
        "${BATS_TEST_TMPDIR}"/*) ;;
        *) echo "GUARD: _HOME=${_HOME} is outside the test temp dir" >&2; return 1 ;;
        esac
    fi
    for t in "${STUB_TOOLS[@]}"; do
        [ -e "${STUBS}/${t}" ] || continue
        p=$(command -v "${t}")
        if [ "${p}" != "${STUBS}/${t}" ]; then
            echo "GUARD: ${t} resolves to ${p}, not the stub" >&2; return 1
        fi
    done
    # The untouched scripts resolve a home with `eval echo ~user`; never let a
    # real account name reach them.
    for p in "${SUDO_USER:-}" "${DOAS_USER:-}" "${FAKE_LOGNAME:-}" "${_USER:-}"; do
        if [ -n "${p}" ] && (command -p getent passwd "${p}" >/dev/null 2>&1); then
            echo "GUARD: '${p}' is a real account on this machine" >&2; return 1
        fi
    done
    case "${SSH_AUTH_SOCK:-}" in
    ""|"${BATS_TEST_TMPDIR}"/*) ;;
    *) echo "GUARD: SSH_AUTH_SOCK points outside the sandbox" >&2; return 1 ;;
    esac
}

setup_env(){
    T="${BATS_TEST_TMPDIR}"
    mkdir -p "${T}/home"
    export PATH="${STUBS}:${PATH}"
    export STUBLOG="${T}/stub.log"
    : > "${STUBLOG}"
    unset SSH_AUTH_SOCK SUDO_USER DOAS_USER _USER _HOME FAKE_LOGNAME FAKE_USERS
    export HOME="${T}/home"
    cd "${T}" || return 1
    guard
}

# Act as user "tuser" whose home is the sandbox home.
use_user(){
    export _USER="${1:-tuser}" _HOME="${T}/home"
}

# A fake agent socket path (never a real agent: nothing listens there).
fake_agent(){
    export SSH_AUTH_SOCK="${T}/agent.sock"
}

as_root(){
    unshare -Ur "$@"
}

# Run a repo script with stdin from /dev/null. Extra bats run flags may
# precede the script name, e.g. run_script --separate-stderr dmap list
run_script(){
    local flags=()
    while [[ "${1:-}" == -* ]]; do flags+=("$1"); shift; done
    local script="$1"; shift
    guard || return 1
    run "${flags[@]}" "${REPO}/${script}" "$@" </dev/null
}

# Pipe input into a repo script: run_pipe [run flags] [--] <input> <script> args...
# (-- ends the flags: use it when the input itself starts with a dash)
run_pipe(){
    local flags=()
    while [[ "${1:-}" == -* ]]; do
        if [[ "$1" == -- ]]; then shift; break; fi
        flags+=("$1"); shift
    done
    local input="$1"; shift
    local script="$1"; shift
    guard || return 1
    run "${flags[@]}" bash -c 'printf "%s" "$1" | "${@:2}"' _ "${input}" "${REPO}/${script}" "$@"
}

run_root(){
    local flags=()
    while [[ "${1:-}" == -* ]]; do flags+=("$1"); shift; done
    local script="$1"; shift
    guard || return 1
    run "${flags[@]}" unshare -Ur "${REPO}/${script}" "$@" </dev/null
}

# run_pipe inside unshare -Ur: run_root_pipe [run flags] <input> <script> args...
run_root_pipe(){
    local flags=()
    while [[ "${1:-}" == -* ]]; do
        if [[ "$1" == -- ]]; then shift; break; fi
        flags+=("$1"); shift
    done
    local input="$1"; shift
    local script="$1"; shift
    guard || return 1
    run "${flags[@]}" unshare -Ur bash -c 'printf "%s" "$1" | "${@:2}"' _ "${input}" "${REPO}/${script}" "$@"
}

assert_log_has(){
    if ! grep -Eq -- "$1" "${STUBLOG}"; then
        echo "expected stub log to match: $1" >&2
        echo "--- stub log:" >&2; cat "${STUBLOG}" >&2
        return 1
    fi
}

assert_log_not(){
    if grep -Eq -- "$1" "${STUBLOG}"; then
        echo "expected stub log NOT to match: $1" >&2
        echo "--- stub log:" >&2; cat "${STUBLOG}" >&2
        return 1
    fi
}

# assert_log_order 'regexA' 'regexB': first A line comes before first B line.
assert_log_order(){
    local a b
    a=$(grep -En -- "$1" "${STUBLOG}" | head -1 | cut -d: -f1)
    b=$(grep -En -- "$2" "${STUBLOG}" | head -1 | cut -d: -f1)
    if [ -z "${a}" ] || [ -z "${b}" ] || [ "${a}" -ge "${b}" ]; then
        echo "expected '$1' (line ${a:-none}) before '$2' (line ${b:-none})" >&2
        cat "${STUBLOG}" >&2
        return 1
    fi
}

assert_status(){
    if [ "${status}" -ne "$1" ]; then
        echo "expected status $1, got ${status}" >&2
        echo "--- output:" >&2; printf '%s\n' "${output}" >&2
        return 1
    fi
}

assert_output_has(){
    if ! grep -Fq -- "$1" <<< "${output}"; then
        echo "expected output to contain: $1" >&2
        echo "--- output:" >&2; printf '%s\n' "${output}" >&2
        return 1
    fi
}

assert_output_not(){
    if grep -Fq -- "$1" <<< "${output}"; then
        echo "expected output NOT to contain: $1" >&2
        echo "--- output:" >&2; printf '%s\n' "${output}" >&2
        return 1
    fi
}

# A PATH for one run that lacks TOOL: every stub except TOOL plus the base
# utilities the scripts and stubs use. No system directory is on it, so the
# real TOOL is unreachable; refuses to answer if TOOL still resolves.
path_without(){
    local tool="$1" d="${T}/path-without-${1}" t p
    mkdir -p "${d}"
    for t in "${STUBS}"/*; do
        [ "$(basename "${t}")" = "${tool}" ] || ln -sf "${t}" "${d}/"
    done
    for t in bash env readlink dirname basename cut id tr head grep awk sed \
             cat mktemp chmod mv rm od timeout mkdir touch base64 tail sha256sum; do
        [ "${t}" = "${tool}" ] && continue
        [ -e "${d}/${t}" ] && continue
        p=$(PATH="${PATH#"${STUBS}":}" command -v "${t}") || continue
        ln -sf "${p}" "${d}/${t}"
    done
    if PATH="${d}" command -v "${tool}" >/dev/null 2>&1; then
        echo "path_without: ${tool} is still reachable" >&2; return 1
    fi
    printf '%s\n' "${d}"
}

# run_without TOOL [run flags] script args...: run_script with TOOL missing.
run_without(){
    local tool="$1"; shift
    local flags=()
    while [[ "${1:-}" == -* ]]; do flags+=("$1"); shift; done
    local script="$1"; shift
    local d
    guard || return 1
    d=$(path_without "${tool}") || return 1
    run "${flags[@]}" env PATH="${d}" "${REPO}/${script}" "$@" </dev/null
}

# run_pipe_without TOOL [run flags] <input> script args...
run_pipe_without(){
    local tool="$1"; shift
    local flags=()
    while [[ "${1:-}" == -* ]]; do
        if [[ "$1" == -- ]]; then shift; break; fi
        flags+=("$1"); shift
    done
    local input="$1"; shift
    local script="$1"; shift
    local d
    guard || return 1
    d=$(path_without "${tool}") || return 1
    run "${flags[@]}" env PATH="${d}" bash -c 'printf "%s" "$1" | "${@:2}"' _ "${input}" "${REPO}/${script}" "$@"
}

# run_root_without TOOL [run flags] script args...: run_root with TOOL missing.
run_root_without(){
    local tool="$1"; shift
    local flags=()
    while [[ "${1:-}" == -* ]]; do flags+=("$1"); shift; done
    local script="$1"; shift
    local d
    guard || return 1
    d=$(path_without "${tool}") || return 1
    run "${flags[@]}" unshare -Ur env PATH="${d}" "${REPO}/${script}" "$@" </dev/null
}
