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
        with tempfile.TemporaryDirectory(prefix="PrismRec-package-") as folder:
            work = Path(folder)
            tools = work / "bin"
            tools.mkdir()
            (work / "build").mkdir()
            (work / "Resources").mkdir()
            for name in ["LICENSE", "NOTICE.md", "package_dmg.sh", "Resources/Info.plist"]:
                shutil.copyfile(PROJECT / name, work / name)
            script(work / "build_app.sh", """
mkdir -p build/PrismRec.app/Contents
cp Resources/Info.plist build/PrismRec.app/Contents/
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
                ["/bin/bash", "package_dmg.sh"], cwd=work, timeout=20, capture_output=True,
                env={**os.environ, "PATH": str(tools) + ":/usr/bin:/bin:/usr/sbin:/sbin",
                     "FAILURES": str(failures), "FAIL_CREATION": str(int(fail_creation))})
            attempts = work / "attempts"
            tries = len(attempts.read_text().splitlines()) if attempts.exists() else 0
            should_succeed = failures < 3 and not fail_creation
            self.assertEqual(result.returncode == 0, should_succeed, result.stderr)
            self.assertEqual(tries, 0 if fail_creation else min(failures + 1, 3))
            self.assertEqual(len(list((work / "build").glob("*.dmg"))), int(should_succeed))
            self.assertFalse(list((work / "build").glob(".image.*")))

    def test_verification_retries(self):
        for failures in range(4):
            with self.subTest(failures=failures):
                self.run_image(failures)

    def test_creation_failure(self):
        self.run_image(0, fail_creation=True)

    def test_ignored_files(self):
        with tempfile.TemporaryDirectory(prefix="PrismRec-ignore-") as folder:
            work = Path(folder)
            shutil.copyfile(PROJECT / ".gitignore", work / ".gitignore")
            subprocess.run(["git", "init", "-q"], cwd=work, check=True)
            ignored = ["Resources/signing/example.cnf", "example.pem", "example.p12", "local.command",
                       ".DS_Store", "build/PrismRec.app/Contents/MacOS/PrismRec", ".env", ".build/cache"]
            kept = ["LICENSE", "NOTICE.md", "Resources/AppIcon.png", "Resources/PrismRec.entitlements",
                    "Sources/PrismRec/Engine/SCContext.swift", "build_app.sh"]
            for name in ignored + kept:
                with self.subTest(name=name):
                    status = subprocess.run(
                        ["git", "-c", "core.excludesFile=/dev/null", "check-ignore", "--no-index", "-q", name],
                        cwd=work).returncode
                    self.assertEqual(status, 0 if name in ignored else 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
