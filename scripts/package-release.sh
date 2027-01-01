#!/usr/bin/env bash
# Build a deterministic, checksum-pinned release tarball.
#
#   scripts/package-release.sh [--out DIR] [--source-only] [--force]
#
# The tarball contains exactly the git-tracked files (no untracked
# or ignored files, no symlinks) under create-bloodstack-<version>/,
# sorted, with normalized owners/modes/timestamps, so two builds of
# the same tree produce byte-identical archives.  It refuses a
# dirty tree, a stale or incomplete SHA256SUMS, and any version
# disagreement between package.blood, scaffold.blood version(), and
# CHANGELOG.md.  By default it also compiles the standalone CLI
# with `blood build --release` into bin/create-bloodstack-bin
# (listed in a generated SHA256SUMS inside the tarball, since the
# binary is not a tracked file), so the installed launcher needs
# no Blood toolchain; --source-only skips the binary and the
# launcher runs the package through the caller's toolchain.
set -euo pipefail
cd "$(dirname "$0")/.."

out="dist-out"
with_binary=1
force=0
while [ $# -gt 0 ]; do
    case "$1" in
        --out) [ $# -ge 2 ] || { echo "package-release: --out needs a value" >&2; exit 2; }; out="$2"; shift 2 ;;
        --with-binary) with_binary=1; shift ;;
        --source-only) with_binary=0; shift ;;
        --force) force=1; shift ;;
        --help|-h) echo "usage: scripts/package-release.sh [--out DIR] [--source-only] [--force]"; exit 0 ;;
        *) echo "package-release: unknown argument: $1" >&2; exit 2 ;;
    esac
done

command -v python3 >/dev/null 2>&1 || { echo "package-release: python3 is required" >&2; exit 1; }
command -v git >/dev/null 2>&1 || { echo "package-release: git is required" >&2; exit 1; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "package-release: not a git checkout" >&2; exit 1; }
if [ -n "$(git status --porcelain)" ]; then
    echo "package-release: working tree is dirty; commit or stash first" >&2
    git status --short >&2
    exit 1
fi

