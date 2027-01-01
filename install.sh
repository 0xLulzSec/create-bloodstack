#!/bin/sh
# create-bloodstack installer: install a release tarball only after
# its SHA-256 matches the pinned value the caller supplies.
#
#   install.sh --tarball create-bloodstack-X.Y.Z.tar.gz \
#       --sha256 <64 hex chars> [--prefix "$HOME/.local"]
#
# Fail-closed by design: no checksum, no install; a tarball entry
# that is absolute, traverses upward, is a symlink/hardlink/device,
# carries setuid/setgid/sticky bits, or lands outside the single
# top-level create-bloodstack-<version>/ directory aborts the whole
# install before anything is moved into place.  Extraction is done
# by an embedded python3 program that writes regular files itself
# (never tarfile.extract), into a staging directory under the
# prefix; the staged tree must then verify against its own
# SHA256SUMS (complete: every file listed, every listed hash
# matching) and its package version must equal the tarball version
# before an atomic rename publishes it.  An existing install of the
# same version is refused, never overwritten.
set -eu

tarball=""
sha256=""
prefix="${HOME:-}/.local"
while [ $# -gt 0 ]; do
    case "$1" in
        --tarball) [ $# -ge 2 ] || { echo "install: --tarball needs a value" >&2; exit 2; }; tarball="$2"; shift 2 ;;
        --sha256) [ $# -ge 2 ] || { echo "install: --sha256 needs a value" >&2; exit 2; }; sha256="$2"; shift 2 ;;
        --prefix) [ $# -ge 2 ] || { echo "install: --prefix needs a value" >&2; exit 2; }; prefix="$2"; shift 2 ;;
        --help|-h)
            echo "usage: install.sh --tarball FILE --sha256 HEX [--prefix DIR]"
            exit 0 ;;
        *) echo "install: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -n "$tarball" ] || { echo "install: --tarball is required" >&2; exit 2; }
