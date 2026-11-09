#!/usr/bin/env bats
# The user is "alice" (SUDO_USER), resolved by the getent stub to a home
# inside the sandbox.
load helpers

setup(){
    setup_env
    export SUDO_USER=alice FAKE_USERS="alice bob"
    K="${T}/home-alice/.scrypt"
    mkdir -p "${T}/home-alice"
}

key(){ mkdir -p "${K}"; printf 'masterblob' > "${K}/k.scryptkey"; }
# An age key pair as the stubs produce it; an age-armored ciphertext of $1.
agekey(){ mkdir -p "${K}"; printf 'AGE-SECRET-KEY-1STUBIDENTITY\n' > "${K}/k.agekey"; printf 'age1stubrecipient\n' > "${K}/k.agekey.pub"; }
armor(){ printf '%s' "$1" | age -a -r age1stubrecipient; : > "${STUBLOG}"; }

@test "scrypt: no name prints usage on stderr and exits 2 (T5)" {
    run_script --separate-stderr scrypt
    assert_status 2
    [ -z "${output}" ]
    output="${stderr}"
    assert_output_has "obligatory key 'name' parameter is missing."
    assert_output_has "Usage:"
}

@test "scrypt: unknown command exits 2 (T5)" {
    run_script scrypt k frob
    assert_status 2
    assert_output_has "Unrecognized command."
}

@test "scrypt: setup creates an age key 0600 (+ its 0644 recipient) in a 0700 directory under umask 022 (M5, H3)" {
    umask 022
    run_script scrypt k setup
    assert_status 0
    assert_output_has "Creating KEYFILE ${K}/k.agekey"
    [ "$(stat -c %a "${K}")" = 700 ]
    [ "$(stat -c %a "${K}/k.agekey")" = 600 ]
    [ "$(stat -c %a "${K}/k.agekey.pub")" = 644 ]
    [ "$(tail -1 "${K}/k.agekey")" = AGE-SECRET-KEY-1STUBIDENTITY ]
    [ "$(cat "${K}/k.agekey.pub")" = age1stubrecipient ]
    [ ! -e "${K}/k.scryptkey" ]
    assert_log_not '^\[chown\]'
    assert_log_has '^\[sshcrypt\] agent-encrypt$'
    assert_log_not ' -p '
}

@test "scrypt: setup keeps an existing key" {
    key
    run_script scrypt k setup
    assert_status 0
    [ "$(cat "${K}/k.scryptkey")" = masterblob ]
    assert_log_not '^\[sshcrypt\] agent-encrypt$'
}

