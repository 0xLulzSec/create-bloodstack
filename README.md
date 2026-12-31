# create-bloodstack

A command-line scaffolding tool in **pure Blood Lang** that generates a
new application skeleton: package manifest, entry point, route table,
pages, environment example, tests, and a README for the new app.
No dependencies beyond the Blood standard library, and the generated
skeleton needs no downloads either — it checks, tests, and runs as
soon as it is created.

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

Everything in api, plus `config.blood` (environment configuration
with development defaults and port validation), `middleware.blood`
(request-line logging format, security headers, dispatch),
layout-based pages, and static assets in `public/`. The environment
example gains `DATABASE_URL` and `SESSION_SECRET` entries.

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
  created exactly one level below it.
- An existing non-empty target directory is never overwritten. An
  existing empty directory is accepted.
- `--dry-run` performs the same validation and planning, prints the
  full file list, and writes nothing.

## Generated app

```bash
cd my-app
blood test
blood run
```

Copy `.env.example` to `.env` and adjust the values for your
environment. Routes live in `routes.blood`; add a row there, then
handle it in `pages.blood` for HTML or `handlers.blood` for JSON.

## Development

```bash
blood check
blood test    # validation, parsing, plans, dry-run, temp-dir generation
blood run -- demo-app --template full --dry-run
```

The test suite generates all three templates into a temporary
directory and verifies every file, and separately proves that a dry
run leaves the target untouched. Invalid input and refused targets
print an error and exit nonzero. Requires Blood 0.0.28+. Blood is
pre-alpha; APIs may change with the language.

## License

MIT.
