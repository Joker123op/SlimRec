#!/usr/bin/env python3
"""Exercise the shipping script in a throwaway project, with no signing identity."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[1]


def script(path, source):
    path.write_text("#!/bin/bash\nset -eu\n" + source + "\n")
    path.chmod(0o700)


class PackagingTests(unittest.TestCase):
    def run_image(self, failures, fail_creation=False):
        with tempfile.TemporaryDirectory(prefix="SlimRec-package-") as folder:
            work = Path(folder)
            tools = work / "bin"
            tools.mkdir()
            (work / "build").mkdir()
            (work / "Resources").mkdir()
            for name in ["LICENSE", "NOTICE.md", "package_dmg.sh", "Resources/Info.plist"]:
                shutil.copyfile(PROJECT / name, work / name)
            script(work / "build_app.sh", """
mkdir -p build/SlimRec.app/Contents
cp Resources/Info.plist build/SlimRec.app/Contents/
""")
            script(tools / "codesign", "exit 0")
            script(tools / "sleep", "exit 0")
            script(tools / "hdiutil", """
case "$1" in
    create)
        [[ "$FAIL_CREATION" = 0 ]] || exit 9
        echo 'new image' > "${!#}"
        ;;
    verify)
        echo verify >> attempts
        [[ "$(wc -l < attempts)" -gt "$FAILURES" ]]
        ;;
    *) exit 22 ;;
esac
""")
            result = subprocess.run(
                ["/bin/bash", "package_dmg.sh", "--local"], cwd=work, timeout=20, capture_output=True,
                env={**os.environ, "PATH": str(tools) + ":/usr/bin:/bin:/usr/sbin:/sbin",
                     "FAILURES": str(failures), "FAIL_CREATION": str(int(fail_creation))})
            attempts = work / "attempts"
            tries = len(attempts.read_text().splitlines()) if attempts.exists() else 0
            should_succeed = failures < 3 and not fail_creation
            self.assertEqual(result.returncode == 0, should_succeed, result.stderr)
            self.assertEqual(tries, 0 if fail_creation else min(failures + 1, 3))
            self.assertEqual(len(list((work / "build").glob("*.dmg"))), int(should_succeed))
            if should_succeed:
                self.assertTrue(next((work / "build").glob("*.dmg")).name.endswith("-local.dmg"))
            self.assertFalse(list((work / "build").glob(".image.*")))

    def test_verification_retries(self):
        for failures in range(4):
            with self.subTest(failures=failures):
                self.run_image(failures)

    def test_creation_failure(self):
        self.run_image(0, fail_creation=True)

    def test_distribution_refuses_overrides(self):
        # The build must stop before running any compiler or querying any private key.
        with tempfile.TemporaryDirectory(prefix="SlimRec test ") as directory:
            work = Path(directory)
            shutil.copytree(PROJECT / "Scripts", work / "Scripts")
            for path in ["build_app.sh", "package_dmg.sh", "一键签名打包.command"]:
                shutil.copy2(PROJECT / path, work / path)
            previous = work / "build" / "distribution" / "SlimRec.app"
            previous.mkdir(parents=True)
            marker = previous / "untouched"
            marker.write_bytes(b"unchanged")
            for identity in ["-", "Some other identity", "0" * 40]:
                with self.subTest(identity=identity):
                    proc = subprocess.run([str(work / "一键签名打包.command")], cwd=work,
                        env={**os.environ, "CODE_SIGN_IDENTITY": identity},
                        timeout=15, stdin=subprocess.DEVNULL, capture_output=True, text=True)
                    self.assertNotEqual(proc.returncode, 0)
                    self.assertIn("拒绝覆盖发行签名", proc.stderr)
                    self.assertEqual(marker.read_bytes(), b"unchanged")
                    self.assertFalse(list((work / "build").glob("*.dmg")))

    def test_missing_identity(self):
        with tempfile.TemporaryDirectory(prefix="SlimRec missing signer ") as directory:
            work = Path(directory)
            (work / "Scripts").mkdir()
            # A test double returns a different certificate under the correct name.
            script(work / "security", """echo '  1) CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC "SlimRec Developer"'""")
            source = (PROJECT / "Scripts" / "release-signing.sh").read_text()
            (work / "Scripts/release-signing.sh").write_text(source.replace("/usr/bin/security", '"$PWD/security"'))
            for path in ["build_app.sh", "package_dmg.sh"]:
                shutil.copy2(PROJECT / path, work / path)
            proc = subprocess.run(["./package_dmg.sh"], cwd=work, capture_output=True,
                env={**os.environ, "CODE_SIGN_IDENTITY": ""}, timeout=10, text=True)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("未找到匹配", proc.stderr)
            self.assertFalse((work / "build").exists())

    def test_no_permission_or_trust_mutations(self):
        files = [*PROJECT.glob("*.sh"), *PROJECT.glob("*.command"),
                 *(PROJECT / "Scripts").glob("*.sh"), *(PROJECT / "Sources").rglob("*.swift")]
        for path in files:
            with self.subTest(path=path.name):
                self.assertNotRegex(path.read_text(),
                    r"tccutil|TCC\.db|add-trusted-cert|remove-trusted-cert|com\.apple\.quarantine|set-key-partition-list")

    def test_ignored_files(self):
        with tempfile.TemporaryDirectory(prefix="SlimRec-ignore-") as folder:
            work = Path(folder)
            shutil.copyfile(PROJECT / ".gitignore", work / ".gitignore")
            subprocess.run(["git", "init", "-q"], cwd=work, check=True)
            ignored = ["Resources/signing/example.cnf", "example.pem", "example.p12", "local.command",
                       ".DS_Store", "build/SlimRec.app/Contents/MacOS/SlimRec", ".env", ".build/cache"]
            kept = ["LICENSE", "NOTICE.md", "Resources/AppIcon.png", "Resources/SlimRec.entitlements",
                    "Sources/SlimRec/Engine/SCContext.swift", "build_app.sh", "一键签名打包.command"]
            for name in ignored + kept:
                with self.subTest(name=name):
                    status = subprocess.run(
                        ["git", "-c", "core.excludesFile=/dev/null", "check-ignore", "--no-index", "-q", name],
                        cwd=work).returncode
                    self.assertEqual(status, 0 if name in ignored else 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
