#!/usr/bin/env bash
# test.sh — the only entry point for checks: bash -n, shellcheck, bats.
# Runs the bats suite against PATH-stubbed tools in a temporary HOME; never
# touches a real disk, key, agent or keyring. Refuses to run as root.
set -u -o pipefail

cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." || exit 1

if [[ ${EUID} -eq 0 ]]; then
    echo "test.sh: refusing to run as root" >&2
    exit 1
fi

files=(scrypt secretcrypt sscrypt)
[[ -f lib.sh ]] && files+=(lib.sh)
rc=0

echo "== bash -n"
for f in "${files[@]}"; do
    bash -n "${f}" || rc=1
done

echo "== shellcheck"
if ! shellcheck -s bash "${files[@]}" tests/helpers.bash tests/stubs/stub; then
    echo "shellcheck: FAILED"
    rc=1
fi

echo "== bats"
bats tests/ </dev/null || rc=1

if [[ ${rc} -eq 0 ]]; then
    echo "== ALL GREEN"
else
    echo "== FAILED"
fi
exit "${rc}"
