#!/usr/bin/env bats
load helpers

setup(){ setup_env; }

S=(scrypt secretcrypt sscrypt)

@test "static: every script uses the env-bash shebang" {
    for f in "${S[@]}"; do
        [ "$(head -1 "${REPO}/${f}")" = '#!/usr/bin/env bash' ]
    done
}

@test "static: no which, eval, _CURRDIR or commented-out _USER" {
    for f in "${S[@]}"; do
        run grep -nE '(^|[^[:alnum:]_-])which |\beval\b|_CURRDIR|^#_USER' "${REPO}/${f}"
        assert_status 1
    done
}

@test "static: secretcrypt has no dead SECRET_ATTRIBUTE check" {
    run grep -F "SECRET_ATTRIBUTE' parameter is missing" "${REPO}/secretcrypt"
    assert_status 1
}

# Leading comment block of a script (after the shebang).
header(){ sed -n '2,/^[^#]/p' "${REPO}/$1" | grep '^#'; }

# Normalise: drop comment marks, collapse whitespace, drop blank lines.
norm(){ sed -e 's/^#//' | tr -s ' \t' '  ' | sed -e 's/^ //' -e 's/ $//' | grep -v '^$'; }

@test "static: every script has Usage, Needs, Files and Root in its header" {
    for f in "${S[@]}"; do
        for k in Usage: Needs: Files: Root:; do
            header "${f}" | grep -q "^# *${k}" || { echo "${f}: missing ${k}" >&2; return 1; }
        done
    done
}

@test "static: the header Usage block is the --help output" {
    local f want got
    for f in "${S[@]}"; do
        want=$(header "${f}" | sed -n '/^# *Usage:/,/^# *Needs:/p' | sed '$d' | norm)
        run_script "${f}" --help
        got=$(printf '%s\n' "${output}" | sed "s#${REPO}/##g" | norm)
        if [ "${want}" != "${got}" ]; then
            diff <(echo "${want}") <(echo "${got}") >&2
            return 1
        fi
    done
}

@test "static: README covers install, tests and the security model" {
    for w in lib.sh bin/test.sh 'scrypt <name> migrate' 'file descriptor' secret-tool sshcrypt '~/.scrypt/<name>.agekey' '~/.scrypt/<name>.scryptkey' 'no sudo' NOPASSWD; do
        grep -Fq -- "${w}" "${REPO}/README.md" || { echo "README lacks ${w}" >&2; return 1; }
    done
}

@test "static: CHANGELOG lists every BEHAVIOUR CHANGE commit" {
    git -C "${REPO}" rev-parse --git-dir >/dev/null 2>&1 || skip "not a git checkout"
    local s
    while IFS= read -r s; do
        grep -Fq -- "${s}" "${REPO}/CHANGELOG.md" || { echo "CHANGELOG lacks: ${s}" >&2; return 1; }
    done < <(git -C "${REPO}" log --format=%s | grep 'BEHAVIOUR CHANGE')
}
