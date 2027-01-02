# Security Policy

`create-bloodstack` (`create_bloodstack`) — Command-line scaffolding tool in pure Blood that generates a new application skeleton from minimal, api, or full templates.

This package follows the
[Bloodstack umbrella security policy](https://github.com/0xLulzSec/bloodstack/blob/main/SECURITY.md).
Where this file is stricter, this file wins for this package.

Blood is early pre-alpha, and this package inherits that reality.
This is a program, not a library: it writes files where the
operator tells it to. The full template's `SESSION_SECRET` is
minted from 32 operating-system random bytes (`std.sys.Random`),
written only to a gitignored `.env` created mode `0600`, and never
printed. Nothing here is audited or certified, and a generated
skeleton is a starting point, not a security audit of the app you
build on it.
Do not treat a green test or lint result from this package as a
security audit of your own code.

## Reporting a vulnerability

**Do not open a public issue for a security vulnerability.**

Report it privately through GitHub private vulnerability reporting
for this repository:
<https://github.com/0xLulzSec/create-bloodstack/security/advisories/new>
or by email to <anonymous@rebirth666.com>.

A useful report includes:

- the package name and exact version, and the Blood toolchain version
  (`blood --version`);
- the affected component and the security property that fails;
- a minimal reproduction: code, configuration, and steps;
- the impact you observed, and the conditions needed to trigger it.

Please do not include real credentials, tokens, or private data from
third parties. Redact secrets and use synthetic values.

## Responsible disclosure

- Coordinated-disclosure window: **90 days** from the private report,
  or until a fix is released, whichever comes first. If a fix needs
  longer, maintainers will say so in the private thread and agree a
  new date with the reporter.
- Do not access, modify, or exfiltrate data that is not yours while
  testing. Test against your own installation and your own data.
- Do not run denial-of-service tests against infrastructure you do
  not own.
- Good-faith reporters are credited in the advisory and changelog,
  unless they ask not to be named.
- There is currently **no paid bug-bounty program**.

## What to expect from maintainers

Targets for an independently maintained project, not an SLA:

| Step | Target |
|---|---|
| Acknowledge a private report | within 7 days |
| Confirm or dispute the issue, with reasoning | within 14 days |
| Fix released, or a dated plan shared with the reporter | within 90 days |
| Public advisory with the fix | together with the fixed release |

## Supported versions

| Scope | Supported |
|---|---|
| This package | The **latest released version**, on the Blood toolchain version stated in its release notes. |
| Older releases | **Not supported.** Security fixes land in a new release; upgrade to the latest. |
| Unreleased branches and forks | Not supported. |
| Before the first tag | Only the current `main`; no version is labeled shipped. |
| Blood itself | Upstream — report toolchain vulnerabilities to the Blood project. |

## Declared surface

- Capabilities (`caps`): `[.Env, .Fs, .Random, .Stdio]` in the
  manifest, entry point `create_bloodstack.main`; no `.Net`
- FFI / native bridges: none
- Dependencies: none (`deps: []`); the generated skeleton needs no
  downloads either
- External services / data leaving the machine: none — the tool
  makes no network calls; it reads its arguments and environment
  and writes the new app directory

The app name must be a single directory name, generated paths come
from a fixed template table and are re-checked as safe relative
paths, symlinked target/parent components are refused, and an
existing non-empty target is never overwritten (see the README
Safety section for the full list and its stated residuals). If a
run is killed after the `.env` write, the leftover staging
directory can hold the generated secret: delete it or rotate the
secret, and never commit a generated `.env`.

Anything beyond this declared surface is a defect; report it as above.

## Scope

In scope: this package's code and its published release artifacts.
Out of scope: the Blood toolchain itself (report upstream),
third-party services this package merely connects to, and
vulnerabilities that require an attacker to already control the
machine, the deployment environment, or the application's own
secrets. When in doubt, report privately and let maintainers triage.
