# Changelog

Every behaviour change is listed here under its commit subject.

## Unreleased

- refactor: shared lib.sh, env-bash shebang, resolve_user_home, validate_name (BEHAVIOUR CHANGE: _USER/_HOME inherited from env; names whitelisted)
  The user and home now come from `_USER`/`_HOME` if set, else `SUDO_USER`,
  `DOAS_USER`, `logname` or `id -un`, with the home from the passwd database
  (no eval). An unknown user is an error. Key names must match
  `^[A-Za-z0-9][A-Za-z0-9._-]*$`. `-h`/`--help` print usage and exit 0.
  Usage blocks and parse errors go to stderr.
