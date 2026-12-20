#!/usr/bin/env python3
"""Validate translations and build native .lproj resources for packaged apps."""
import json
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def unique(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("Duplicate translation key")
    return result


def localization_key(source):
    # Match Foundation's format placeholders for String(localized:).
    source = source.replace(r"\(deadline.formatted(date: .omitted, time: .shortened))", "%@")
    source = re.sub(r"\\\((?:[^()]*\.count|item\.instances|minutes|clicks)\)", "%lld", source)
    return re.sub(r"\\\([^()]*\)", "%@", source)


def read_translations():
    translations = json.loads((ROOT / "Resources/Translations.json").read_text(encoding="utf-8"),
                              object_pairs_hook=unique)
    profile_keys = {"Canary": set(), "Manager": set()}
    for source in (ROOT / "Sources").glob("*/*.swift"):
        keys = profile_keys["Canary" if source.parent.name == "AccessCanary" else "Manager"]
        for line in source.read_text(encoding="utf-8").splitlines():
            if line.lstrip().startswith("//"):
                continue
            for key in re.findall(r'"([^"]*[\u4e00-\u9fff][^"]*)"', line):
                keys.add(localization_key(key))
    expected = set.union(*profile_keys.values())
    if expected != set(translations):
        raise ValueError(f"Missing {expected - translations.keys()} or unused {translations.keys() - expected}")
    for key, value in translations.items():
        if not value.strip() or re.findall(r"%\w*[@d]", key) != re.findall(r"%\w*[@d]", value):
            raise ValueError(f"Check text and format placeholders for {key}")
    return translations, profile_keys


def compile_resources(destination, profile):
    table, profiles = read_translations()
    keys = profiles["Manager" if profile == "AutoQuit" else profile]
    for language in ["en", "zh-Hans"]:
        directory = destination / (language + ".lproj")
        directory.mkdir(parents=True, exist_ok=True)
        values = {key: table[key] if language == "en" else key for key in keys}
        (directory / "Localizable.strings").write_bytes(plistlib.dumps(values, fmt=plistlib.FMT_BINARY))
        if profile != "Canary":
            name = values["Skydive 微信守护"]
            if profile == "AutoQuit":
                name += " · Auto Quit" if language == "en" else " · 自动退出版"
            info = {"CFBundleName": name, "CFBundleDisplayName": name}
            (directory / "InfoPlist.strings").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    print(f"Verified and packaged {len(keys)} Chinese and English strings for {profile}")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] not in ("Canary", "Manager", "AutoQuit"):
        sys.exit("Usage: localize.py <app-resource-directory> Manager|AutoQuit|Canary")
    compile_resources(Path(sys.argv[1]), sys.argv[2])
