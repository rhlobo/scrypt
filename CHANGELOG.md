# Changelog

Every behaviour change is listed here under its commit subject.

## Unreleased

- refactor: shared lib.sh, env-bash shebang, resolve_user_home, validate_name (BEHAVIOUR CHANGE: _USER/_HOME inherited from env; names whitelisted)
  The user and home now come from `_USER`/`_HOME` if set, else `SUDO_USER`,
  `DOAS_USER`, `logname` or `id -un`, with the home from the passwd database
  (no eval). An unknown user is an error. Key names must match
  `^[A-Za-z0-9][A-Za-z0-9._-]*$`. `-h`/`--help` print usage and exit 0.
  Usage blocks and parse errors go to stderr.
- fix: decrypt/load/lookup fail loudly; do not store a secret when encryption failed (BEHAVIOUR CHANGE: exit 1 on failure) (M2)
  `scrypt decrypt` exits 1 when decryption fails. `secretcrypt load` and
  `sscrypt lookup` print `ERROR: Lookup FAILED…` and exit 1 when the lookup or
  the decryption fails, and decrypt nothing after a failed lookup.
  `secretcrypt save` and `sscrypt store` exit 1 and store nothing when
  encryption fails (they used to store an empty secret and exit 0).
- fix: scrypt key files 0600 in a 0700 dir; test no longer prints the round-trip plaintext (BEHAVIOUR CHANGE) (M5, L5)
  New `~/.scrypt/` directories are 0700 and new `*.scryptkey` files 0600; run
  as root, both are chowned to the user. Existing files are not touched. A
  failed key creation is removed without being printed. `scrypt <name> test`
  prints only `Keyfile is ok!`.
