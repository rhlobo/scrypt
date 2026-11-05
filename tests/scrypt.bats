#!/usr/bin/env bats
# Until the scripts honour _HOME, they resolve the home as `eval echo ~` with
# an empty user (logname fails in the sandbox), which is the sandbox $HOME.
load helpers

setup(){
    setup_env
    K="${HOME}/.scrypt"
}

key(){ mkdir -p "${K}"; printf 'masterblob' > "${K}/k.scryptkey"; }

@test "scrypt: no name prints usage and exits 1" {
    run_script scrypt
    assert_status 1
    assert_output_has "obligatory key 'name' parameter is missing."
    assert_output_has "Usage:"
}

@test "scrypt: unknown command exits 1" {
    run_script scrypt k frob
    assert_status 1
    assert_output_has "Unrecognized command."
}

@test "scrypt: setup creates the key file world-readable (BUG M5)" {
    umask 022
    run_script scrypt k setup
    assert_status 0
    assert_output_has "Creating KEYFILE ${K}/k.scryptkey"
    [ "$(stat -c %a "${K}")" = 755 ]
    [ "$(stat -c %a "${K}/k.scryptkey")" = 644 ]
    [ -s "${K}/k.scryptkey" ]
    assert_log_has '^\[sshcrypt\] agent-encrypt$'
}

@test "scrypt: setup keeps an existing key" {
    key
    run_script scrypt k setup
    assert_status 0
    [ "$(cat "${K}/k.scryptkey")" = masterblob ]
    assert_log_not '^\[sshcrypt\] agent-encrypt$'
}

@test "scrypt: test prints the round-trip plaintext before the ok line (BUG L5)" {
    key
    export SC_DEC_PASSTHRU=1
    run_script --separate-stderr scrypt k test
    assert_status 0
    [ "${output}" = "PLAINTEXTKeyfile is ok!" ]
}

@test "scrypt: test without a key exits 1" {
    run_script scrypt k test
    assert_status 1
    assert_output_has "Encrypted keyfile not found."
}

@test "scrypt: encrypt reads a pipe" {
    key
    run_pipe --separate-stderr data scrypt k encrypt
    assert_status 0
    [ "${output}" = data ]
    assert_log_has '^\[sshcrypt\] encrypt -p masterblob$'
}

@test "scrypt: encrypt reads a file argument" {
    key
    printf 'filedata' > "${T}/in.txt"
    run_script --separate-stderr scrypt k encrypt "${T}/in.txt"
    assert_status 0
    [ "${output}" = filedata ]
}

@test "scrypt: encrypt with stdin redirected from a file says no input (L4, kept)" {
    key
    printf 'filedata' > "${T}/in.txt"
    guard
    run "${REPO}/scrypt" k encrypt < "${T}/in.txt"
    assert_status 1
    assert_output_has "No input given!"
}

@test "scrypt: encrypt without a key exits 1" {
    run_pipe data scrypt k encrypt
    assert_status 1
    assert_output_has "Encrypted keyfile not found."
}

@test "scrypt: encrypt failure exits 1" {
    key
    export SC_ENC_RC=1
    run_pipe data scrypt k encrypt
    assert_status 1
    assert_output_has "Using the correct key?"
}

@test "scrypt: decrypt reads a pipe" {
    key
    run_pipe --separate-stderr ct scrypt k decrypt
    assert_status 0
    [ "${output}" = DECRYPTED ]
    assert_log_has '^\[sshcrypt\] decrypt -p masterblob$'
}

@test "scrypt: decrypt failure still exits 0 (BUG M2)" {
    key
    export SC_DEC_RC=1
    run_pipe --separate-stderr ct scrypt k decrypt
    assert_status 0
    [ -z "${output}" ]
}

@test "scrypt: decrypt without a key leaks a shell redirection error (BUG L6)" {
    run_pipe --separate-stderr ct scrypt k decrypt
    assert_status 1
    grep -Fq "No such file or directory" <<< "${stderr}"
    grep -Fq "Does ssh-agent have the identity loaded?" <<< "${stderr}"
}
