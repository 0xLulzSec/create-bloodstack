# Changelog

All notable changes to this package are documented in this file.
The format follows Keep a Changelog, and versions follow semantic versioning.

## [Unreleased]

### Added

- Rumi Batch4 CREATE01: the `full` template is now a running
  server, not pure handlers with empty deps and no HTTP layer.
  Generated `server.blood` serves HTTP/1.1 over `std.sys.Net`
  (hence `deps: []` stays honest — no download needed — while
  caps gain `.Net`): `blood run` binds 127.0.0.1 at the
  configured `PORT` and answers `/`, `/about`, `/health`,
  `/api/items`, and the static assets through `dispatch()`, so
  the security headers are actually sent. Request parsing is
  fail-closed (exact request line, percent-decoding rejects bad
  escapes, decoded controls, and invalid UTF-8 with 400; other
  methods get 405; static files are an exact allowlist, so no
  user-controlled path reaches the filesystem). Honest limits
  are documented in the README and generated app: localhost
  only, sequential, `Connection: close`, 16 KiB request-head
  cap, GET/HEAD only, no TLS. `ci-smoke.sh` now starts the
  generated full app and curls it instead of expecting it to
  exit.

### Fixed

- Rumi Batch4 json_escape P2: generated `json_escape` now also
  escapes DEL (`\u007f`) and the U+2028/U+2029 line/paragraph
  separators (`\u2028`/`\u2029`), so its output is safe in
  terminals, logs, and script-embedded JSON, on top of the
  existing quote, backslash, `\n`/`\r`/`\t`, and `<0x20`
  control escapes. (A lone surrogate cannot occur in a valid
  UTF-8 `str`.) Generated api/full tests pin all of these.

- Audit 2026-12-31 follow-up (tickets CREATE-BLOODSTACK-01..06):
  the suggested `cd` next-step line is now shell-quoted, so a
  `--dir` containing spaces, `$()`, backticks, or quotes cannot
  become shell syntax when copy-pasted; `as`/`in`/`is` join the
  reserved app names; generated api/full responses carry the
  default security headers in a new `Response.headers` field
  (applied by the constructors and guaranteed by `dispatch()`,
  not merely defined); generated request log lines and the
  printed app name/env are sanitized against CRLF/ESC log and
  terminal injection; generated tests pin the exact reflected
  `<script>alert(1)</script>` 404 trigger and JSON control
  escapes (`\u0008`, `\u000c`, `\u001f`).

- Audit 2026-12-31: generated pages escape the reflected 404 path
  and the full template's layout `<title>` (`html_escape`), closing
  reflected XSS in scaffolded apps; the filesystem-root guard
  refuses every root spelling (`//`, `///`, `/.`, `/tmp/..`, ...)
  for both `--dir` and the writer target.

- Ancestor/parent-chain and kill residuals: every existing
  component of the `--dir` chain must now be a real directory —
  a symlinked ancestor (parent itself, mid-chain, or before a
  `..` segment) is refused instead of written through, in
  dry-run too; missing components are created one by one
  exclusively and rolled back on failure instead of
  `make_dir_all` stranding them. The skeleton is written into
  an exclusively created staging sibling
  (`.<name>.create-bloodstack-staging`) and renamed onto the
  target only when complete, so a kill mid-write leaves no
  partial target (at most the staging directory, which the next
  run steps around without reusing or deleting it) and a retry
  succeeds; files are flushed to stable storage before they
  count as written. The writer itself now refuses unsafe planned
  paths and symlinked ancestors, creates deep planned parent
  chains component by component, and a literal `--dir ~/...`
  is refused instead of creating a `~` directory.
- The generated full template's production check fails closed on
  `APP_ENV` spelling variants (`Production`, `PRODUCTION`,
  `prod`), a UTF-8 byte-order mark no longer swallows the first
  `.env` key, `export<TAB>` is parsed, and weak secrets now
  include uppercase placeholders, low-distinct-character values,
  and exact repetitions of a short unit.