@test "scrypt: test prints only the ok line (fixed L5)" {
    key
    export SC_DEC_PASSTHRU=1
    run_script --separate-stderr scrypt k test
    assert_status 0
    [ "${output}" = "Keyfile is ok!" ]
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

@test "scrypt: encrypt and decrypt read stdin redirected from a regular file (T3)" {
    key
    printf 'filedata' > "${T}/in.txt"
    guard
    run "${REPO}/scrypt" k encrypt < "${T}/in.txt"
    assert_status 0
    [ "${output}" = filedata ]
    printf 'ct' > "${T}/in.ct"
    run --separate-stderr "${REPO}/scrypt" k decrypt < "${T}/in.ct"
    assert_status 0
    [ "${output}" = DECRYPTED ]
}

@test "scrypt: stdin from /dev/null (cron) with no filename still says no input (T3)" {
    key
    run_script scrypt k encrypt
    assert_status 1
    assert_output_has "No input given!"
    run_script scrypt k decrypt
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

@test "scrypt: decrypt failure exits 1 (fixed M2)" {
    key
    export SC_DEC_RC=1
    run_pipe --separate-stderr ct scrypt k decrypt
    assert_status 1
    [ -z "${output}" ]
}

@test "scrypt: decrypt without a key says so, without a shell error (fixed L6)" {
    run_pipe --separate-stderr ct scrypt k decrypt
    assert_status 1
    [ "${stderr}" = "ERROR: Encrypted keyfile not found." ]
    assert_log_not '^\[sshcrypt\]'
}

@test "scrypt: an inherited _USER is honoured" {
    export _USER=bob
    mkdir -p "${T}/home-bob"
    run_script scrypt k setup
    assert_status 0
    [ -s "${T}/home-bob/.scrypt/k.agekey" ]
}

@test "scrypt: an inherited _HOME is honoured" {
    export _HOME="${T}/elsewhere"
    mkdir -p "${T}/elsewhere"
    run_script scrypt k setup
    assert_status 0
    [ -s "${T}/elsewhere/.scrypt/k.agekey" ]
}

@test "scrypt family: names that are not plain are rejected" {
    for s in scrypt secretcrypt sscrypt; do
        run_script "${s}" 'a/b' setup
        assert_status 1
        assert_output_has "must be a plain name"
    done
    [ ! -e "${T}/home-alice/.scrypt" ]
}

@test "scrypt family: -h and --help exit 0 with usage on stdout (T6)" {
    for s in scrypt secretcrypt sscrypt; do
        for o in -h --help; do
            run_script --separate-stderr "${s}" "${o}"
            assert_status 0
            assert_output_has "Usage:"
            [ -z "${stderr}" ]
        done
    done
}

@test "scrypt: a failed key creation removes the file without printing it (M5/L6)" {
    export SC_AGENT_ENC_RC=1
    run_script scrypt k setup
    assert_status 1
    assert_output_has "FAILED TO CREATE KEY k."
    assert_output_not "PARTIAL"
    [ ! -e "${K}/k.agekey" ] && [ ! -e "${K}/k.agekey.pub" ]
}

@test "scrypt: setup as root hands the key and its directory to the user (M5)" {
    run_root scrypt k setup
    assert_status 0
    assert_log_has "^\\[chown\\] alice ${K}\$"
    assert_log_order '^\[runuser\]' '^\[age-keygen\]'
    [ -s "${K}/k.agekey" ] && [ -s "${K}/k.agekey.pub" ]
}

# --- required tools ------------------------------------------------------------
@test "scrypt: fails up front without sshcrypt" {
    key
    run_pipe_without sshcrypt --separate-stderr data scrypt k encrypt
    assert_status 1
    [ "${stderr}" = "ERROR: sshcrypt not found in PATH." ]
    [ -z "${output}" ]
}

@test "scrypt: does not need secret-tool" {
    key
    run_pipe_without secret-tool --separate-stderr data scrypt k encrypt
    assert_status 0
    [ "${output}" = data ]
}

@test "scrypt: --help does not need any tool" {
    run_without sshcrypt scrypt --help
    assert_status 0
    assert_output_has "Usage:"
}

# --- every agent call runs as the user (F1) ------------------------------------
@test "scrypt: as root, encrypt talks to the agent as the user (F1)" {
    key
    run_root_pipe data scrypt k encrypt
    assert_status 0
    [ "${output}" = data ]
    assert_log_has '^\[runuser\] -u alice -- bash -c .*sshcrypt encrypt -p '
    assert_log_order '^\[runuser\]' '^\[sshcrypt\]'
    [ "$(grep -c '^\[runuser\]' "${STUBLOG}")" = 1 ]
}

@test "scrypt: as root, decrypt from a file talks to the agent as the user (F1)" {
    key
    printf 'ct' > "${T}/in.enc"
    run_root scrypt k decrypt "${T}/in.enc"
    assert_status 0
    [ "${output}" = DECRYPTED ]
    assert_log_has '^\[runuser\] -u alice -- bash -c .*sshcrypt decrypt -p '
    assert_log_order '^\[runuser\]' '^\[sshcrypt\]'
}

@test "scrypt: as root, setup and test use the user's agent (F1)" {
    run_root scrypt k setup
    assert_status 0
    assert_log_order '^\[runuser\]' '^\[age-keygen\]'
    assert_log_order '^\[runuser\]' '^\[sshcrypt\]'
    : > "${STUBLOG}"
    run_root scrypt k test
    assert_status 0
    assert_output_has "Keyfile is ok!"
    assert_log_order '^\[runuser\]' '^\[sshcrypt\]'
    assert_log_order '^\[runuser\]' '^\[age\]'
    [ "$(grep -c '^\[runuser\]' "${STUBLOG}")" = 2 ]
}

@test "scrypt: as root, fails up front without runuser" {
    key
    run_root_without runuser --separate-stderr scrypt k test
    assert_status 1
    [ "${stderr}" = "ERROR: runuser not found in PATH." ]
    assert_log_not '^\[sshcrypt\]'
}

@test "scrypt: as a user, runuser is not needed" {
    key
    run_without runuser scrypt k test
    assert_status 0
    assert_output_has "Keyfile is ok!"
}

# --- age keys (H3) ---------------------------------------------------------------
@test "scrypt: encrypt with an age key uses the recipient and never touches the agent (H3)" {
    agekey
    run_pipe data scrypt k encrypt
    assert_status 0
    [ "${output}" = "$(printf 'data' | age -a -r age1stubrecipient)" ]
    assert_log_has '^\[age\] -a -r age1stubrecipient$'
    assert_log_not '^\[sshcrypt\]'
    assert_log_not ' -p '
}

@test "scrypt: an age key wins over a v1 key for encrypt; a v1-only name keeps encrypting v1 (Q1)" {
    key
    run_pipe data scrypt k encrypt
    assert_status 0
    assert_log_has '^\[sshcrypt\] encrypt -p masterblob$'
    [ "${output}" = data ]
    agekey
    : > "${STUBLOG}"
    run_pipe data scrypt k encrypt
    assert_status 0
    assert_log_has '^\[age\] -a -r '
    assert_log_not '^\[sshcrypt\] encrypt'
}

@test "scrypt: decrypt detects the format per input: age with the identity on an fd, v1 with sshcrypt (H3)" {
    key; agekey
    local ct; ct=$(armor 'plain')
    run_pipe -- "${ct}" scrypt k decrypt
    assert_status 0
    [ "${output}" = plain ]
    assert_log_has '^\[age\] -d -i /dev/fd/[0-9]+$'
    assert_log_has '^\[age-identity\] AGE-SECRET-KEY-1STUBIDENTITY$'
    assert_log_not ' -p '
    : > "${STUBLOG}"
    run_pipe v1ct scrypt k decrypt
    assert_status 0
    [ "${output}" = DECRYPTED ]
    assert_log_has '^\[sshcrypt\] decrypt -p masterblob$'
    assert_log_not '^\[age\]'
    printf '%s' "${ct}" > "${T}/in.age"
    : > "${STUBLOG}"
    run_script scrypt k decrypt "${T}/in.age"
    assert_status 0
    [ "${output}" = plain ]
    assert_log_has '^\[age\] -d -i '
}

@test "scrypt: decrypt names the key file an input needs when it is missing (H3)" {
    agekey
    run_pipe --separate-stderr v1ct scrypt k decrypt
    assert_status 1
    grep -Fq "v1 ciphertext, but ${K}/k.scryptkey is missing" <<< "${stderr}"
    assert_log_not '^\[sshcrypt\] decrypt'
    rm "${K}/k.agekey" "${K}/k.agekey.pub"; key
    local ct; ct=$(armor 'plain')
    run_pipe --separate-stderr -- "${ct}" scrypt k decrypt
    assert_status 1
    grep -Fq "age ciphertext, but ${K}/k.agekey is missing" <<< "${stderr}"
    assert_log_not '^\[age\]'
}

@test "scrypt: test with an age key round-trips with one agent call and no -p (H3)" {
    agekey
    run_script --separate-stderr scrypt k test
    assert_status 0
    [ "${output}" = "Keyfile is ok!" ]
    assert_log_has '^\[age\] -a -r '
    assert_log_has '^\[age\] -d -i '
    [ "$(grep -c '^\[sshcrypt\] agent-decrypt$' "${STUBLOG}")" = 1 ]
    assert_log_not ' -p '
    export AGE_DEC_RC=1
    run_script scrypt k test
    assert_status 1
    assert_output_has "Using the correct key?"
}

@test "scrypt: as root, age encrypt and decrypt run as the user (H3, F1)" {
    agekey
    run_root_pipe data scrypt k encrypt
    assert_status 0
    assert_log_order '^\[runuser\]' '^\[age\]'
    local ct; ct=$(armor 'plain')
    run_root_pipe -- "${ct}" scrypt k decrypt
    assert_status 0
    [ "${output}" = plain ]
    assert_log_order '^\[runuser\]' '^\[sshcrypt\]'
    assert_log_order '^\[runuser\]' '^\[age\]'
}

@test "scrypt: age paths need age; v1 paths and setup-with-existing-key do not (H3)" {
    agekey
    run_pipe_without age --separate-stderr data scrypt k encrypt
    assert_status 1
    [ "${stderr}" = "ERROR: age not found in PATH." ]
    run_without age --separate-stderr scrypt k setup
    assert_status 1
    [ "${stderr}" = "ERROR: age not found in PATH." ]
    rm "${K}/k.agekey" "${K}/k.agekey.pub"; key
    run_pipe_without age data scrypt k encrypt
    assert_status 0
    [ "${output}" = data ]
    run_without age scrypt k setup
    assert_status 0
}

# --- migrate: v1 ciphertexts to the age format (H3) ----------------------------
v1_files(){ key; export SC_DEC_OUT=plain; printf 'v1ct' > "${T}/f1"; printf 'v1ct' > "${T}/f2"; printf 'other' | age -a -r age1stubrecipient > "${T}/f3"; : > "${STUBLOG}"; }

@test "scrypt: migrate creates the age key beside the v1 key and re-encrypts the named files (H3)" {
    v1_files
    run_script scrypt k migrate "${T}/f1" "${T}/f2" "${T}/f3"
    assert_status 0
    [ -s "${K}/k.agekey" ] && [ -s "${K}/k.agekey.pub" ] && [ -f "${K}/k.scryptkey" ]
    [ "$(cat "${T}/f1")" = "$(printf 'plain' | age -a -r age1stubrecipient)" ]
    [ "$(cat "${T}/f2")" = "$(printf 'plain' | age -a -r age1stubrecipient)" ]
    [ "$(cat "${T}/f3")" = "$(printf 'other' | age -a -r age1stubrecipient)" ]
    [ -z "$(ls "${T}"/*.new 2>/dev/null)" ]
    # two v1 decrypts per file: one feeds the age encryption, one the read-back digest
    [ "$(grep -c '^\[sshcrypt\] decrypt -p masterblob$' "${STUBLOG}")" = 4 ]
    [ "$(grep -c '^\[age\] -d -i ' "${STUBLOG}")" = 2 ]
    assert_output_has "migrated ${T}/f1"
    assert_output_has "${K}/k.scryptkey kept"
}

@test "scrypt: migrate keeps the original when the re-encrypted file does not read back (H3)" {
    v1_files
    export AGE_DEC_OUT=wrong
    run_script --separate-stderr scrypt k migrate "${T}/f1"
    assert_status 1
    [ "$(cat "${T}/f1")" = v1ct ]
    [ ! -e "${T}/f1.new" ]
    grep -Fq "cannot migrate ${T}/f1" <<< "${stderr}"
    grep -Fq "original kept" <<< "${stderr}"
}

@test "scrypt: migrate without files only creates the age key; it is idempotent (H3)" {
    key
    run_script scrypt k migrate
    assert_status 0
    [ -s "${K}/k.agekey" ]
    assert_output_has "Creating KEYFILE ${K}/k.agekey"
    : > "${STUBLOG}"
    run_script scrypt k migrate
    assert_status 0
    assert_log_not '^\[age-keygen\]'
    assert_log_not '^\[sshcrypt\]'
}

@test "scrypt: migrate as root decrypts and encrypts as the user and keeps the file's owner (H3, F1)" {
    v1_files
    run_root scrypt k migrate "${T}/f1"
    assert_status 0
    assert_log_order '^\[runuser\]' '^\[sshcrypt\]'
    assert_log_order '^\[runuser\]' '^\[age\]'
    assert_log_has "^\\[chown\\] --reference=${T}/f1 ${T}/f1.new\$"
    [ "$(head -1 "${T}/f1")" = "-----BEGIN AGE ENCRYPTED FILE-----" ]
}

@test "scrypt: migrate needs age; a missing file and a v1 file without the v1 key are reported (H3)" {
    v1_files
    run_without age --separate-stderr scrypt k migrate "${T}/f1"
    assert_status 1
    [ "${stderr}" = "ERROR: age not found in PATH." ]
    run_script --separate-stderr scrypt k migrate "${T}/nosuch"
    assert_status 1
    grep -Fq "File not found: ${T}/nosuch" <<< "${stderr}"
    rm "${K}/k.scryptkey"
    run_script --separate-stderr scrypt k migrate "${T}/f1"
    assert_status 1
    grep -Fq "v1 ciphertext, but ${K}/k.scryptkey is missing" <<< "${stderr}"
    [ "$(cat "${T}/f1")" = v1ct ]
}

# --- paths verified by hand during the review (F3) ------------------------------
@test "scrypt: an agent that cannot decrypt the v1 key is reported as an agent problem" {
    key
    export SC_AGENT_DEC_RC=1
    run_pipe --separate-stderr data scrypt k encrypt
    assert_status 1
    [ -z "${output}" ]
    grep -Fq "ERROR: Could not encrypt/decrypt... Does ssh-agent have the identity loaded?" <<< "${stderr}"
    assert_log_not '^\[sshcrypt\] encrypt'
    [ "$(grep -c '^\[sshcrypt\] agent-decrypt$' "${STUBLOG}")" = 1 ]
}

@test "scrypt: decrypt reads a file argument" {
    key
    printf 'ct' > "${T}/in.ct"
    run_script --separate-stderr scrypt k decrypt "${T}/in.ct"
    assert_status 0
    [ "${output}" = DECRYPTED ]
    assert_log_has '^\[sshcrypt\] decrypt -p masterblob$'
}

# --- one agent call per operation (T11) ------------------------------------------
@test "scrypt: v1 encrypt, decrypt and test ask the agent once per call, not once more to check it (T11)" {
    key
    run_pipe data scrypt k encrypt
    assert_status 0
    [ "$(grep -c '^\[sshcrypt\] agent-decrypt$' "${STUBLOG}")" = 1 ]
    : > "${STUBLOG}"
    run_pipe ct scrypt k decrypt
    assert_status 0
    [ "$(grep -c '^\[sshcrypt\] agent-decrypt$' "${STUBLOG}")" = 1 ]
    : > "${STUBLOG}"
    run_script scrypt k test
    assert_status 0
    [ "$(grep -c '^\[sshcrypt\] agent-decrypt$' "${STUBLOG}")" = 2 ]
}

@test "scrypt: an agent that cannot unlock the age key is reported as an agent problem, for decrypt and test (T11)" {
    agekey
    export SC_AGENT_DEC_RC=1
    run_pipe --separate-stderr -- "$(armor hi)" scrypt k decrypt
    assert_status 1
    [ -z "${output}" ]
    grep -Fq "ERROR: Could not encrypt/decrypt... Does ssh-agent have the identity loaded?" <<< "${stderr}"
    assert_log_not '^\[age\] -d'
    run_script --separate-stderr scrypt k test
    assert_status 1
    grep -Fq "Does ssh-agent have the identity loaded?" <<< "${stderr}"
}

@test "scrypt: a v1 test whose agent fails says so (T11)" {
    key
    export SC_AGENT_DEC_RC=1
    run_script --separate-stderr scrypt k test
    assert_status 1
    grep -Fq "Does ssh-agent have the identity loaded?" <<< "${stderr}"
}

@test "scrypt: migrate preserves NUL bytes in a binary v1 file (H3 fix)" {
    key
    printf 'v1ct' > "${T}/bin"
    export SC_DEC_NUL=1
    run_script --separate-stderr scrypt k migrate "${T}/bin"
    assert_status 0
    assert_output_has "migrated ${T}/bin"
    ! grep -q 'null byte' <<< "${stderr}"
    [ "$(head -1 "${T}/bin")" = "-----BEGIN AGE ENCRYPTED FILE-----" ]
    cmp <(age -d -i <(printf 'AGE-SECRET-KEY-1STUBIDENTITY\n') < "${T}/bin") <(printf 'a\0b\0c')
}
