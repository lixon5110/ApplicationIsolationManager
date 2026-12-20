#!/usr/bin/env python3
"""Check release file names, guide links, signed-bundle contents and locales."""
import argparse
import hashlib
import plistlib
import re
import struct
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = "SkydiveWeChatGuard"
AUTO = APP + "-AutoQuit"
TEST = APP + "-TestKit-arm64.zip"
RELEASE = "https://github.com/lixon5110/ApplicationIsolationManager/releases/latest/download/"
FILES = {f"{name}-arm64.{extension}" for name in (APP, AUTO) for extension in ("zip", "dmg")}
WINZIP = APP + "-Windows.zip"
SETUP = APP + "-Windows-Setup.exe"
WINDOWS = {WINZIP, SETUP, APP + "-Source.zip", "SHA256SUMS.txt"}
FILES.update(WINDOWS | {TEST})


def check(ok, message):
    if not ok:
        raise ValueError(message)


def guides():
    for guide in [folder / name for folder in (ROOT, ROOT / "Windows")
                  for name in ("README.md", "README.en.md")]:
        text = guide.read_text(encoding="utf-8")
        links = re.findall(r"\]\(([^)\n]+(?:\(\))?)\)", text)
        downloads = {url.removeprefix(RELEASE) for url in links if url.startswith(RELEASE)}
        expected = FILES if guide.parent == ROOT else WINDOWS
        check(downloads == expected, f"Incorrect asset links in {guide} {downloads ^ expected}")
        for url in links:
            if url.startswith(("https://", "#")):
                continue
            relative = Path(url.split("#")[0])
            check(not relative.is_absolute() and ".." not in relative.parts and (guide.parent / relative).is_file(),
                  f"Broken local link in {guide} {url}")
        check("actions/runs/" not in text, "Use stable release downloads in the guides")
    print("All four guides link to the expected downloads and local files")


def safe_archive(archive):
    check(archive.testzip() is None, "Corrupt archive")
    check(len(archive.namelist()) == len(set(archive.namelist())), "Duplicate archive entry")
    for name in archive.namelist():
        path = Path(name)
        check(not path.is_absolute() and ".." not in path.parts and "\\" not in name and ":" not in name,
              "Unsafe entry")


def windows(folder):
    # The hosted build additionally compares every installed file to the build output
    # and exercises signed-file checks, both installer languages and portable launch.
    root = ROOT / "Windows"
    prefix = APP + "/"
    documents = {"README.md", "README.en.md", "BOUNDARIES.md", "Tomlyn-LICENSE.txt",
                 "Examples/packaged.toml", "Examples/signed-desktop.toml", "Examples/strict.toml"}
    binaries = {APP + ".exe", APP + ".exe.config", "Guard.Core.dll", "Tomlyn.dll"}
    with zipfile.ZipFile(folder / WINZIP) as package:
        safe_archive(package)
        check(set(package.namelist()) == {prefix + n for n in documents | binaries},
              "Unexpected Windows ZIP contents")
        for name in documents:
            data = package.read(prefix + name).replace(b"\r\n", b"\n")
            check(data == (root / name).read_bytes().replace(b"\r\n", b"\n"), f"Stale Windows file {name}")
        config = ET.fromstring(package.read(prefix + APP + ".exe.config"))
        check(config.find("./startup/supportedRuntime").get("sku") == ".NETFramework,Version=v4.8",
              "Unexpected Windows runtime")
        exe = package.read(prefix + APP + ".exe")
        for binary in (exe, package.read(prefix + "Guard.Core.dll"), package.read(prefix + "Tomlyn.dll"),
                       (folder / SETUP).read_bytes()):
            offset, = struct.unpack_from("<I", binary, 60)
            check(binary.startswith(b"MZ") and binary[offset:offset + 4] == b"PE\0\0", "Invalid PE header")
        manifest = (root / "Desktop/app.manifest").read_bytes().replace(b"\r\n", b"\n").strip()
        check(manifest in exe.replace(b"\r\n", b"\n") and b'level="asInvoker" uiAccess="false"' in manifest,
              "Missing or elevated Windows manifest")
        for marker in (b"WinVerifyTrust", b"CloseMainWindow", b"QueryFullProcessImageNameW"):
            check(marker in exe, f"Missing Windows verification or normal close path {marker!r}")
        for marker in (b"TerminateProcess", b"SendInput", b"SetWindowsHookEx", b"CreateRemoteThread",
                       b"WriteProcessMemory", b"GuardViewTest", b"RunFixture", b"LaunchTests", b"RenderTargetBitmap"):
            check(marker not in exe, f"Unexpected Windows shipping symbol {marker!r}")
    print("Windows ZIP, executable, user-level manifest, documentation and installer headers verified")


def checksums(folder):
    lines = (folder / "SHA256SUMS.txt").read_text(encoding="ascii").splitlines()
    expected = [hashlib.sha256((folder / name).read_bytes()).hexdigest() + "  " + name
                for name in sorted(FILES - {"SHA256SUMS.txt"})]
    check(lines == expected, "Release checksums or filenames differ")
    print(f"Verified {len(expected)} release checksums")


