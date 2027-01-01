# Changelog

All notable changes to this package are documented in this file.
The format follows Keep a Changelog, and versions follow semantic versioning.

## [Unreleased]

## [0.2.0] - 2027-01-01

### Added

- Real distribution shape, eliminating the "program, not a
  library; no published form" limit: `scripts/package-release.sh`
  builds a deterministic, checksum-pinned release tarball
  (tracked files only, dirty-tree and stale-`SHA256SUMS` refusal,
  standalone binary by default, `--source-only` opt-out),
  `install.sh` installs it fail-closed (pinned SHA-256 required,
  traversal/absolute/link/device/setuid entries refused, complete
  internal `SHA256SUMS` verification, version identity check,
  atomic publish, no overwrite, symlinked prefix refused), and
  `bin/create-bloodstack` is the installed launcher.
  `dist/test_distribution.py` attacks the installer with crafted
  tarballs and proves the installed launcher scaffolds into the
  caller's directory, hostile `--dir` included.
- The full template serves real HTTP via `std.sys.Net`
  (`server.blood`, 127.0.0.1, no TLS, exact static allowlist),
  applies its security headers to every response, sanitizes
  request logging, and escapes DEL/U+2028/U+2029/`<>&` in JSON.
- The suggested `cd` line is shell-quoted, so a hostile `--dir`
  stays one literal argument when copy-pasted; `as`/`in`/`is`
  join the reserved names fail-closed.

### Changed

- Integrated main v0.1.2 (Blood 0.0.29, shipped-gate scaffold
  hardening, 62 tests) with the hardening branch instead of
  letting the branch snapshot overwrite it (ERR-20270101-002);
  CI pins checkout by SHA on ubuntu-24.04 with the checksum-
  verified Blood 0.0.29 installer and runs check, test, smoke,
  and the distribution tests.


## [0.1.2] - 2027-01-01

### Changed

- Workspace toolchain pin moved from Blood 0.0.28 to Blood 0.0.29; package patch version bumped for the 0.0.29 retest. SHA256SUMS regenerated (workflow file excluded; it is landed separately).

## [0.1.1] - 2027-01-01

### Added

- NOTICE file with copyright and license attribution, added after the v0.1.0 tag; patch release so the tagged tree carries it.


## [0.1.0] - 2026-12-31

### Fixed

- Round 10 dry-run/disjoint-mode residual: a creation parent
  in which no permission class carries both write and
  execute (`0120` owner-execute/group-write, `0520`, sticky
  `01102`, `0200`, `0210`) is refused in dry and real runs
  alike, judged at the deepest existing component as spelled
  and as folded through a missing component plus `..`.
  Creating an entry needs write and execute in the caller's
  own class, so such a parent cannot hold the staging
  sibling or the next missing component for anyone; the
  round 9 write-bit check let it through because a caller
  whose class holds execute inspects the target fine, so the
  preview promised a scaffold the real run then failed to
  create. A parent some class can create in but the caller
  cannot, a read-only mount still carrying write bits, and
  an extreme umask remain a documented preview limit.

- Round 9 dry-run/read-only-parent residual: a creation
  parent carrying no write bit for anyone (a mode-`0555` or
  `0111` parent, `/proc`, `/sys`) is refused in dry and real
  runs alike, judged at the deepest existing component of
  the parent chain as spelled and as folded through a
  missing component plus `..` (`missing/../ro`,
  `ro/sub/deep`), before anything is created. The preview
  previously promised a scaffold there and the real run
  failed partway; the refusal is by policy, so it also
  applies to a caller the kernel would have let write into
  a merely mode-read-only directory. A read-only ancestor
  above a writable deepest component stays allowed. A
  parent writable by someone else but not the caller, a
  read-only mount still carrying write bits, and an extreme
  umask cannot be told from mode bits alone and remain a
  documented preview limit.

- Round 8 dry-run/path residuals: a dry run now folds the
  target and every staging candidate through a missing
  component plus `..` (`--dir missing/..`), so an occupied or
  symlinked landing spot and exhausted staging refuse the
  preview exactly as a real run refuses them, instead of
  reading absent through the missing component. A `--dir`
  component longer than 255 characters is refused in both
  modes (hidden behind a missing prefix it previewed success
  and failed the real run), and a parent so deep that the
  staging sibling plus the longest planned file would exceed
  4095 characters is refused up front in both modes and in
  the writer. Invisible Unicode format controls beyond the
  round 7 bidi/C1 list are refused in `--dir` (zero-width
  space, word joiner, soft hyphen, line/paragraph separators,
  deprecated format controls, interlinear annotation, tag
  characters, and the remaining format marks), since the path
  is echoed raw; joiners and variation selectors stay allowed.

- Round 7 dry-run residuals: a dry run refuses a symlinked or
  non-directory parent landed on through a missing component
  plus `..`, refuses when every staging candidate is taken,
  and refuses bidi/C1 formatting controls in `--dir`.

- Round 6 staging/ancestor/mode residuals: created parent
  components, staging, and planned subdirectories are capped
  at mode `0755`, so a umask of 0 no longer leaves a
  world-writable app directory around the mode-`0600` `.env`
  (anyone could have replaced it). Staging now inherits a
  pre-existing empty target's mode with group/other write and
  special bits stripped and owner `rwx` guaranteed — a private
  `0700` target stays `0700` instead of widening to the umask
  default, and a `0777` target is capped to `0755` — closing
  the round 5 known residual. A world-writable ancestor
  without the sticky bit (the working directory and the root
  included) is refused in real and dry runs, since anyone
  could swap staging/target entries inside it; sticky
  world-writable ancestors such as `/tmp` stay usable. The
  root guard is now physical: a relative parent landing on
  the filesystem root through the working directory (`--dir .`
  in `/`, `--dir ..` in `/tmp`) and a writer target reached
  the same way are refused like root spellings. Recorded
  identity includes mode (a chmodded staging, ancestor, or
  pre-existing target refuses) and file status-change time (a
  rollback candidate edited at the same length with its mtime
  restored is kept). The `.env` mode is verified after writing
  — no group/other bits — so a filesystem that ignores the
  creation mode fails closed instead of stranding a readable
  secret.

- Round 5 staging/ancestor residuals: the writer now refuses an
  absolute target sitting directly in the filesystem root in
  every spelling (`/app`, `//app`, `/./app`, `/tmp/../app`) —
  `parent_of("/app")` previously returned the working directory,
  so the staging directory was claimed in the cwd and renamed
  onto a root-level target. `--dry-run` now refuses a symlinked,
  occupied, or non-directory target exactly as a real run does
  (it previously previewed all three as would-create). `--dir`,
  the writer target, and planned paths are capped at 4096
  characters (planned segments at 255), so an overlong parent
  cannot flood the terminal through the plan or an error.
  Rollback/verify file identity now includes modification time:
  a file edited after creation at the same length is left in
  place instead of removed. The staging directory, created
  subdirectories, parent-chain ancestors, and a pre-existing
  empty target are rechecked by identity (not just kind) before
  every write and before the rename, a target that appears
  during the write refuses the rename, and staging directory
  entries are synced before the rename. (The rename then did
  not preserve a pre-existing empty target's mode; round 6
  above closes that residual.)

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

### Known limitations

- A program, not a library dependency, and no distribution shape
  (binary release vs `blood pkg`) exists yet: run it from a local
  checkout with a Blood toolchain.
- Dry-run preview cannot tell from mode bits alone whether a parent
  writable by someone else is writable by the caller, whether a
  read-only mount still carries write bits, or whether an extreme
  umask will block creation; those remain documented preview limits.

Tested with Blood toolchain 0.0.28.
