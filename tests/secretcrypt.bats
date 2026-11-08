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

@test "secretcrypt: a failed lookup fails loudly and decrypts nothing (fixed M2)" {
    export ST_RC=1
    run_script --separate-stderr secretcrypt k load a
    assert_status 1
    [ -z "${output}" ]
    [ "${stderr}" = "ERROR: Lookup FAILED... bad lookup params?" ]
    assert_log_not '^\[sshcrypt\] decrypt'
}

@test "secretcrypt: a failed decrypt fails loudly, with scrypt's own reason first (fixed M2, F11)" {
    export SC_DEC_RC=1
    run_script --separate-stderr secretcrypt k load a
    assert_status 1
    [ -z "${output}" ]
    [ "${stderr}" = "$(printf 'stub: decrypt failed\nERROR: Could not encrypt/decrypt... Using the correct key?\nERROR: Lookup FAILED... bad lookup params?')" ]
}

@test "secretcrypt: an agent problem on load is reported as such, not as bad params (F11)" {
    export SC_AGENT_DEC_RC=1
    run_script --separate-stderr secretcrypt k load a
    assert_status 1
    grep -Fq "Does ssh-agent have the identity loaded?" <<< "${stderr}"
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

@test "secretcrypt: unknown command exits 2 with usage; missing key file exits 1 (T5)" {
    run_script secretcrypt k frob a
    assert_status 2
    assert_output_has "ERROR: Command not recognized."
    assert_output_has "Usage:"
    run_script secretcrypt nokey load a
    assert_status 1
    assert_output_has "ERROR: Keyfile not found for 'nokey'."
}

@test "secretcrypt: save stores nothing when encryption fails (M2)" {
    export SC_ENC_RC=1
    run_pipe --separate-stderr secret secretcrypt k save a
    assert_status 1
    assert_log_not '^\[secret-tool\] store'
}

@test "secretcrypt: save and load pass the bytes through unchanged, trailing newlines included" {
    run_pipe $'s1\n\n' secretcrypt k save a
    assert_status 0
    assert_log_has '^\[secret-tool-stdin-od\] +s 1 \\n \\n *$'
    export ST_OUT=$'c1\n\n'
    run_script secretcrypt k load a
    assert_status 0
    assert_log_has '^\[sshcrypt-decrypt-stdin-od\] +c 1 \\n \\n *$'
}

# --- required tools ------------------------------------------------------------
@test "secretcrypt: every command fails up front without secret-tool" {
    run_pipe_without secret-tool --separate-stderr secret secretcrypt k save a
    assert_status 1
    [ "${stderr}" = "ERROR: secret-tool not found in PATH." ]
    assert_log_not '^\[sshcrypt\]'
    for c in load clear; do
        run_without secret-tool --separate-stderr secretcrypt k "${c}" a
        assert_status 1
        [ "${stderr}" = "ERROR: secret-tool not found in PATH." ]
    done
}

@test "secretcrypt: fails up front without sshcrypt" {
    run_without sshcrypt --separate-stderr secretcrypt k load a
    assert_status 1
    [ "${stderr}" = "ERROR: sshcrypt not found in PATH." ]
    assert_log_not '^\[secret-tool\]'
}

@test "secretcrypt: with an age key the stored value is age-armored and either format is read back (H3)" {
    printf 'AGE-SECRET-KEY-1STUBIDENTITY\n' > "${K}/k.agekey"; printf 'age1stubrecipient\n' > "${K}/k.agekey.pub"
    run_pipe secret secretcrypt k save a
    assert_status 0
    assert_log_has "^\\[secret-tool-stdin\\] -----BEGIN AGE ENCRYPTED FILE-----\$"
    assert_log_not ' -p '
    export ST_OUT; ST_OUT=$(printf 'secret' | age -a -r age1stubrecipient)
    : > "${STUBLOG}"
    run_script --separate-stderr secretcrypt k load a
    assert_status 0
    [ "${output}" = secret ]
    assert_log_has '^\[age-identity\] '
    export ST_OUT=v1ct
    run_script --separate-stderr secretcrypt k load a
    assert_status 0
    [ "${output}" = DECRYPTED ]
}

@test "secretcrypt: a failing secret-tool store exits 1" {
    export ST_RC=1
    run_pipe --separate-stderr secret secretcrypt k save a
    assert_status 1
    assert_log_has '^\[secret-tool\] store '
}

@test "secretcrypt: a name that has only an age key is accepted (H3)" {
    rm -f "${K}/k.scryptkey"
    printf 'AGE-SECRET-KEY-1STUBIDENTITY\n' > "${K}/k.agekey"; printf 'age1stubrecipient\n' > "${K}/k.agekey.pub"
    run_pipe secret secretcrypt k save a
    assert_status 0
    assert_log_has "^\\[secret-tool-stdin\\] -----BEGIN AGE ENCRYPTED FILE-----\$"
    run_script --separate-stderr secretcrypt nokey load a
    assert_status 1
    [ "${stderr}" = "ERROR: Keyfile not found for 'nokey'." ]
}

@test "secretcrypt: a missing SECRET_ATTRIBUTE is a usage error, not a lookup of 'secretscrypt: ' (F12)" {
    for c in save load clear; do
        run_script --separate-stderr secretcrypt k "${c}"
        assert_status 2
        grep -Fq "ERROR: Obligatory 'SECRET_ATTRIBUTE' parameter is missing." <<< "${stderr}"
        grep -Fq "Usage:" <<< "${stderr}"
    done
    assert_log_not '^\[secret-tool\]'
}