def manager(folder, name):
    with zipfile.ZipFile(folder / (name + "-arm64.zip")) as package:
        safe_archive(package)
        root = name + ".app/Contents/"
        visible = [p for p in package.namelist() if not p.endswith("/") and not p.startswith("__MACOSX/")]
        check(all(p.startswith(root) for p in visible), "The installer should contain only the chosen app")
        content = {p: package.read(p) for p in visible}
        info = plistlib.loads(content[root + "Info.plist"])
        original = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
        check(info["CFBundleShortVersionString"] == original["CFBundleShortVersionString"], "Wrong release")
        check(info["CFBundleIdentifier"] == "local.aim.Manager" + (".AutoQuit" if name == AUTO else ""),
              "Wrong app identity")
        check(info["LSUIElement"] and info["LSMinimumSystemVersion"] == "26.0", "Wrong app settings")
        path = root + "MacOS/" + info["CFBundleExecutable"]
        binary = content[path]
        check(package.getinfo(path).external_attr >> 16 & 0o111, "Executable mode missing")
        check(struct.unpack_from("<II", binary) == (0xfeedfacf, 0x100000c), "Expected arm64")
        for marker in (b"WindowFixture", b"captureTestWindow", b"/usr/sbin/screencapture",
                       b"CGEventTapCreate", b"CGEventPostToPid", b"AXUIElementCreateApplication",
                       b"forceTerminate", b"CGRequestScreenCaptureAccess", b"ScreenCaptureKit.framework"):
            check(marker not in binary, f"Unexpected shipping symbol {marker!r}")
        for marker in (b"SecCodeCopyGuestWithAttributes", b"SecCodeCheckValidity", b"SecCertificateCopySubjectSummary",
                       b"SecStaticCodeCheckValidity", b"SecCodeCopyStaticCode"):
            check((marker in binary) == (name == AUTO), f"Unexpected identity validation path in {name}")
        for lang in ("en", "zh-Hans"):
            prefix = root + "Resources/" + lang + ".lproj/"
            strings = plistlib.loads(content[prefix + "Localizable.strings"])
            display = plistlib.loads(content[prefix + "InfoPlist.strings"])["CFBundleDisplayName"]
            check("Skydive" in display and ("Auto Quit" in display or "自动退出版" in display) == (name == AUTO),
                  "Incorrect localized app name")
            check(strings["弹窗提醒"] == ("Show reminder" if lang == "en" else "弹窗提醒"),
                  "Missing reminder translation")
            check("Esc" in strings["点 Stop 或在 1 秒内连按两次 Esc，停止当前操作。"] and
                  ("WeChat" if lang == "en" else "微信") in strings["打开微信前检查"],
                  "Missing safety instructions")
        check(content[root + "Resources/TOMLDecoder-LICENSE.md"] ==
              (ROOT / "Docs/TOMLDecoder-LICENSE.md").read_bytes(), "Missing license")
        check(content[root + "Resources/AIM.icns"].startswith(b"icns"), "Missing app icon")
        return content


def packages(folder):
    standard = manager(folder, APP)
    auto = manager(folder, AUTO)
    check(standard[APP + ".app/Contents/MacOS/" + APP] !=
          auto[AUTO + ".app/Contents/MacOS/" + APP + "AutoQuit"], "Editions must be separate builds")
    with zipfile.ZipFile(folder / TEST) as kit:
        safe_archive(kit)
        root = "ApplicationIsolationManager/"
        check(not any(AUTO + ".app/" in f for f in kit.namelist()), "Auto Quit leaked into the test kit")
        for name, data in standard.items():
            check(kit.read(root + name) == data, f"Test kit copy differs {name}")
        for app in ("AIM Control", "AIM Target"):
            check(root + app + ".app/Contents/Info.plist" in kit.namelist(), "Missing test application")
        files = [ROOT / n for n in ("README.md", "README.en.md", "Scripts/verify_policy.py")]
        for directory in ("Docs", "Examples"):
            files.extend(p for p in (ROOT / directory).rglob("*") if p.is_file() and not p.name.startswith("."))
        for path in files:
            check(kit.read(root + str(path.relative_to(ROOT))) == path.read_bytes(), f"Stale file {path.name}")
    for name in (APP, AUTO):
        with (folder / (name + "-arm64.dmg")).open("rb") as image:
            image.seek(-512, 2)
            check(image.read(4) == b"koly", "Missing UDIF disk image trailer")
    print("Both editions, languages, disk images and standard-only test kit verified")
    if (folder / WINZIP).exists() or (folder / SETUP).exists() or (folder / "SHA256SUMS.txt").exists():
        windows(folder)
    if (folder / "SHA256SUMS.txt").exists():
        checksums(folder)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifacts", type=Path, help="Directory containing DMG and ZIP builds")
    parser.add_argument("--windows", type=Path, help="Directory containing the Windows ZIP and installer")
    args = parser.parse_args()
    guides()
    if args.artifacts:
        packages(args.artifacts)
    if args.windows:
        windows(args.windows)
