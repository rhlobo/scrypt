#!/usr/bin/env bats
load helpers

setup(){
    setup_env
    export SUDO_USER=alice FAKE_USERS="alice bob"
    K="${T}/home-alice/.scrypt"
    mkdir -p "${K}"
    printf 'masterblob' > "${K}/k.scryptkey"
}

@test "sscrypt: store passes argv through and stores the encrypted input" {
    run_pipe secret sscrypt k store --label=L attr val
    assert_status 0
    assert_log_has '^\[secret-tool\] store --label=L attr val$'
    assert_log_has '^\[secret-tool-stdin\] secret$'
}

@test "sscrypt: lookup decrypts the looked-up value" {
    run_script --separate-stderr sscrypt k lookup attr val
    assert_status 0
    [ "${output}" = DECRYPTED ]
    assert_log_has '^\[secret-tool\] lookup attr val$'
}

@test "sscrypt: a failed decrypt exits 0 (BUG M2)" {
    export SC_DEC_RC=1
    run_script --separate-stderr sscrypt k lookup attr val
    assert_status 0
    [ -z "${output}" ]
}

@test "sscrypt: clear and search pass through" {
    run_script sscrypt k clear attr val
    assert_status 0
    assert_log_has '^\[secret-tool\] clear attr val$'
    run_script sscrypt k search attr val
    assert_status 0
    assert_log_has '^\[secret-tool\] search attr val$'
}

@test "sscrypt: unknown command exits 1" {
    run_script sscrypt k frob
    assert_status 1
    assert_output_has "ERROR: Command not recognized."
}
