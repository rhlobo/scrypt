#!/usr/bin/env bats
load helpers

setup(){
    setup_env
    use_user tuser
}

# Run a snippet with lib.sh sourced.
lib(){
    guard || return 1
    run --separate-stderr bash -c '. "$1"; shift; eval "$*"' _ "${REPO}/lib.sh" "$@" </dev/null
}

lib_root(){
    guard || return 1
    run --separate-stderr unshare -Ur bash -c '. "$1"; shift; eval "$*"' _ "${REPO}/lib.sh" "$@" </dev/null
}

@test "lib: info/warn/error print prefixed lines on stderr only" {
    lib 'info one; warn two; error three'
    assert_status 0
    [ -z "${output}" ]
    [ "${stderr}" = "$(printf 'INFO: one\nWARN: two\nERROR: three')" ]
}

@test "lib: die prints ERROR and exits 1" {
    lib 'die boom; echo not-reached'
    assert_status 1
    [ "${stderr}" = "ERROR: boom" ]
    [ -z "${output}" ]
}

@test "lib: require_cmd passes for present tools" {
    lib 'require_cmd cat sshcrypt'
    assert_status 0
}

@test "lib: require_cmd dies with the old message on the first missing tool" {
    lib 'require_cmd cat no-such-tool-xyz other-missing'
    assert_status 1
    [ "${stderr}" = "ERROR: no-such-tool-xyz not found in PATH." ]
}

@test "lib: run_as_user runs directly when not root" {
    lib 'run_as_user echo hi'
    assert_status 0
    [ "${output}" = hi ]
    assert_log_not '^\[runuser\]'
}

@test "lib: run_as_user drops to _USER through runuser when root" {
    lib_root 'run_as_user echo hi'
    assert_status 0
    [ "${output}" = hi ]
    assert_log_has '^\[runuser\] -u tuser -- echo hi$'
}

@test "lib: sourcing twice is harmless" {
    lib '. "'"${REPO}"'/lib.sh"; info ok'
    assert_status 0
    [ "${stderr}" = "INFO: ok" ]
}

# --- resolve_user_home --------------------------------------------------------
rh(){ lib 'resolve_user_home || exit 1; echo "${_USER} ${_HOME}"'; }

@test "resolve_user_home: SUDO_USER, home from getent" {
    unset _USER _HOME
    export SUDO_USER=alice FAKE_USERS=alice
    mkdir -p "${T}/home-alice"
    rh
    assert_status 0
    [ "${output}" = "alice ${T}/home-alice" ]
}

@test "resolve_user_home: DOAS_USER when SUDO_USER is absent" {
    unset _USER _HOME
    export DOAS_USER=bob FAKE_USERS=bob
    mkdir -p "${T}/home-bob"
    rh
    assert_status 0
    [ "${output}" = "bob ${T}/home-bob" ]
}

@test "resolve_user_home: logname when neither sudo nor doas set a user" {
    unset _USER _HOME
    export FAKE_LOGNAME=carol FAKE_USERS=carol
    mkdir -p "${T}/home-carol"
    rh
    assert_status 0
    [ "${output}" = "carol ${T}/home-carol" ]
}

@test "resolve_user_home: an existing _USER wins" {
    unset _HOME
    export _USER=dave SUDO_USER=alice FAKE_USERS="alice dave"
    mkdir -p "${T}/home-dave"
    rh
    assert_status 0
    [ "${output}" = "dave ${T}/home-dave" ]
}

@test "resolve_user_home: an existing _HOME wins" {
    export _USER=dave _HOME="${T}/elsewhere" FAKE_USERS=dave
    mkdir -p "${T}/elsewhere"
    rh
    assert_status 0
    [ "${output}" = "dave ${T}/elsewhere" ]
}

@test "resolve_user_home: unknown user fails with a clear error" {
    unset _HOME
    export _USER=nosuch
    rh
    assert_status 1
    [ "${stderr}" = "ERROR: cannot resolve home directory for user 'nosuch'" ]
}

@test "resolve_user_home: empty _USER and failing logname fall back to id -un" {
    unset _USER _HOME
    export FAKE_USERS="$(id -un)"
    mkdir -p "${T}/home-$(id -un)"
    rh
    assert_status 0
    [ "${output}" = "$(id -un) ${T}/home-$(id -un)" ]
}

# --- validate_name ------------------------------------------------------------
@test "validate_name: accepts plain names" {
    for n in d1 6EQUJ5_data base.ssss dct1.bak a-b A; do
        lib "validate_name '${n}'"
        assert_status 0
    done
}

@test "validate_name: rejects paths, dots, spaces, options, globs and empty" {
    for n in . .. a/b 'a b' -r '*' '' ../etc 'x;y' .hidden; do
        lib "validate_name '${n}'"
        assert_status 1
    done
}

# --- usage: help on stdout, errors on stderr with exit 2 (T5, T6) --------------
@test "lib: usage --help prints the usage block on stdout and exits 0 (T6)" {
    lib '_USAGE="U-BLOCK"; usage --help; echo not-reached'
    assert_status 0
    [ "${output}" = "U-BLOCK" ]
    [ -z "${stderr}" ]
}

@test "lib: usage with a message prints it and the block on stderr and exits 2 (T5)" {
    lib '_USAGE="U-BLOCK"; usage "ERROR: bad"; echo not-reached'
    assert_status 2
    [ -z "${output}" ]
    [ "${stderr}" = "$(printf 'ERROR: bad\nU-BLOCK')" ]
}

@test "lib: usage without a message prints only the block on stderr and exits 2 (T5)" {
    lib '_USAGE="U-BLOCK"; usage; echo not-reached'
    assert_status 2
    [ -z "${output}" ]
    [ "${stderr}" = "U-BLOCK" ]
}

# --- ciphertext format detection (H3) -----------------------------------------
@test "lib: age_armored tells an armored age file from anything else" {
    lib 'age_armored "$(printf -- "-----BEGIN AGE ENCRYPTED FILE-----\nYWJj\n-----END AGE ENCRYPTED FILE-----\n")"'
    assert_status 0
    lib 'age_armored "-----BEGIN AGE ENCRYPTED FILE-----"'
    assert_status 0
    lib 'age_armored "YWJjZGVm"'
    assert_status 1
    lib 'age_armored ""'
    assert_status 1
    lib 'age_armored " -----BEGIN AGE ENCRYPTED FILE-----"'
    assert_status 1
}

@test "validate_name: rejects accented letters under a UTF-8 locale and names over 127 bytes (F14)" {
    local long
    long=$(printf 'a%.0s' $(seq 1 128))
    lib "LC_ALL=C.UTF-8 validate_name 'caf\xc3\xa9'"
    assert_status 1
    lib "LANG=en_US.UTF-8 validate_name \$'caf\xc3\xa9'"
    assert_status 1
    lib "validate_name '${long}'"
    assert_status 1
    lib "validate_name '${long%a}'"
    assert_status 0
}

@test "resolve_user_home: a _HOME that is not a directory fails with a clear error (F9)" {
    export _USER=dave _HOME="${T}/nowhere" FAKE_USERS=dave
    rh
    assert_status 1
    [ "${stderr}" = "ERROR: home directory '${T}/nowhere' of user 'dave' does not exist" ]
    unset _HOME
    export _USER=ghost FAKE_USERS=ghost
    rh
    assert_status 1
    [ "${stderr}" = "ERROR: home directory '${T}/home-ghost' of user 'ghost' does not exist" ]
}
