#!/usr/bin/env bats
load helpers

setup(){
    setup_env
    export SUDO_USER=alice FAKE_USERS="alice bob"
    K="${T}/home-alice/.scrypt"
    mkdir -p "${K}"
    printf 'masterblob' > "${K}/k.scryptkey"
}

@test "secretcrypt: save stores the encrypted value under the fixed attribute scheme" {
    run_pipe secret secretcrypt k save a
    assert_status 0
    assert_log_has '^\[secret-tool\] store --label=secretscrypt: a secretscrypt: a secretcrypt_value$'
    assert_log_has '^\[secret-tool-stdin\] secret$'
}

@test "secretcrypt: load decrypts the looked-up value" {
    run_script --separate-stderr secretcrypt k load a
    assert_status 0
    [ "${output}" = DECRYPTED ]
    assert_log_has '^\[secret-tool\] lookup secretscrypt: a secretcrypt_value$'
}

@test "secretcrypt: a failed lookup still prints a decrypt and exits 0 (BUG M2)" {
    export ST_RC=1
    run_script --separate-stderr secretcrypt k load a
    assert_status 0
    [ "${output}" = DECRYPTED ]
}

@test "secretcrypt: a failed decrypt is silent and exits 0 (BUG M2)" {
    export SC_DEC_RC=1
    run_script --separate-stderr secretcrypt k load a
    assert_status 0
    [ -z "${output}" ]
}

@test "secretcrypt: clear" {
    run_script secretcrypt k clear a
    assert_status 0
    assert_log_has '^\[secret-tool\] clear secretscrypt: a secretcrypt_value$'
}

@test "secretcrypt: commands are case-insensitive" {
    run_script --separate-stderr secretcrypt k LOAD a
    assert_status 0
    [ "${output}" = DECRYPTED ]
}

@test "secretcrypt: unknown command and missing key file exit 1" {
    run_script secretcrypt k frob a
    assert_status 1
    assert_output_has "ERROR: Command not recognized."
    run_script secretcrypt nokey load a
    assert_status 1
    assert_output_has "ERROR: Keyfile not found for 'nokey'."
}