- A partway write failure no longer leaves a partial directory
  (or, when the `.env` write itself failed, a truncated secret):
  planned paths are preflighted before the first write, the
  secret-bearing `.env` is always written last regardless of
  plan order, and a failure rolls back exactly the files and
  directories this run created — identity-checked, reverse
  order, directories only while empty — without ever removing
  pre-existing user files or directories. Exclusive-create
  writes are unchanged.

- Argument parsing is deterministic in any order: duplicate valued
  options (`--template`/`-t`, `--dir`) are errors instead of silent
  last-one-wins, `--` ends option parsing, `-t=<name>` works, a
  valued option never swallows the next flag as its value
  (`--dir --dry-run` no longer creates a directory named
  `--dry-run`), the optional `new` word is only first and once, and
  `--help`/`--version`/`--list-templates` validate the whole line
  instead of short-circuiting past later errors.
- TOCTOU hardening: the target and each file's parent directory are
  re-statted before every write, directories are created
  exclusively and must be real directories (not symlinks), and
  files are written exclusive-create, so a planted or raced-in
  symlink/file at a planned path fails instead of being followed
  or truncated. An ancestor above the target swapped in the final
  instant before open remains a documented residual without a
  dirfd/openat API.
- The full template no longer ships only a placeholder secret: a
  fresh random `SESSION_SECRET` (32 OS bytes, hex, via the new
  `.Random` cap) is generated into a gitignored mode-`0600` `.env`
  and never printed; `.env.example` keeps a loud placeholder
  warning. Generated `config.blood` now parses `.env` text
  (comments, `export`, quotes, duplicates), overlays the process
  environment, reads `DATABASE_URL`/`SESSION_SECRET`, and refuses
  production runs with a weak/placeholder/missing secret or empty
  database URL, warning loudly in development.

- Generated skeletons now pass `blood check` and `blood test`:
  the route lookup clones the matched route instead of returning a
  borrowed view, which the checker rejected in all three templates.
- A symlinked target directory is refused instead of being written
  through into wherever it points; planned file paths already
  occupied by anything (a planted symlink included) are never
  written over.
- `--dir` spellings that resolve to the filesystem root (`//`,
  `/.`, `/tmp/..`) are refused like `/` already was.
- Reserved names now include the Blood keywords `loop`, `break`,
  `continue`, `self`, and `const`, plus the Windows device names
  (`con`, `prn`, `aux`, `nul`, `com0`–`com9`, `lpt0`–`lpt9`):
  scaffolding any of them generated an app that did not check.
- Error messages sanitize echoed names and options, so terminal
  escape sequences in the input cannot inject into the terminal.
- Generated pages escape the reflected path in the not-found page
  (and the layout title), and the generated JSON escaper covers
  every control character without breaking UTF-8 text.

### Added

- `ci-smoke.sh`: builds the CLI, scaffolds all three templates into
  a temp directory, proves each generated app checks, tests, and
  runs, and pins the negative cases (traversal, reserved and
  device names, root `--dir`, occupied and symlinked targets,
  dry-run writing nothing).

### Notes

- Install shape is an open owner decision (binary release vs
  `blood pkg` dependency vs source only; see the README Install
  section). Nothing is published or pinned yet.
- Production `DATABASE_URL` default is a deliberate, documented
  decision, unchanged in this round: the generated `.env` /
  `.env.example` default to a local sqlite file and production
  validation only refuses an empty URL, so `APP_ENV=production`
  keeps sqlite unless the operator sets a real `DATABASE_URL`.
  Refusing the sqlite default in production would be a behavior
  change for the owner to decide, not a silent fix.

## [0.1.0] - 2026-12-31

### Added

- CLI scaffolding that generates a new application skeleton in pure
  Blood: package manifest, entry point, routes, pages, environment
  example, tests, and README.
- Three templates: `minimal`, `api` (model and JSON handlers), and
  `full` (config, middleware, layout pages, static assets).
- App-name validation with a path-traversal guard, safe relative
  paths for every generated file, and refusal to overwrite a
  non-empty target directory.
- `--dry-run` planning that prints the full file list and writes
  nothing, plus `--dir`, `--list-templates`, `--help`, and
  `--version`.

Tested with Blood toolchain 0.0.28.
