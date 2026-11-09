# scrypt

Three small bash tools that encrypt data with a key only your ssh-agent can
unlock, and keep such data in the libsecret keyring.

| Tool | Job |
|---|---|
| `scrypt` | one [age](https://age-encryption.org) identity per key name in `~/.scrypt/<name>.agekey`, encrypted to your ssh-agent; encrypts and decrypts whatever you pipe in or name as a file |
| `secretcrypt` | `save`, `load` and `clear` scrypt-encrypted values in the keyring under a fixed attribute scheme |
| `sscrypt` | `secret-tool` with transparent encryption: its own argv goes straight through, `store` encrypts the input, `lookup` decrypts the result |

Encrypting needs only the public half of the key and never asks the agent.
Decrypting asks the agent once. The keyring, files and pipes only ever carry
ciphertext.

Contents: [Install](#install) · [Files](#files) · [Commands](#commands) ·
[Workflows](#workflows) · [Exit status and output](#exit-status-and-output) ·
[Security model](#security-model) · [Troubleshooting](#troubleshooting) ·
[Development](#development)

## Install

The scripts source `lib.sh` from the directory they really live in, following
symlinks, and `secretcrypt`/`sscrypt` call `scrypt` from there too. Keep the
four files together and either put that directory on `PATH` or symlink the
scripts:

```bash
ln -s ~/dev/system/scrypt/scrypt ~/dev/system/scrypt/secretcrypt \
      ~/dev/system/scrypt/sscrypt ~/.local/bin/
```

Requirements:

| Needed by | Package / tool |
|---|---|
| all | bash 4.4+, coreutils, grep, sed; `sshcrypt`; an ssh-agent holding your key |
| `scrypt setup`, `migrate`, every age key | `age` and `age-keygen` |
| `secretcrypt`, `sscrypt` | `secret-tool` (libsecret) and a running keyring daemon |
| any of them run as root | util-linux `runuser` |

Each command checks the tools it needs up front and stops with
`ERROR: <tool> not found in PATH.` (exit 1). `--help` never needs a tool. v1
key files and v1 ciphertexts work without `age`. Works on Arch and NixOS;
nothing assumes `/bin/bash`.

## Files

| Path | Mode | Content |
|---|---|---|
| `~/.scrypt/` | 0700 | key directory |
| `~/.scrypt/<name>.agekey` | 0600 | age identity, encrypted to your ssh-agent |
| `~/.scrypt/<name>.agekey.pub` | 0644 | its recipient (public); `encrypt` uses only this and never touches the agent |
| `~/.scrypt/<name>.scryptkey` | 0600 | v1: 64-character random password, encrypted to your ssh-agent; used while no age key exists, and to read v1 ciphertexts |
| keyring | | `secretcrypt` entries: label and attribute `secretscrypt: <attr>`, value attribute `secretcrypt_value`, secret = ciphertext |

Ciphertext formats: age output is ASCII-armored (first line
`-----BEGIN AGE ENCRYPTED FILE-----`); v1 output is `sshcrypt`'s base64. Every
reader tells them apart per input, so a name can hold both kinds while it is
being migrated.

The files belong to the invoking user even under `sudo`/`doas`: the scripts
resolve the user from `SUDO_USER`, `DOAS_USER` or `logname`, and the home from
the passwd database, never from `$HOME`. `_USER` and `_HOME` in the
environment override both (the directory must exist).

Key names must be plain: letters, digits, `.`, `_` and `-`, starting with a
letter or digit, at most 127 bytes.

## Commands

### scrypt

```
scrypt <name> setup                  create ~/.scrypt/<name>.agekey (+ .pub); keeps an existing key, v1 included
scrypt <name> test                   encrypt and decrypt a random value; "Keyfile is ok!"
scrypt <name> encrypt [file]         ciphertext on stdout; input from a pipe, a file redirected to stdin, or [file]
scrypt <name> decrypt [file]         plaintext on stdout; same input rules; the key is picked from the input's format
scrypt <name> migrate [file...]      create the age key if missing, re-encrypt the named v1 files in place
scrypt -h|--help
```

Input precedence: a pipe or regular file on stdin wins over `[file]`; stdin
from `/dev/null` (cron) with no `[file]` is an error, not empty input.
Plaintext may be binary; bytes pass through unchanged, trailing newlines
included.

### secretcrypt

```
echo 'value' | secretcrypt <name> save <attr>     store encrypted (reads the value from stdin)
secretcrypt <name> load <attr>                    print the decrypted value
secretcrypt <name> clear <attr>                   remove it
```

Commands are case-insensitive. `<attr>` is required. Entries are stored with
`secret-tool store --label="secretscrypt: <attr>" "secretscrypt: <attr>" secretcrypt_value`,
so they are visible to any libsecret client (Seahorse, `secret-tool search`)
as ciphertext.

### sscrypt

```
echo 'value' | sscrypt <name> store <secret-tool store args...>
sscrypt <name> lookup <attribute value...>
sscrypt <name> clear  <attribute value...>
sscrypt <name> search <attribute value...>
```

Everything after the command is `secret-tool`'s own argv; see `man secret-tool`.
Only `store` and `lookup` touch the data; `clear` and `search` pass through.

## Workflows

### First key

```bash
scrypt mail setup                    # one agent prompt, to wrap the new identity
scrypt mail test                     # "Keyfile is ok!"
```

### Encrypt files and pipes

```bash
echo 'hunter2' | scrypt mail encrypt > pw.enc
scrypt mail encrypt notes.txt > notes.enc
scrypt mail decrypt pw.enc
scrypt mail decrypt < notes.enc
```

### Secrets in the keyring

```bash
echo 'hunter2' | secretcrypt mail save imap       # no agent prompt: encryption uses the public key
secretcrypt mail load imap                        # one agent prompt
secretcrypt mail clear imap

echo 'tok' | sscrypt mail store --label=api service api
sscrypt mail lookup service api
sscrypt mail search service api
sscrypt mail clear service api
```

A typical use is a mail client or script that runs
`secretcrypt mail load imap` for its password: the keyring holds ciphertext,
and reading it needs your SSH key in the agent.

### Migrate a name from v1 to age

Names created before the age format have `<name>.scryptkey` and v1
ciphertexts. The v1 scheme passes the key's password on a command line for a
moment on every use (see [Security model](#security-model)); migrating ends
that.

```bash
cp -a ~/.scrypt ~/.scrypt.bak        # ciphertext only
scrypt mail migrate                  # creates mail.agekey beside mail.scryptkey; from now on encrypt writes age
scrypt mail migrate pw.enc notes.enc # re-encrypts files in place (safe: decrypt → encrypt to .new → compare digests → move)
secretcrypt mail load imap | secretcrypt mail save imap          # keyring values: re-store each one
sscrypt mail lookup service api | sscrypt mail store --label=api service api
secretcrypt mail load imap           # reads back
```

The keyring cannot be enumerated by the scripts, so values migrate as you
re-store them; `secret-tool search --all` lists what is there. Keep
`<name>.scryptkey` until no v1 ciphertext is left, then delete it yourself.
If you delete it too early, `decrypt` says exactly that
(`v1 ciphertext, but … is missing (removed too early?)`): restore it from the
backup. A name that still has only a v1 key keeps producing v1 ciphertext
until you run `migrate` for it.

### Replace the SSH key in your agent

Each `.agekey` is readable only through the SSH key it was encrypted to.
Before retiring that key, re-wrap with both keys loaded, then test with the
new one alone:

```bash
cd ~/.scrypt
sshcrypt agent-decrypt < mail.agekey | sshcrypt agent-encrypt > mail.agekey.new   # check which key sshcrypt picks
mv mail.agekey mail.agekey.old && mv mail.agekey.new mail.agekey
scrypt mail test
```

Losing the SSH key without this loses every secret under that name. Back up
the SSH key, not just `~/.scrypt`.

## Exit status and output

| Status | Meaning |
|---|---|
| 0 | success |
| 1 | the operation failed (a failed `decrypt`, `load` or `lookup` says so and prints nothing on stdout; a failed encryption stores nothing), or a required tool is missing |
| 2 | bad invocation: anything that prints the usage block (missing name or attribute, unknown command) |

`-h`/`--help` print the usage on stdout and exit 0. Data goes to stdout only;
`ERROR:` and progress lines go to stderr, so `$(…)` and pipes see clean
values. When `scrypt` fails inside `secretcrypt`/`sscrypt`, its own reason is
printed before `Lookup FAILED...`.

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
- Each operation asks the agent exactly once (`test`: once per direction).
  An agent that cannot unlock the key is reported as
  `Does ssh-agent have the identity loaded?`; any other failure as
  `Using the correct key?`.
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
- Names are whitelisted (`^[A-Za-z0-9][A-Za-z0-9._-]*$`, C locale, ≤ 127
  bytes) before they become a path; no user input is ever evaluated as shell.

## Troubleshooting

| Symptom | Cause | What to do |
|---|---|---|
| `Could not encrypt/decrypt... Does ssh-agent have the identity loaded?` | the agent has no key, or not the key this `.agekey`/`.scryptkey` was wrapped with | `ssh-add`; `ssh-add -l`; see "Replace the SSH key" |
| `Could not encrypt/decrypt... Using the correct key?` | the input was encrypted under another name, or is not ciphertext at all | check the name; `scrypt <name> test` |
| `age ciphertext, but ~/.scrypt/<name>.agekey is missing.` | the value was made on a machine that has the age key, this one does not | copy `<name>.agekey` and `.pub` over (they are useless without your SSH key) |
| `v1 ciphertext, but ~/.scrypt/<name>.scryptkey is missing (removed too early?).` | the v1 key was deleted while v1 values remained | restore it from backup, re-store the value, delete again |
| `Keyfile not found for '<name>'.` | neither `<name>.agekey` nor `<name>.scryptkey` exists | `scrypt <name> setup` |
| `No input given!` | nothing piped, no file redirected, no filename | pipe it, `< file`, or pass the filename |
| `Lookup FAILED... bad lookup params?` with nothing before it | `secret-tool` found no entry for those attributes | `secret-tool search --all <attr> <value>`; the keyring may be locked |
| `age not found in PATH.` | an age key or age ciphertext with `age` not installed | install `age` |
| `line …: ignored null byte in input` from an old `scrypt migrate` | a binary file migrated with the first version of `migrate`, which dropped NUL bytes | restore that file from backup and run the current `migrate` (fixed; see CHANGELOG) |

## Development

```bash
bin/test.sh
```

This runs `bash -n`, `shellcheck` (scripts, `lib.sh`, the test helpers and
the stub) and the bats suite in `tests/`. The suite replaces `sshcrypt`,
`secret-tool`, `age` and the other system tools with logging stubs on `PATH`
and uses a temporary home; it never touches a real key, agent or keyring, and
refuses to run as root. When the dcrypt repo is checked out next door,
`tests/lib_sync.bats` checks that both copies of `lib.sh` are identical. Needs
bats-core and shellcheck.

Layout: `scrypt`, `secretcrypt`, `sscrypt` (one `main` each, functions above
it), `lib.sh` (shared helpers: user/home resolution, messages, `usage`,
`require_cmd`, name validation, `run_as_user`, `age_armored`), `tests/`
(`*.bats`, `helpers.bash`, `stubs/`). Every behaviour change carries
`BEHAVIOUR CHANGE:` in its commit subject and a paragraph in `CHANGELOG.md`;
a static test enforces that.
