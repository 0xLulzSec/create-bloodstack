#!/usr/bin/env python3
"""Adversarial tests for the create-bloodstack distribution shape.

Builds a real release tarball from a committed copy of this tree,
installs it through install.sh with a pinned SHA-256, runs the
installed launcher, and then attacks the installer with crafted
tarballs: path traversal, absolute entries, symlink/hardlink
entries, setuid bits, unlisted/tampered files, version lies, and
checksum mismatches.  Every attack must fail closed with nothing
written outside the staging area.

Run: python3 -m unittest discover -s dist -v
Needs: git, python3; BLOOD_BIN or blood on PATH for the launcher
scaffold probe (skipped with a printed reason when absent).
"""

import hashlib
import io
import os
import shutil
import subprocess
import tarfile
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def run(cmd, cwd=None, env=None):
    return subprocess.run(cmd, cwd=cwd, env=env, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=600)


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


class DistributionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="create-bloodstack-dist-test.")
        cls.addClassCleanup(shutil.rmtree, cls.tmp, True)
        # Committed copy of the tree: package-release refuses a
        # dirty tree, and the test must not depend on the caller's
        # git state.
        cls.src = os.path.join(cls.tmp, "src")
        os.makedirs(cls.src)
        tracked = subprocess.check_output(
            ["git", "ls-files"], cwd=REPO, text=True).splitlines()
        # Include distribution files even if not yet tracked in a
        # development checkout.
        for rel in ["install.sh", "bin/create-bloodstack",
                    "scripts/package-release.sh", "dist/test_distribution.py"]:
            if rel not in tracked and os.path.isfile(os.path.join(REPO, rel)):
                tracked.append(rel)
        for rel in tracked:
            dest = os.path.join(cls.src, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            shutil.copyfile(os.path.join(REPO, rel), dest)
        # SHA256SUMS in the copy must cover exactly the copied set.
        sums = []
        for rel in sorted(set(tracked) - {"SHA256SUMS"}):
            sums.append("%s  %s" % (sha256_of(os.path.join(cls.src, rel)), rel))
        with open(os.path.join(cls.src, "SHA256SUMS"), "w") as fh:
            fh.write("\n".join(sums) + "\n")
        env = dict(os.environ, GIT_AUTHOR_NAME="dist-test",
                   GIT_AUTHOR_EMAIL="dist-test@localhost",
                   GIT_COMMITTER_NAME="dist-test",
                   GIT_COMMITTER_EMAIL="dist-test@localhost")
        for cmd in (["git", "init", "-q"], ["git", "add", "-A"],
                    ["git", "commit", "-qm", "dist test tree"]):
            res = run(cmd, cwd=cls.src, env=env)
            assert res.returncode == 0, res.stdout
        with open(os.path.join(cls.src, "package.blood")) as fh:
            for line in fh:
                if "version:" in line:
                    cls.version = line.split('"')[1]
                    break
        cls.out = os.path.join(cls.tmp, "out")
        res = run(["bash", "scripts/package-release.sh", "--source-only",
                   "--out", cls.out], cwd=cls.src)
        assert res.returncode == 0, res.stdout
        cls.tarball = os.path.join(
            cls.out, "create-bloodstack-%s.tar.gz" % cls.version)
        cls.digest = sha256_of(cls.tarball)

    def install(self, tarball=None, digest=None, prefix=None):
        prefix = prefix or os.path.join(self.tmp, "prefix-" + self.id().split(".")[-1])
        res = run(["sh", os.path.join(self.src, "install.sh"),
                   "--tarball", tarball or self.tarball,
                   "--sha256", digest or self.digest,
                   "--prefix", prefix])
        return res, prefix

    def craft(self, name, mutate):
        """Rebuild the release tarball with mutate(entries) applied.

        entries is a list of (arcname, bytes-or-None, TarInfo).
        Returns (path, digest) with a correct pinned checksum, so
        only the installer's structural checks can refuse it.
        """
        with tarfile.open(self.tarball, "r:gz") as tf:
            entries = []
            for m in tf.getmembers():
                data = tf.extractfile(m).read() if m.isfile() else None
                entries.append([m.name, data, m])
        mutate(entries)
        path = os.path.join(self.tmp, name)
        with tarfile.open(path, "w:gz") as tf:
            for arcname, data, info in entries:
                info = tarfile.TarInfo(arcname)
                info.mode = 0o755 if arcname.endswith(".sh") else 0o644
                if data is None:
                    info.type = tarfile.DIRTYPE
                    tf.addfile(info)
                else:
                    info.size = len(data)
                    tf.addfile(info, io.BytesIO(data))
        return path, sha256_of(path)

    # --- happy path -------------------------------------------------

    def test_package_is_deterministic(self):
        out2 = os.path.join(self.tmp, "out2")
        res = run(["bash", "scripts/package-release.sh", "--source-only",
                   "--out", out2], cwd=self.src)
        self.assertEqual(res.returncode, 0, res.stdout)
        again = os.path.join(out2, os.path.basename(self.tarball))
        self.assertEqual(sha256_of(again), self.digest)

    def test_install_and_launcher_scaffold(self):
        res, prefix = self.install()
        self.assertEqual(res.returncode, 0, res.stdout)
        launcher = os.path.join(prefix, "bin", "create-bloodstack")
        self.assertTrue(os.path.islink(launcher))
        blood = os.environ.get("BLOOD_BIN") or shutil.which("blood")
        if not blood:
            self.skipTest("no Blood toolchain for launcher probe")
        env = dict(os.environ, BLOOD_BIN=blood)
        work = os.path.join(self.tmp, "work")
        os.makedirs(work)
        res = run([launcher, "--version"], cwd=work, env=env)
        self.assertEqual(res.returncode, 0, res.stdout)
        self.assertIn(self.version, res.stdout)
        # Relative target lands in the caller's directory, and a
        # hostile --dir stays one literal path.
        res = run([launcher, "probe-app", "--template", "minimal"],
                  cwd=work, env=env)
        self.assertEqual(res.returncode, 0, res.stdout)
        self.assertTrue(os.path.isfile(
            os.path.join(work, "probe-app", "package.blood")))
        hostile = os.path.join(work, "$(touch pwned)")
        os.makedirs(hostile)
        res = run([launcher, "safe-app", "--dir", "$(touch pwned)"],
                  cwd=work, env=env)
        self.assertEqual(res.returncode, 0, res.stdout)
        self.assertTrue(os.path.isdir(os.path.join(hostile, "safe-app")))
        self.assertFalse(os.path.exists(os.path.join(work, "pwned")))
        # "-- --help" is a rejected name, not a help request, even
        # through the launcher's argument rewriting.
        res = run([launcher, "--", "--help"], cwd=work, env=env)
        self.assertNotEqual(res.returncode, 0, res.stdout)

    def test_reinstall_refused(self):
        res, prefix = self.install()
        self.assertEqual(res.returncode, 0, res.stdout)
        res, _ = self.install(prefix=prefix)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("already exists", res.stdout)

    # --- attacks ----------------------------------------------------

    def test_checksum_mismatch_refused(self):
        res, prefix = self.install(digest="0" * 64)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("mismatch", res.stdout)
        self.assertFalse(os.path.exists(
            os.path.join(prefix, "lib",
                         "create-bloodstack-" + self.version)))

    def test_missing_checksum_refused(self):
        res = run(["sh", os.path.join(self.src, "install.sh"),
                   "--tarball", self.tarball,
                   "--prefix", os.path.join(self.tmp, "p-nopin")])
        self.assertNotEqual(res.returncode, 0)

    def test_traversal_entry_refused(self):
        top = "create-bloodstack-" + self.version
        def mutate(entries):
            entries.append([top + "/../evil.txt", b"pwned", None])
        path, digest = self.craft(
            "create-bloodstack-%s.tar.gz" % self.version, mutate)
        # craft() writes into tmp with the release name; move aside
        # so the good tarball in out/ is untouched (different dir).
        res, prefix = self.install(tarball=path, digest=digest)
        self.assertNotEqual(res.returncode, 0, res.stdout)
        self.assertFalse(os.path.exists(os.path.join(self.tmp, "evil.txt")))
        self.assertFalse(os.path.exists(
            os.path.join(prefix, "lib", "evil.txt")))

    def test_absolute_and_outside_entries_refused(self):
        for arcname in ("/tmp/evil-abs.txt", "other-top/evil.txt"):
            def mutate(entries, arcname=arcname):
                entries.append([arcname, b"pwned", None])
            path, digest = self.craft(
                "create-bloodstack-%s.tar.gz" % self.version, mutate)
            res, _ = self.install(tarball=path, digest=digest)
            self.assertNotEqual(res.returncode, 0, arcname + res.stdout)
        self.assertFalse(os.path.exists("/tmp/evil-abs.txt"))

    def test_symlink_and_hardlink_entries_refused(self):
        top = "create-bloodstack-" + self.version
        for kind in ("symlink", "hardlink"):
            path = os.path.join(
                self.tmp, "link-%s" % kind,
                "create-bloodstack-%s.tar.gz" % self.version)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with tarfile.open(self.tarball, "r:gz") as src, \
                    tarfile.open(path, "w:gz") as tf:
                for m in src.getmembers():
                    data = src.extractfile(m).read() if m.isfile() else None
                    info = tarfile.TarInfo(m.name)
                    info.mode = m.mode
                    if data is None:
                        info.type = tarfile.DIRTYPE
                        tf.addfile(info)
                    else:
                        info.size = len(data)
                        tf.addfile(info, io.BytesIO(data))
                link = tarfile.TarInfo(top + "/evil-link")
                link.type = (tarfile.SYMTYPE if kind == "symlink"
                             else tarfile.LNKTYPE)
                link.linkname = "/etc/passwd"
                tf.addfile(link)
            res, _ = self.install(tarball=path, digest=sha256_of(path))
            self.assertNotEqual(res.returncode, 0, kind + res.stdout)

    def test_setuid_and_duplicate_entries_refused(self):
        top = "create-bloodstack-" + self.version
        path = os.path.join(self.tmp, "setuid",
                            "create-bloodstack-%s.tar.gz" % self.version)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with tarfile.open(self.tarball, "r:gz") as src, \
                tarfile.open(path, "w:gz") as tf:
            for m in src.getmembers():
                data = src.extractfile(m).read() if m.isfile() else None
                info = tarfile.TarInfo(m.name)
                info.mode = m.mode
                if data is None:
                    info.type = tarfile.DIRTYPE
                    tf.addfile(info)
                else:
                    info.size = len(data)
                    tf.addfile(info, io.BytesIO(data))
            evil = tarfile.TarInfo(top + "/evil-suid")
            evil.mode = 0o4755
            evil.size = 3
            tf.addfile(evil, io.BytesIO(b"bad"))
        res, _ = self.install(tarball=path, digest=sha256_of(path))
        self.assertNotEqual(res.returncode, 0, res.stdout)

        def duplicate(entries):
            entries.append(list(entries[-1]))
        path, digest = self.craft(
            "create-bloodstack-%s.tar.gz" % self.version, duplicate)
        res, _ = self.install(tarball=path, digest=digest)
        self.assertNotEqual(res.returncode, 0, res.stdout)

    def test_unlisted_and_tampered_files_refused(self):
        top = "create-bloodstack-" + self.version
        def add_unlisted(entries):
            entries.append([top + "/extra.txt", b"extra", None])
        path, digest = self.craft(
            "create-bloodstack-%s.tar.gz" % self.version, add_unlisted)
        res, _ = self.install(tarball=path, digest=digest)
        self.assertNotEqual(res.returncode, 0, res.stdout)
        self.assertIn("SHA256SUMS", res.stdout)

        def tamper(entries):
            for entry in entries:
                if entry[0] == top + "/README.md":
                    entry[1] = entry[1] + b"\ntampered\n"
        path, digest = self.craft(
            "create-bloodstack-%s.tar.gz" % self.version, tamper)
        res, _ = self.install(tarball=path, digest=digest)
        self.assertNotEqual(res.returncode, 0, res.stdout)
        self.assertIn("SHA256SUMS mismatch", res.stdout)

    def test_version_lie_refused(self):
        # A tarball renamed to a different version, with a correct
        # checksum for its bytes, must not install as that version.
        lying = os.path.join(self.tmp, "create-bloodstack-9.9.9.tar.gz")
        shutil.copyfile(self.tarball, lying)
        res, _ = self.install(tarball=lying, digest=sha256_of(lying))
        self.assertNotEqual(res.returncode, 0, res.stdout)

    def test_symlinked_prefix_refused(self):
        real = os.path.join(self.tmp, "real-prefix")
        os.makedirs(real)
        link = os.path.join(self.tmp, "link-prefix")
        os.symlink(real, link)
        res, _ = self.install(prefix=link)
        self.assertNotEqual(res.returncode, 0, res.stdout)
        self.assertEqual(os.listdir(real), [])

    def test_package_refuses_dirty_tree(self):
        with open(os.path.join(self.src, "README.md"), "a") as fh:
            fh.write("\ndirty\n")
        try:
            res = run(["bash", "scripts/package-release.sh",
                       "--source-only", "--out",
                       os.path.join(self.tmp, "out-dirty")], cwd=self.src)
            self.assertNotEqual(res.returncode, 0, res.stdout)
            self.assertIn("dirty", res.stdout)
        finally:
            run(["git", "checkout", "--", "README.md"], cwd=self.src)


if __name__ == "__main__":
    unittest.main()
