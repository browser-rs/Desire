# Desire CLI Guide

This guide ships inside the installed `Desire.app` bundle next to the `desire`
helper. It always matches the version that installed it. Run
`desire version --json` for the exact app version, build, and bundle id.

## Install

- In Desire: Settings → General → Command Line → Install…
- The installer creates a symlink at `~/.local/bin/desire` pointing at this
  app's bundled helper. It never changes your `PATH`.
- Use `desire install-cli [--dir ~/bin] [--force] [--json]` for scripts.

## Local commands (no socket, no token, no page reading)

```sh
desire open <url|path>       # open a URL or existing local file in Desire
desire search <query...>     # open Desire search with the query
desire internal <page>       # open an allowlisted built-in desire:// page
desire version [--json]      # CLI/app version and build metadata
desire skill [--json]        # print this guide (raw bytes) or JSON metadata
desire help [--json]         # human usage or read-only command schema
desire install-cli [--dir <dir>] [--force] [--json]
```

## Optional local control (explicit opt-in)

Local control is **off by default**. Enable it in Settings → General →
Command Line. That creates a 0600 token under the app data directory and a
0600 Unix socket under `/tmp/desire-cli-<uid>/`.

```sh
desire status [--json]       # local control state (works when disabled)
desire tabs [--json]         # list windows/tabs (control enabled)
desire navigate <url|path> [--tab <uuid>] [--window <session-key>] [--json]
```

The control socket only exposes status, tab listing, and navigation. It does
not expose page text, cookies, files, JavaScript evaluation, agent actions, or
raw automation bridge endpoints. Rotate the token or disable control in
Settings to revoke access.

## Global options and exit codes

```text
--json              Print one JSON object (errors on stdout for JSON mode)
--data-dir <path>   Use an isolated Desire data directory
--help, --version
```

Exit codes: `0` ok · `1` failed · `2` usage · `3` app unreachable ·
`4` control disabled/unauthorized · `5` target conflict.

## Boundaries

- `help` and `skill` never read page content, execute JavaScript, write files,
  open TCP connections, or enable local control.
- `skill --json` returns the guide text and its SHA-256 together with the
  version/build read from the companion app bundle.
- If a command is missing, the installed helper is older than the app's guide;
  reinstall/update Desire and run `desire --help` again.
