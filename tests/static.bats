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
