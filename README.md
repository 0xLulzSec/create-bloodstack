# create-bloodstack

A command-line scaffolding tool in **pure Blood Lang** that generates a
new application skeleton: package manifest, entry point, route table,
pages, environment example, tests, and a README for the new app.
No dependencies beyond the Blood standard library, and the generated
skeleton needs no downloads either — it checks, tests, and runs as
soon as it is created.

## Install

No release tag exists yet for this package (local development version 0.1.0), so there is no pinned `blood pkg add github:…@vX.Y.Z` install to copy today. This is a program, not a library dependency: clone the repository and run it from that local checkout (vendor the checkout next to your project if you keep it alongside your app). Its manifest declares caps `[.Env, .Fs, .Random, .Stdio]` and no FFI
(`.Random` mints the full template's session secret).

Which published shape it gets is an owner decision still to be made;
the candidates, none of which exists yet:

- **Binary release** — prebuilt `create-bloodstack` executables per
  platform attached to a tagged release, downloaded and put on
  `PATH`, the way `create-*` scaffolders are usually distributed.
  Needs a release pipeline and per-platform artifacts.
- **`blood pkg` dependency** — `blood pkg add
  github:0xLulzSec/create-bloodstack@vX.Y.Z` like the Bloodstack
  libraries. That installs it as a dependency of another package,
  not as a command on `PATH`, and a fetched package's entry point
  needs its capabilities granted by the consumer, so this shape
  fits embedding the scaffolder more than running it.
- **Source only** — keep the clone-and-run / build-it-yourself flow
  and pin nothing. Zero pipeline, but every user needs a Blood
  toolchain and a checkout.

Until the owner picks one and a tag exists, this README deliberately
carries no version pin.

## Usage

```bash
blood run -- my-app
blood run -- my-app --template api
blood run -- my-app --template full --dir apps
blood run -- my-app --template full --dry-run
blood run -- --list-templates
```

Build a standalone binary with `blood build` and run it the same way:

```bash
create-bloodstack my-app --template api
create-bloodstack new my-app --dry-run
```

| Option | Meaning |
|---|---|
| `<name>` | app directory name: lowercase letters, digits, single hyphens, starting with a letter |
| `--template`, `-t` | `minimal` (default), `api`, or `full`; `--template=api` works too |
| `--dir <parent>` | create the app directory inside `<parent>` instead of the current directory |
| `--dry-run` | print every file that would be created and write nothing |
| `--list-templates` | list the templates with a one-line summary of each |
| `--help`, `--version` | usage text and version |
| `--` | end of options; the next argument is the app name |

Each valued option (`--template`/`-t`, `--dir`, space or `=` form,
including `-t=api`) may be given once: a duplicate is an error, not
silent last-one-wins, and a valued option never swallows the next
flag as its value (`--dir --dry-run` errors; use `--dir=<path>` for
a path starting with `-`). `--help`, `--version`, and
`--list-templates` validate the whole command line, so a bad option
errors whether it comes before or after them, and two different
action flags conflict. After `--`, flags are positional, so
`-- --help` is a rejected name, not a help request.

## Templates

### minimal

The smallest useful skeleton: `package.blood`, `main.blood`,
`routes.blood` (route table with lookup), `pages.blood` (HTML pages
as plain strings), `tests.blood`, `.env.example`, `.gitignore`, and a
README. The entry point prints the route table and the home page.

### api

Everything in minimal, plus `models.blood` (a sample record with JSON
encoding) and `handlers.blood` — pure functions from method and path
to a response covering `/`, `/about`, `/health`, and `/api/items`,
with a JSON 404 for everything else. Pure handlers test without a
server and mount behind any HTTP layer you add.

### full

Everything in api, plus `config.blood` (environment configuration:
defaults, then `.env` file parsing, then the process environment,
which wins; port validation; production validation),
`middleware.blood` (request-line logging format, security headers,
dispatch), layout-based pages, and static assets in `public/`. The
environment example gains `DATABASE_URL` and `SESSION_SECRET`
entries. The scaffolder also writes a real `.env` holding a fresh
random `SESSION_SECRET` (32 operating-system bytes, hex) — that
file is gitignored, created mode `0600`, and its value is never
printed. `.env.example` holds only a loud public placeholder, and
the generated app refuses to run in production with a placeholder,
short, or missing secret (and warns loudly in development).

`DATABASE_URL` in the generated `.env` / `.env.example` defaults
to a local sqlite file (`sqlite://./app.db`). That is a deliberate
starter decision, documented here rather than changed silently:
a fresh app runs with no database setup, and production
validation only refuses an *empty* `DATABASE_URL`, so flipping
`APP_ENV=production` keeps the local sqlite file unless the
operator sets a real `DATABASE_URL`. Local sqlite is not a
production recommendation (it does not survive ephemeral or
multi-instance deploys); tightening validation to refuse the
sqlite default in production is an owner decision that has not
been taken.

In every template the directory name becomes the app name
(`my-app`) and the package and namespace name (`my_app`) throughout
the generated files.

## Safety

- The app name must be a single directory name. Path-shaped input —
  separators, dot segments, absolute paths, leading dots or dashes —
  is rejected with a specific error before anything is written.
- Every generated file path comes from a fixed template table and is
  re-checked as a safe relative path before writing, so generated
  files always land inside the new app directory.
- The `--dir` parent is the directory you choose; the app is always
  created exactly one level below it. Every existing component of
  the parent chain must be a real directory: a symlinked ancestor
  (the parent itself, or any component above it, including one
  before a `..` segment) is refused rather than written through —
  pass the resolved path if the symlink is intentional. Missing
  components are created one by one and rolled back if the run
  then fails. A literal `--dir ~/apps` (quoted, so the shell did
  not expand it) is refused instead of creating a `~` directory.
- An existing non-empty target directory is never overwritten. An
  existing empty directory is accepted, but a symlinked target is
  refused outright — writing through it would land outside the
  parent you chose. A second run over a generated app therefore
  fails and leaves every file untouched.
- Names that cannot become a working app are reserved: Blood
  keywords that cannot name a namespace (`loop`, `break`,
  `continue`, `self`, `const`, …) and Windows device names (`con`,
  `prn`, `aux`, `nul`, `com0`–`com9`, `lpt0`–`lpt9`), which Blood
  rejects as package names.
- `--dir` may not resolve to the filesystem root, however spelled
  (`/`, `//`, `/.`, `/tmp/..`) or reached (`--dir .` while in
  `/`, `--dir ..` while in `/tmp`), and the writer itself
  refuses a target sitting directly in the root however spelled
  (`/app`, `//app`, `/./app`, `/tmp/../app`) or reached. Other
  relative parents such as `..` stay your explicit choice.
  `--dir` is capped at 4096 characters, each component at 255,
  and the parent must leave room for the staging sibling plus
  the longest generated file within 4095 characters; control,
  bidi, and invisible format characters in `--dir` are refused
  because the path is echoed in reports and errors.
- Directory modes never widen past `0755`, however permissive
  your umask: created parent components, the staging directory,
  and planned subdirectories are capped, so `umask 0` cannot
  leave a world-writable app directory around the mode-`0600`
  `.env`. Staging inherits a pre-existing empty target's mode
  with group/other write and special bits stripped and owner
  `rwx` guaranteed, so a private `0700` target stays `0700`
  and a `0777` one is capped to `0755`. An ancestor directory
  that is world-writable without the sticky bit — the working
  directory included — is refused, because anyone could swap
  staging or target entries inside it between checks; a sticky
  world-writable ancestor such as `/tmp` stays usable.
- Error messages sanitize echoed input, so a name or option
  carrying terminal escape sequences cannot inject them into your
  terminal.
- A creation parent in which no permission class carries
  both write and execute — a mode-`0555` or `0111` parent,
  `/proc`, `/sys`, or a disjoint mode such as `0120` (owner
  execute, group write), `0520`, or sticky `01102`, where
  creating an entry is impossible for every class — is
  refused in dry and real runs alike, judged at the deepest
  existing component of the parent chain as spelled and as
  folded through a missing component plus `..`
  (`--dir missing/../ro`, `--dir ro/sub/deep`), before
  anything is created. The refusal is by policy, so it
  applies even to a caller the kernel would have let write
  into a merely mode-read-only directory; a read-only
  ancestor above a writable deepest component stays allowed,
  since creation lands in the deepest component, not the
  ancestor.
- `--dry-run` performs the same validation and planning, prints the
  full file list, writes nothing, and draws no secret. A target
  that is a symlink, already occupied, or not a readable directory
  is refused in a dry run exactly as in a real run — including one
  landed on through a missing component plus `..`
  (`--dir missing/..`), as is a target whose staging candidates
  are all taken; a parent chain that does not exist yet is fine
  to preview. What a preview cannot prove from mode bits
  alone: a parent writable by someone else but not by you,
  a read-only mount or immutable directory still carrying
  write bits, and an extreme umask that strips the created
  directories' owner bits — those still fail the real run
  (rolled back) after a successful preview.
- The skeleton is written into an exclusively created staging
  sibling (`.<name>.create-bloodstack-staging`) and renamed onto
  the target only when complete, so the target only ever appears
  whole. A kill mid-write leaves at most that staging directory —
  never a partial target blocking a retry; the next run steps
  around a leftover staging directory (inspect and remove it
  yourself: a leftover from a kill after the `.env` write can
  hold a secret, so delete it or rotate the secret). Writes inside
  staging are exclusive-create, flushed to stable storage, and
  re-stat the staging directory and each file's parent chain
  before every file: a symlink or file planted at a planned path,
  before the run or raced in during it, fails the write instead of
  being followed or truncated. (Without a dirfd/openat API, an
  ancestor above the target swapped in the final instant before
  open or rename cannot be fully excluded; the re-stat narrows
  that window, the chain and target are checked, and rename onto
  a symlink or non-empty directory fails in the kernel.)
- The full template's secret is generated per scaffold, never
  printed, and lives only in the gitignored mode-`0600` `.env`.
- A partway write failure never strands that secret in a partial
  directory: every planned path is preflighted before the first
  write, `.env` is always written last whatever order the plan
  was handed in, a failed `.env` write removes its own partial
  file, and any later failure rolls back exactly the files and
  directories this run created (identity-checked against what
  the kernel reported at creation, removed in reverse order,
  directories only while still empty), including any `--dir`
  parent-chain components this run created. A file edited after
  this run created it — even rewritten at the same length with
  its modification time restored, which its status-change time
  betrays — is left in place rather than rolled back.
  Pre-existing user files and directories — including a planted
  file at a planned path and a pre-existing empty target — are
  never removed.
- The generated full app's production check fails closed on
  spelling variants (`Production`, `PRODUCTION`, `prod`), a
  byte-order mark before `APP_ENV` does not hide it, and weak
  secrets include uppercase placeholders and exact repetitions
  of a short unit, not only the lowercase placeholder.

## Generated app

```bash
cd my-app
blood test
blood run
```

For `full`, `.env` already exists with a generated secret; adjust
it in place and never commit it. For the other templates, copy
`.env.example` to `.env` and adjust the values. Routes live in
`routes.blood`; add a row there, then
handle it in `pages.blood` for HTML or `handlers.blood` for JSON.

## Development

```bash
blood check
blood test    # validation, parsing, plans, dry-run, temp-dir generation
bash ci-smoke.sh  # build the CLI, scaffold every template, check/test/run each app
blood run -- demo-app --template full --dry-run
```

The test suite generates all three templates into a temporary
directory and verifies every file, and separately proves that a dry
run leaves the target untouched. Invalid input and refused targets
print an error and exit nonzero. Requires Blood 0.0.28+. Blood is
pre-alpha; APIs may change with the language.

## License

MIT.
