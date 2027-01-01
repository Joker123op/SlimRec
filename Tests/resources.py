#!/usr/bin/env python3
"""Check the source and localized resources before building SlimRec."""
import collections
import json
import plistlib
from pathlib import Path
import re
import struct
import subprocess
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "Resources"
SRC = ROOT / "Sources" / "SlimRec"
LANGUAGES = ("en", "zh-Hans", "zh-Hant")


def table(lang, name="Localizable"):
    path = RES / (lang + ".lproj") / (name + ".strings")
    keys = re.findall(r'^("(?:[^"\\]|\\.)*")\s*=', path.read_text(), re.MULTILINE)
    duplicates = [k for k, count in collections.Counter(keys).items() if count > 1]
    if duplicates:
        raise ValueError(f"Duplicate keys in {path.name} for {lang}: {duplicates}")
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))


class ResourceTests(unittest.TestCase):
    def test_metadata(self):
        app = plistlib.loads((RES / "Info.plist").read_bytes())
        code = (SRC / "Core" / "Version.swift").read_text()
        for field, name in [("CFBundleShortVersionString", "version"), ("CFBundleVersion", "build"),
                            ("CFBundleIdentifier", "bundleIdentifier")]:
            self.assertIn(f'let {name} = "{app[field]}"', code)
        self.assertIn("GNU AFFERO GENERAL PUBLIC LICENSE", (ROOT / "LICENSE").read_text())
        self.assertIn(app["CFBundleShortVersionString"], (ROOT / "NOTICE.md").read_text())

    def test_identity(self):
        app = plistlib.loads((RES / "Info.plist").read_bytes())
        name = app["CFBundleName"]
        self.assertEqual(name, "SlimRec")
        self.assertEqual(app["CFBundleDisplayName"], name)
        self.assertEqual(app["CFBundleExecutable"], name)
        self.assertEqual(app["CFBundleIdentifier"], "io.github.joker123op.slimrec")
        self.assertIn(f'let appName = "{name}"', (SRC / "Core/Version.swift").read_text())
        for lang in LANGUAGES:
            strings = table(lang)
            for key in ("About SlimRec", "Quit SlimRec", "SlimRec Settings"):
                self.assertIn(name, strings[key], (lang, key))
            self.assertIn("QuickRecorder", strings["SlimRec About Description"])
            for text in table(lang, "InfoPlist").values():
                self.assertIn(name, text, lang)

    def test_icon_assets(self):
        app = plistlib.loads((RES / "Info.plist").read_bytes())
        self.assertEqual(app["CFBundleIconName"], app["CFBundleIconFile"])
        icon = RES / app["CFBundleIconName"]
        header = icon.with_suffix(".png").read_bytes()[:26]
        self.assertEqual(header[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(header[12:16], b"IHDR")
        self.assertEqual(struct.unpack(">IIBB", header[16:26]), (1024, 1024, 8, 6))
        vector = ET.parse(icon.with_suffix(".svg")).getroot()
        self.assertEqual(vector.get("viewBox"), "0 0 1024 1024")
        self.assertEqual({node.get("fill").upper() for node in vector.iter() if node.get("fill")},
                         {"#000000", "#FFFFFF"})

    def test_strings(self):
        en = table("en")
        source = "\n".join(p.read_text() for p in SRC.rglob("*.swift"))
        strings = re.findall(r'("(?:[^"\\]|\\.)*")\.local\b', source)
        keys = {json.loads(s) for s in strings if "\\(" not in s}
        self.assertEqual(keys - en.keys(), set())
        for lang in LANGUAGES:
            localized = table(lang)
            self.assertEqual(set(localized), set(en), lang)
            for key in en:
                self.assertTrue(localized[key].strip(), (lang, key))
                tokens = r"%(?:\d+\$)?(?:\.\d+)?(?:@|[dfiu])"
                self.assertEqual(re.findall(tokens, en[key]), re.findall(tokens, localized[key]), (lang, key))

    def test_bitrate_labels(self):
        for lang, term in [("zh-Hans", "码率"), ("zh-Hant", "位元率")]:
            strings = table(lang)
            self.assertNotEqual(strings["Custom Bitrate"], strings["Custom"], lang)
            self.assertIn(term, strings["Custom Bitrate"], lang)

    def test_permission_descriptions(self):
        info = plistlib.loads((RES / "Info.plist").read_bytes())
        keys = {key for key in info if key.endswith("UsageDescription")}
        for lang in LANGUAGES:
            strings = table(lang, "InfoPlist")
            self.assertEqual(set(strings), keys, lang)
            self.assertTrue(all(strings.values()))

    def test_shell_syntax(self):
        for file in ("build_app.sh", "package_dmg.sh", "Scripts/sdk-path.sh",
                     "Scripts/release-signing.sh", "Scripts/check-update.sh", "一键签名打包.command"):
            subprocess.run(["/bin/bash", "-n", str(ROOT / file)], check=True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
