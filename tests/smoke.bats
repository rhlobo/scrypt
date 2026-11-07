#!/usr/bin/env bats
load helpers

setup(){ setup_env; }

@test "harness: stubs log their argv" {
    run sshcrypt agent-decrypt </dev/null
    assert_status 0
    assert_log_has '^\[sshcrypt\] agent-decrypt$'
}

@test "harness: secret-tool is the stub and logs stored input" {
    run bash -c 'printf secret | secret-tool store --label=x a b'
    assert_status 0
    assert_log_has '^\[secret-tool-stdin\] secret$'
}

@test "harness: as_root runs as uid 0 in a user namespace" {
    run as_root id -u
    [ "${output}" = 0 ]
}

@test "harness: guard rejects a real account name" {
    export SUDO_USER="$(id -un)"
    run guard
    assert_status 1
}

@test "harness: guard rejects an outside _HOME" {
    export _HOME=/root
    run guard
    assert_status 1
}

@test "harness: the age stub armors, un-armors and logs the identity it was given" {
    printf 'AGE-SECRET-KEY-1STUBIDENTITY\n' > "${T}/id"
    run bash -c 'printf "pt\n\n" | age -a -r age1stubrecipient | age -d -i "$1"; printf x' _ "${T}/id"
    assert_status 0
    [ "${output}" = "$(printf 'pt\n\nx')" ]
    assert_log_has '^\[age\] -a -r age1stubrecipient$'
    assert_log_has '^\[age-identity\] AGE-SECRET-KEY-1STUBIDENTITY$'
    run bash -c 'printf "not armored" | age -d -i "$1"' _ "${T}/id"
    assert_status 1
    run age-keygen -y </dev/null
    [ "${output}" = age1stubrecipient ]
}