[ -n "$sha256" ] || { echo "install: --sha256 is required (no unverified installs)" >&2; exit 2; }
[ -n "$prefix" ] && [ "$prefix" != "/.local" ] || { echo "install: --prefix is required when HOME is unset" >&2; exit 2; }
case "$prefix" in
    /*) ;;
    *) echo "install: --prefix must be an absolute path" >&2; exit 2 ;;
esac
[ -f "$tarball" ] && [ ! -L "$tarball" ] || { echo "install: tarball is not a regular file: $tarball" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "install: python3 is required for safe extraction" >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "install: sha256sum is required" >&2; exit 1; }

# The pinned checksum is verified before the tarball is opened.
case "$sha256" in
    *[!0-9a-fA-F]*|"") echo "install: --sha256 must be 64 hex characters" >&2; exit 2 ;;
esac
[ "${#sha256}" -eq 64 ] || { echo "install: --sha256 must be 64 hex characters" >&2; exit 2; }
actual="$(sha256sum "$tarball" | awk '{print $1}')"
# Lowercase both sides without depending on tr ranges beyond ASCII.
want="$(printf '%s' "$sha256" | tr 'A-F' 'a-f')"
[ "$actual" = "$want" ] || {
    echo "install: SHA-256 mismatch: tarball is $actual, pinned is $want" >&2
    exit 1
}

base="$(basename "$tarball")"
case "$base" in
    create-bloodstack-*.tar.gz) ;;
    *) echo "install: tarball name must be create-bloodstack-<version>.tar.gz" >&2; exit 2 ;;
esac
version="${base#create-bloodstack-}"
version="${version%.tar.gz}"
case "$version" in
    *[!0-9.]*|""|.*|*.|*..*) echo "install: bad version in tarball name: $version" >&2; exit 2 ;;
esac

# Refuse to write through symlinked prefix components we manage.
for d in "$prefix" "$prefix/lib" "$prefix/bin"; do
    if [ -L "$d" ]; then
        echo "install: refusing symlinked install path component: $d" >&2
        exit 1
    fi
    if [ -e "$d" ] && [ ! -d "$d" ]; then
        echo "install: install path component is not a directory: $d" >&2
        exit 1
    fi
done
dest="$prefix/lib/create-bloodstack-$version"
if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "install: $dest already exists; remove it first (never overwritten)" >&2
    exit 1
fi
binlink="$prefix/bin/create-bloodstack"
if [ -e "$binlink" ] && [ ! -L "$binlink" ]; then
    echo "install: $binlink exists and is not a symlink; refusing to replace it" >&2
    exit 1
fi

mkdir -p "$prefix/lib" "$prefix/bin"
staging="$(mktemp -d "$prefix/lib/.create-bloodstack-staging.XXXXXX")"
cleanup() { rm -rf "$staging"; }
trap cleanup EXIT INT TERM

TARBALL="$tarball" VERSION="$version" STAGING="$staging" python3 - <<'PYEOF'
import hashlib
import os
import re
import sys
import tarfile

tarball = os.environ["TARBALL"]
version = os.environ["VERSION"]
staging = os.environ["STAGING"]
top = "create-bloodstack-" + version
MAX_ENTRIES = 512
MAX_TOTAL = 64 * 1024 * 1024
MAX_FILE = 16 * 1024 * 1024


def fail(msg):
    print("install: " + msg, file=sys.stderr)
    sys.exit(1)


try:
    tf = tarfile.open(tarball, "r:gz")
except Exception as exc:
    fail("cannot open tarball: %s" % exc)

members = tf.getmembers()
if not members:
    fail("tarball is empty")
if len(members) > MAX_ENTRIES:
    fail("tarball has too many entries (%d > %d)" % (len(members), MAX_ENTRIES))

seen = set()
total = 0
for m in members:
    name = m.name
    if name in seen:
        fail("duplicate tarball entry: %r" % name)
    seen.add(name)
    if not name or name.startswith("/") or "\\" in name or "\x00" in name:
        fail("unsafe tarball entry name: %r" % name)
    parts = name.rstrip("/").split("/")
    if any(p in ("", ".", "..") for p in parts):
        fail("unsafe tarball entry path: %r" % name)
    if parts[0] != top:
        fail("tarball entry outside %s/: %r" % (top, name))
    if m.issym() or m.islnk() or m.isdev() or m.isfifo():
        fail("tarball entry is not a regular file/directory: %r" % name)
    if not (m.isfile() or m.isdir()):
        fail("tarball entry is not a regular file/directory: %r" % name)
    if m.mode & 0o7000:
        fail("tarball entry carries setuid/setgid/sticky bits: %r" % name)
    if m.isfile():
        if m.size < 0 or m.size > MAX_FILE:
            fail("tarball entry too large: %r" % name)
        total += m.size
        if total > MAX_TOTAL:
            fail("tarball contents too large")

# Extract manually: regular files and directories only, modes
# normalized (755 dirs; 755 only for known executable paths, else
# 644), never following anything because no links were admitted.
for m in members:
    rel = m.name.rstrip("/")[len(top):].lstrip("/")
    if not rel:
        continue
    target = os.path.join(staging, rel)
    if m.isdir():
        os.makedirs(target, exist_ok=True)
        os.chmod(target, 0o755)
        continue
    parent = os.path.dirname(target)
    if parent:
        os.makedirs(parent, exist_ok=True)
    src = tf.extractfile(m)
    if src is None:
        fail("cannot read tarball entry: %r" % m.name)
    data = src.read(MAX_FILE + 1)
    if len(data) != m.size:
        fail("tarball entry size mismatch: %r" % m.name)
    fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
    try:
        os.write(fd, data)
    finally:
        os.close(fd)
    executable = rel.startswith("bin/") or rel.endswith(".sh")
    os.chmod(target, 0o755 if executable else 0o644)

# The staged tree must verify against its own SHA256SUMS,
# completely: every listed file present with a matching hash, and
# every staged file except SHA256SUMS itself listed.
sums_path = os.path.join(staging, "SHA256SUMS")
if not os.path.isfile(sums_path):
    fail("tarball carries no SHA256SUMS")
listed = {}
with open(sums_path, "r", encoding="utf-8") as fh:
    for line in fh:
        line = line.rstrip("\n")
        if not line:
            continue
        match = re.fullmatch(r"([0-9a-f]{64})  (.+)", line)
        if not match:
            fail("malformed SHA256SUMS line: %r" % line)
        digest, rel = match.groups()
        if rel in listed:
            fail("duplicate SHA256SUMS entry: %r" % rel)
        if rel.startswith("/") or ".." in rel.split("/") or "\\" in rel:
            fail("unsafe SHA256SUMS path: %r" % rel)
        listed[rel] = digest
if "SHA256SUMS" in listed:
    fail("SHA256SUMS must not list itself")

staged = set()
for root, dirs, files in os.walk(staging):
    for name in files:
        full = os.path.join(root, name)
        rel = os.path.relpath(full, staging)
        if os.path.islink(full):
            fail("staged file is a symlink: %r" % rel)
        staged.add(rel)
missing = sorted(set(listed) - staged)
extra = sorted(staged - set(listed) - {"SHA256SUMS"})
if missing:
    fail("SHA256SUMS lists files absent from tarball: %s" % ", ".join(missing))
if extra:
    fail("tarball files missing from SHA256SUMS: %s" % ", ".join(extra))
for rel, digest in listed.items():
    h = hashlib.sha256()
    with open(os.path.join(staging, rel), "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    if h.hexdigest() != digest:
        fail("SHA256SUMS mismatch for %s" % rel)

# Version identity: package manifest and CLI version() must both
# equal the tarball version, so a renamed tarball cannot install
# as a different release than it claims.
def read(rel):
    with open(os.path.join(staging, rel), "r", encoding="utf-8") as fh:
        return fh.read()

pkg = re.search(r'version:\s*"([^"]+)"', read("package.blood"))
if not pkg or pkg.group(1) != version:
    fail("package.blood version does not match tarball version %s" % version)
cli = re.search(r'pub fn version\(\) -> str \{\s*"([^"]+)"', read("scaffold.blood"))
if not cli or cli.group(1) != version:
    fail("scaffold.blood version() does not match tarball version %s" % version)
if not os.path.isfile(os.path.join(staging, "bin", "create-bloodstack")):
    fail("tarball carries no bin/create-bloodstack launcher")
print("install: verified %d files against SHA256SUMS" % len(listed))
PYEOF

# Publish atomically: staging and dest share a filesystem.
mv "$staging" "$dest"
trap - EXIT INT TERM

# Point $prefix/bin/create-bloodstack at the new install via a
# temporary symlink renamed over any previous launcher symlink.
tmplink="$prefix/bin/.create-bloodstack-link.$$"
rm -f "$tmplink"
ln -s "../lib/create-bloodstack-$version/bin/create-bloodstack" "$tmplink"
mv -f "$tmplink" "$binlink"

echo "installed create-bloodstack $version to $dest"
echo "launcher: $binlink"
case ":${PATH:-}:" in
    *":$prefix/bin:"*) ;;
    *) echo "note: $prefix/bin is not on PATH; add it to run create-bloodstack" ;;
esac
