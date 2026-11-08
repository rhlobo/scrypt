# scrypt

Small bash tools that encrypt data with a password only your ssh-agent can
unlock, built on `sshcrypt` and libsecret's `secret-tool`:

- `scrypt` keeps one [age](https://age-encryption.org) identity per key name
  in `~/.scrypt/<name>.agekey`, encrypted to your ssh-agent, and uses it to
  encrypt or decrypt whatever you pipe in or name as a file.
- `secretcrypt` stores, loads and clears scrypt-encrypted values in the
  libsecret keyring under a fixed attribute scheme.
- `sscrypt` passes its arguments straight to `secret-tool`, encrypting what
  `store` saves and decrypting what `lookup` returns.

## Install

The scripts source `lib.sh` from the directory they really live in, following
symlinks, and `secretcrypt`/`sscrypt` call `scrypt` from there too. Keep the
four files together and either put that directory on `PATH` or symlink the
scripts:

```bash
ln -s ~/dev/system/scrypt/scrypt ~/dev/system/scrypt/secretcrypt \
      ~/dev/system/scrypt/sscrypt ~/.local/bin/
```

Requirements: bash 4.4 or newer, `sshcrypt`, `age` (`age` and `age-keygen`),
an ssh-agent holding your key, `secret-tool` (libsecret) for `secretcrypt` and
`sscrypt`, and util-linux's `runuser` only when run as root. Works on Arch
and NixOS; nothing assumes `/bin/bash`.

## Files

| Path | Mode | Content |
|---|---|---|
| `~/.scrypt/` | 0700 | key directory |
| `~/.scrypt/<name>.agekey` | 0600 | age identity, encrypted to your ssh-agent |
| `~/.scrypt/<name>.agekey.pub` | 0644 | its recipient (public); `encrypt` uses only this and never touches the agent |
| `~/.scrypt/<name>.scryptkey` | 0600 | v1: 64-character random password, encrypted to your ssh-agent; used while no age key exists, and to read v1 ciphertexts |
| keyring | | `secretcrypt` entries: label and attribute `secretscrypt: <attr>`, value attribute `secretcrypt_value`, secret = ciphertext |

## Examples

```bash
scrypt mail setup                        # create ~/.scrypt/mail.agekey (+ .pub)
scrypt mail test                         # check the agent can use it
echo 'hunter2' | scrypt mail encrypt > pw.enc
scrypt mail decrypt pw.enc               # input from a file argument
scrypt mail decrypt < pw.enc             # NOT accepted: input must be a pipe or a file argument
scrypt mail migrate pw.enc other.enc     # create the age key if needed, re-encrypt v1 files in place

echo 'hunter2' | secretcrypt mail save imap      # store encrypted in the keyring
secretcrypt mail load imap                       # print the decrypted value
secretcrypt mail clear imap                      # remove it
secretcrypt mail load imap | secretcrypt mail save imap   # re-store a v1 value in the age format

echo 'tok' | sscrypt mail store --label=api service api   # any secret-tool store argv
sscrypt mail lookup service api
sscrypt mail search service api
sscrypt mail clear service api
```

Key names must be plain: letters, digits, `.`, `_` and `-`, starting with a
letter or digit, at most 127 bytes. Exit status: 0 on success, 1 when the operation failed (a
failed `decrypt`, `load` or `lookup` says so, and a failed encryption stores
nothing), 2 for a bad invocation (anything that prints the usage block).
`-h`/`--help` print the usage on stdout.

## Security model

- The per-name age identity is encrypted to your ssh-agent; decrypting needs
  both the key file and your agent, encrypting needs only the public
  recipient. Plaintext travels only through pipes; the keyring only ever
  holds ciphertext.
- With an age key no secret is ever in a process's argv or environment:
  `encrypt` uses the recipient, `decrypt` hands the identity to `age -d -i`
  on a file descriptor. Nothing is readable through `/proc/<pid>/cmdline`.
- v1 keys (`<name>.scryptkey`) and v1 ciphertexts still go through
  `sshcrypt encrypt|decrypt -p <password>`, which puts the password in that
  process's argv for the few milliseconds the call runs, readable by any
  local user through `/proc`. Run `scrypt <name> migrate` to create the age
  key — from then on everything new is clean — and pass it the v1 files to
  re-encrypt; keyring values are re-stored on their next `save`/`store`.
  (`hidepid` on `/proc` was considered and not adopted.)
- These tools are meant to run as you, with no sudo needed. The user and home
  come from `_USER`/`_HOME` if set, else `SUDO_USER`, `DOAS_USER`, `logname` or
  `id -un`, with the home from the passwd database. If they do run as root,
  every call that talks to the ssh-agent runs as that user through `runuser`
  — the user's agent, the user's keys, never root's — and new key files are
  handed to that user. The agent socket must survive the privilege change:
  with sudo, `Defaults env_keep += "SSH_AUTH_SOCK"`; with doas,
  `permit setenv { SSH_AUTH_SOCK } <user> as root`.
- Do not add a `NOPASSWD` (sudo) or `nopass` (doas) rule for these scripts.
  The key name, the input and the environment (`_USER`, `_HOME`) are under
  the caller's control, and the scripts are not written to be a privilege
  boundary.

## Tests

```bash
bin/test.sh
```

This runs `bash -n`, `shellcheck` and the bats suite in `tests/`. The suite
replaces `sshcrypt`, `secret-tool` and the other system tools with logging
stubs on `PATH` and uses a temporary `HOME`; it never touches a real key,
agent or keyring, and refuses to run as root. When the dcrypt repo is checked
out next door, `tests/lib_sync.bats` checks that both copies of `lib.sh` are
identical. Needs bats-core and shellcheck.

See `CHANGELOG.md` for behaviour changes.
