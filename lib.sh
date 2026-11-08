# shellcheck shell=bash
# lib.sh — shared helpers for this repo's scripts. Sourced, never executed.
# Functions shared with the sibling repo (scrypt) must stay identical there.

[ -n "${_LIB_LOADED:-}" ] && return
_LIB_LOADED=1

# --- user and home resolution -----------------------------------------------
# Sets and exports _USER and _HOME. _USER: existing _USER, SUDO_USER,
# DOAS_USER, logname, id -un. _HOME: existing _HOME, else the passwd entry.
# The user name is only ever passed as an argument, never run as code.
resolve_user_home(){
    if [ -z "${_USER:-}" ]; then
        _USER="${SUDO_USER:-${DOAS_USER:-}}"
    fi
    if [ -z "${_USER}" ]; then
        _USER=$(logname 2>/dev/null) || _USER=""
    fi
    if [ -z "${_USER}" ]; then
        _USER=$(id -un)
    fi
    if [ -z "${_HOME:-}" ]; then
        _HOME=$(getent passwd "${_USER}" | cut -d: -f6) || _HOME=""
    fi
    if [ -z "${_HOME}" ]; then
        error "cannot resolve home directory for user '${_USER}'"
        return 1
    fi
    if [ ! -d "${_HOME}" ]; then
        error "home directory '${_HOME}' of user '${_USER}' does not exist"
        return 1
    fi
    export _USER _HOME
}

# --- messages: human-oriented text goes to stderr ----------------------------
info(){ printf 'INFO: %s\n' "$*" >&2; }
warn(){ printf 'WARN: %s\n' "$*" >&2; }
error(){ printf 'ERROR: %s\n' "$*" >&2; }
die(){ error "$@"; exit 1; }

# usage [text]   optional text, then the script's $_USAGE block, on stderr; exit 2
#                (2 = bad invocation, as opposed to 1 = the operation failed)
# usage --help   the $_USAGE block on stdout (it was asked for); exit 0
usage(){
    if [ "${1:-}" = --help ]; then
        printf '%s\n' "${_USAGE}"
        exit 0
    fi
    if [ -n "${1:-}" ]; then
        printf '%s\n' "$1" >&2
    fi
    printf '%s\n' "${_USAGE}" >&2
    exit 2
}

# --- dependencies ------------------------------------------------------------
require_cmd(){
    local cmd
    for cmd in "$@"; do
        command -v "${cmd}" >/dev/null 2>&1 || die "${cmd} not found in PATH."
    done
}

# --- input validation --------------------------------------------------------
# A <name> is used as a device-mapper name, a path component and a lookup key.
# Matched in the C locale, so the ranges are ASCII whatever the caller's
# locale; at most 127 bytes, device-mapper's name limit.
validate_name(){
    local LC_ALL=C
    [ "${#1}" -le 127 ] && [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

require_valid_name(){
    validate_name "${1:-}" || die "'name' must be a plain name: letters, digits, '.', '_' or '-', starting with a letter or digit (got '${1:-}')."
}

# --- privilege drop ----------------------------------------------------------
# As root, run the command as $_USER (argv passed through, no shell string);
# otherwise run it directly.
run_as_user(){
    if [ "${EUID}" -eq 0 ]; then
        runuser -u "${_USER}" -- "$@"
    else
        "$@"
    fi
}

# --- ciphertext format -------------------------------------------------------
# True when $1 (a file's content, or just its first line) is an ASCII-armored
# age file; anything else is the v1 sshcrypt base64 format.
age_armored(){
    [ "${1%%$'\n'*}" = "-----BEGIN AGE ENCRYPTED FILE-----" ]
}