version="$(sed -n 's/^[[:space:]]*version: "\([^"]*\)".*/\1/p' package.blood | head -n 1)"
[ -n "$version" ] || { echo "package-release: no version in package.blood" >&2; exit 1; }
cli_version="$(grep -A1 'pub fn version()' scaffold.blood | sed -n 's/.*"\([^"]*\)".*/\1/p' | head -n 1)"
[ "$cli_version" = "$version" ] || {
    echo "package-release: scaffold.blood version() is '$cli_version', package.blood is '$version'" >&2
    exit 1
}
grep -q "^## \[$version\]" CHANGELOG.md || {
    echo "package-release: CHANGELOG.md has no [$version] section" >&2
    exit 1
}

# SHA256SUMS must be complete (every tracked file except itself)
# and clean before anything is packaged.
python3 - <<'PYEOF'
import hashlib
import os
import subprocess
import sys

tracked = subprocess.check_output(
    ["git", "ls-files"], text=True).splitlines()
for rel in tracked:
    if os.path.islink(rel):
        print("package-release: tracked symlink refused: %s" % rel, file=sys.stderr)
        sys.exit(1)
listed = {}
with open("SHA256SUMS", encoding="utf-8") as fh:
    for line in fh:
        line = line.rstrip("\n")
        if not line:
            continue
        digest, sep, rel = line.partition("  ")
        if not sep or len(digest) != 64:
            print("package-release: malformed SHA256SUMS line: %r" % line, file=sys.stderr)
            sys.exit(1)
        listed[rel] = digest
expected = set(tracked) - {"SHA256SUMS"}
if set(listed) != expected:
    print("package-release: SHA256SUMS incomplete: missing=%s extra=%s" % (
        sorted(expected - set(listed)), sorted(set(listed) - expected)),
        file=sys.stderr)
    sys.exit(1)
for rel, digest in listed.items():
    h = hashlib.sha256()
    with open(rel, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    if h.hexdigest() != digest:
        print("package-release: SHA256SUMS stale for %s; regenerate it last" % rel,
              file=sys.stderr)
        sys.exit(1)
print("package-release: SHA256SUMS complete and clean (%d files)" % len(listed))
PYEOF

mkdir -p "$out"
tarball="$out/create-bloodstack-$version.tar.gz"
if [ -e "$tarball" ] && [ "$force" -ne 1 ]; then
    echo "package-release: $tarball already exists (use --force to rebuild)" >&2
    exit 1
fi

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
root="$stage/create-bloodstack-$version"
mkdir -p "$root"
while IFS= read -r rel; do
    mkdir -p "$root/$(dirname "$rel")"
    cp "$rel" "$root/$rel"
done <<EOF
$(git ls-files)
EOF

if [ "$with_binary" -eq 1 ]; then
    blood_bin="${BLOOD_BIN:-blood}"
    command -v "$blood_bin" >/dev/null 2>&1 || {
        echo "package-release: building the standalone binary needs blood on PATH or BLOOD_BIN (or pass --source-only)" >&2
        exit 1
    }
    "$blood_bin" build --release -o "$root/bin/create-bloodstack-bin"
    # The binary is not tracked, so the tarball's SHA256SUMS is
    # regenerated over the staged tree (every file except itself).
    (cd "$root" && find . -type f ! -name SHA256SUMS -print \
        | sed 's|^\./||' | LC_ALL=C sort \
        | while IFS= read -r rel; do sha256sum "$rel"; done > SHA256SUMS)
fi

SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-0}" STAGE="$stage" \
    VERSION="$version" TARBALL="$tarball" python3 - <<'PYEOF'
import gzip
import io
import os
import tarfile

stage = os.environ["STAGE"]
version = os.environ["VERSION"]
tarball = os.environ["TARBALL"]
epoch = int(os.environ["SOURCE_DATE_EPOCH"])
top = "create-bloodstack-" + version
root = os.path.join(stage, top)

entries = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames.sort()
    for name in sorted(filenames):
        full = os.path.join(dirpath, name)
        rel = os.path.relpath(full, root)
        entries.append(rel)
entries.sort()

tmp = tarball + ".tmp"
with open(tmp, "wb") as raw:
    with gzip.GzipFile(filename="", mode="wb", fileobj=raw, mtime=epoch) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.PAX_FORMAT) as tf:
            def add_dir(arcname):
                info = tarfile.TarInfo(arcname)
                info.type = tarfile.DIRTYPE
                info.mode = 0o755
                info.mtime = epoch
                info.uid = info.gid = 0
                info.uname = info.gname = ""
                tf.addfile(info)
            add_dir(top)
            dirs = sorted({os.path.dirname(e) for e in entries if os.path.dirname(e)})
            for d in dirs:
                add_dir(top + "/" + d)
            for rel in entries:
                full = os.path.join(root, rel)
                with open(full, "rb") as fh:
                    data = fh.read()
                info = tarfile.TarInfo(top + "/" + rel)
                info.size = len(data)
                info.mode = 0o755 if (rel.startswith("bin/")
                                       or rel.endswith(".sh")) else 0o644
                info.mtime = epoch
                info.uid = info.gid = 0
                info.uname = info.gname = ""
                tf.addfile(info, io.BytesIO(data))
os.replace(tmp, tarball)
print("package-release: wrote %s (%d files)" % (tarball, len(entries)))
PYEOF

(cd "$out" && sha256sum "create-bloodstack-$version.tar.gz" \
    > "create-bloodstack-$version.tar.gz.sha256")
digest="$(awk '{print $1}' "$tarball.sha256")"
echo "sha256: $digest"
echo "install: ./install.sh --tarball $tarball --sha256 $digest"
