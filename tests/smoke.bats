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
