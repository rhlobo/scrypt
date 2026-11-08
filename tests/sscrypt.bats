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

@test "sscrypt: a failed decrypt fails loudly, with scrypt's own reason first (fixed M2, F11)" {
    export SC_DEC_RC=1
    run_script --separate-stderr sscrypt k lookup attr val
    assert_status 1
    [ -z "${output}" ]
    [ "${stderr}" = "$(printf 'stub: decrypt failed\nERROR: Could not encrypt/decrypt... Using the correct key?\nERROR: Lookup FAILED... bad lookup params?')" ]
}

@test "sscrypt: a failed lookup fails loudly and decrypts nothing (fixed M2)" {
    export ST_RC=1
    run_script --separate-stderr sscrypt k lookup attr val
    assert_status 1
    [ -z "${output}" ]
    assert_log_not '^\[sshcrypt\] decrypt'
}

@test "sscrypt: clear and search pass through" {
    run_script sscrypt k clear attr val
    assert_status 0
    assert_log_has '^\[secret-tool\] clear attr val$'
    run_script sscrypt k search attr val
    assert_status 0
    assert_log_has '^\[secret-tool\] search attr val$'
}

@test "sscrypt: unknown command exits 2 with usage (T5)" {
    run_script sscrypt k frob
    assert_status 2
    assert_output_has "ERROR: Command not recognized."
    assert_output_has "Usage:"
}

@test "sscrypt: store stores nothing when encryption fails (M2)" {
    export SC_ENC_RC=1
    run_pipe --separate-stderr secret sscrypt k store --label=L attr val
    assert_status 1
    assert_log_not '^\[secret-tool\] store'
}

@test "sscrypt: store and lookup pass the bytes through unchanged, trailing newlines included" {
    run_pipe $'s1\n\n' sscrypt k store --label=L attr val
    assert_status 0
    assert_log_has '^\[secret-tool-stdin-od\] +s 1 \\n \\n *$'
    export ST_OUT=$'c1\n\n'
    run_script sscrypt k lookup attr val
    assert_status 0
    assert_log_has '^\[sshcrypt-decrypt-stdin-od\] +c 1 \\n \\n *$'
}

# --- required tools ------------------------------------------------------------
@test "sscrypt: every command fails up front without secret-tool" {
    run_pipe_without secret-tool --separate-stderr secret sscrypt k store --label=L attr val
    assert_status 1
    [ "${stderr}" = "ERROR: secret-tool not found in PATH." ]
    assert_log_not '^\[sshcrypt\]'
    for c in lookup clear search; do
        run_without secret-tool --separate-stderr sscrypt k "${c}" attr val
        assert_status 1
        [ "${stderr}" = "ERROR: secret-tool not found in PATH." ]
    done
}

@test "sscrypt: with an age key the stored value is age-armored and either format is read back (H3)" {
    printf 'AGE-SECRET-KEY-1STUBIDENTITY\n' > "${K}/k.agekey"; printf 'age1stubrecipient\n' > "${K}/k.agekey.pub"
    run_pipe secret sscrypt k store --label=L attr val
    assert_status 0
    assert_log_has "^\\[secret-tool-stdin\\] -----BEGIN AGE ENCRYPTED FILE-----\$"
    assert_log_not ' -p '
    export ST_OUT; ST_OUT=$(printf 'secret' | age -a -r age1stubrecipient)
    : > "${STUBLOG}"
    run_script --separate-stderr sscrypt k lookup attr val
    assert_status 0
    [ "${output}" = secret ]
    assert_log_has '^\[age-identity\] '
    export ST_OUT=v1ct
    run_script --separate-stderr sscrypt k lookup attr val
    assert_status 0
    [ "${output}" = DECRYPTED ]
}

@test "sscrypt: a name that has only an age key is accepted (H3)" {
    rm -f "${K}/k.scryptkey"
    printf 'AGE-SECRET-KEY-1STUBIDENTITY\n' > "${K}/k.agekey"; printf 'age1stubrecipient\n' > "${K}/k.agekey.pub"
    run_pipe secret sscrypt k store --label=l a b
    assert_status 0
    assert_log_has "^\\[secret-tool-stdin\\] -----BEGIN AGE ENCRYPTED FILE-----\$"
}
