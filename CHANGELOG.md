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
- fix: check required tools up front, per script (BEHAVIOUR CHANGE: a missing tool fails early with "ERROR: <cmd> not found in PATH.")
  `secretcrypt` and `sscrypt` now check secret-tool as well as sshcrypt
  before doing anything, so a missing keyring tool is reported once instead
  of as a "command not found" after encryption. `scrypt` still needs only
  sshcrypt. `--help` never needs a tool. Base utilities (coreutils, grep,
  sed, awk) are assumed, as lib.sh already needs them before any check can
  run.
- fix: scrypt talks to the ssh-agent only as the user (BEHAVIOUR CHANGE: no root agent access; runuser needed as root) (F1)
  Run as root, `scrypt` (and so `secretcrypt`/`sscrypt`) used root's own
  agent for every `sshcrypt` call. Every agent call now runs as the
  invoking user through `runuser`, against that user's agent and keys; as
  root, `runuser` is checked up front. Root needs `SSH_AUTH_SOCK` to
  survive sudo/doas (`Defaults env_keep += "SSH_AUTH_SOCK"`, or doas
  `setenv { SSH_AUTH_SOCK }`); as a normal user nothing changes.
- fix: usage errors exit 2 and --help goes to stdout (BEHAVIOUR CHANGE: exit status and stream) (T5, T6)
  A missing key name or an unknown command now prints the usage block on
  stderr and exits 2 instead of 1 (`secretcrypt`/`sscrypt` used to print
  only the error line), so callers can tell a bad invocation from a failed
  operation. `-h` and `--help` print the usage on stdout.
- feat: scrypt keys are age identities; encrypt needs no agent, decrypt reads the format per input (BEHAVIOUR CHANGE: new key files, new dependency age) (H3)
  `scrypt <name> setup` now creates `~/.scrypt/<name>.agekey` (an age
  identity, encrypted to the ssh-agent) and `<name>.agekey.pub`; it keeps an
  existing v1 `<name>.scryptkey` untouched. With an age key, `encrypt` runs
  `age -a -r <recipient>` — no agent call and no secret in any argv — and
  `decrypt` reads the identity through a file descriptor. A name that only
  has a v1 key keeps encrypting v1 until `migrate` is run. `decrypt` tells
  the two ciphertext formats apart per input and names the key file it
  lacks. `secretcrypt save`/`sscrypt store` therefore store age-armored
  values once the name has an age key; `load`/`lookup` read either format,
  and both tools accept a name that has only an age key (a name set up after
  this change has no `.scryptkey` at all).
  Age paths need `age` and `age-keygen`; v1 paths do not.
- feat: scrypt migrate re-encrypts v1 files to the age format (BEHAVIOUR CHANGE: new command) (H3)
  `scrypt <name> migrate [file…]` creates `<name>.agekey` if it is missing,
  then for each file decrypts v1, encrypts to the age recipient into
  `<file>.new` (same mode and owner), reads it back and compares, and only
  then moves it over the original; a file that does not read back is
  reported and kept. Age files are skipped. `<name>.scryptkey` is never
  deleted — scrypt cannot know which v1 ciphertexts still exist (keyring
  values, for one); delete it once none are left, and `decrypt` names it if
  that was premature. Keyring values migrate on their next `save`/`store`
  (`secretcrypt <k> load A | secretcrypt <k> save A` does one by hand).
- fix: a home directory that does not exist is an error (BEHAVIOUR CHANGE: clear ERROR instead of raw tool errors) (F9)
  A wrong `_HOME` override, or a passwd entry pointing at a missing
  directory, now stops every script with `ERROR: home directory '<path>' of
  user '<user>' does not exist` instead of `mkdir`/`cat` failures later.
- fix: names are matched in the C locale and capped at 127 bytes (BEHAVIOUR CHANGE: longer names are rejected) (F14)
  `validate_name` no longer depends on the caller's locale for its letter
  ranges; 127 bytes is the limit shared with dcrypt's device-mapper names.
- fix: secretcrypt load and sscrypt lookup pass scrypt's stderr through (BEHAVIOUR CHANGE: extra ERROR lines on a failed decrypt) (F11)
  An agent problem used to surface only as "Lookup FAILED... bad lookup
  params?"; scrypt's own reason (agent, wrong key, missing key file) now
  precedes that line.
- fix: secretcrypt requires the SECRET_ATTRIBUTE argument (BEHAVIOUR CHANGE: usage error, exit 2) (F12)
  `secretcrypt <key> load` with no attribute used to look up the literal
  attribute `secretscrypt: ` (and `save` to store under it); all three
  commands now stop with the usage block.
- feat: scrypt reads stdin redirected from a regular file (BEHAVIOUR CHANGE: `scrypt k encrypt < file` works) (T3)
  Only a pipe used to count as input; a regular file on stdin now does too.
  A pipe still wins over a filename argument, and stdin from `/dev/null`
  (cron) with no filename is still "No input given!".
- fix: scrypt asks the agent once per operation and tells an agent failure from a wrong key (BEHAVIOUR CHANGE: fewer agent prompts; different error line) (T11)
  v1 `encrypt`/`decrypt` used to probe the agent first and then ask it
  again inside the real call (`test`: three times); with an agent that
  confirms each use that meant two or three prompts. Each operation now
  asks once (`test`: twice, once per direction). When the agent cannot
  unlock the key — v1 or age — the error is "Does ssh-agent have the
  identity loaded?"; any other failure stays "Using the correct key?".
- fix: scrypt migrate preserves NUL bytes in binary files (BEHAVIOUR CHANGE: a binary v1 file is no longer corrupted; two v1 decrypts per file) (H3)
  The first `migrate` captured the v1 plaintext in a shell variable, which
  drops NUL bytes (bash prints "ignored null byte in input" when it does),
  and its read-back check compared two equally stripped copies. The
  plaintext now flows from the v1 decryption straight into the age
  encryption through a pipe, and the check compares SHA-256 digests of both
  files' decryptions. A file migrated with the earlier version that printed
  that warning must be restored from a copy and migrated again.
