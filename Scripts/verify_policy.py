#!/usr/bin/env python3
"""Read-only comparison of an AIM export with local Computer Use settings."""
import argparse
import os
import re
import stat
import sys
from pathlib import Path

if sys.version_info < (3, 11):
    sys.exit("需要 Python 3.11 或更新版本。 Python 3.11 or later is required.")
import tomllib


class InvalidPolicy(ValueError):
    pass


def read_document(path):
    """Match the native reader's 1 MiB cap and regular-file requirement."""
    limit = 1_048_576
    descriptor = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW | os.O_CLOEXEC)
    with os.fdopen(descriptor, "rb") as stream:
        before = os.fstat(stream.fileno())
        if not stat.S_ISREG(before.st_mode) or before.st_size > limit:
            raise ValueError
        raw = stream.read(limit + 1)
        after = path.lstat()
        if (not os.path.samestat(before, after) or before.st_ctime_ns != after.st_ctime_ns
                or len(raw) != before.st_size or len(raw) > limit):
            raise ValueError
    document = tomllib.loads(raw.decode("utf-8"))
    # Keep the same conservative nesting limit as the native file review.
    pending = [(document, 0)]
    while pending:
        container, depth = pending.pop()
        if depth > 64:
            raise ValueError
        children = container.values() if isinstance(container, dict) else container
        pending.extend((child, depth + 1) for child in children if isinstance(child, (list, dict)))
    return document


def valid_windows(windows):
    """Check the shared configuration's shape without using Windows decisions on macOS."""
    if not isinstance(windows, dict) or set(windows) - {"aumids", "exes", "always_allowed_app_ids"}:
        return False
    apps = windows.get("aumids", {})
    if not isinstance(apps, dict) or any(value not in ("deny", "allow") for value in apps.values()):
        return False
    exes = windows.get("exes", [])
    if not isinstance(exes, list):
        return False
    for rule in exes:
        if (not isinstance(rule, dict) or set(rule) - {"publisher_name", "product_name", "binary_name", "access"}
                or not isinstance(rule.get("publisher_name"), str) or not isinstance(rule.get("product_name"), str)
                or not isinstance(rule.get("binary_name", ""), str) or rule.get("access") not in ("allow", "deny")):
            return False
    # The desktop app documents this list separately from its allow/deny policies.
    approvals = windows.get("always_allowed_app_ids", [])
    return isinstance(approvals, list) and all(isinstance(key, str) for key in approvals)


def read_rules(path, *, fragment):
    config = read_document(path)
    policy = config.get("computer_use")
    if not isinstance(policy, dict):
        raise InvalidPolicy("缺少 computer_use 表。 Missing computer_use table.")
    mac = policy.get("macos")
    if not isinstance(mac, dict) or not isinstance(mac.get("bundle_ids"), dict):
        raise InvalidPolicy("缺少 computer_use.macos.bundle_ids 表。 Missing computer_use.macos.bundle_ids table.")
    if fragment and (set(config) != {"computer_use"} or
                     set(policy) - {"macos", "default_app_access"} or
                     set(mac) != {"bundle_ids"}):
        raise InvalidPolicy("规则片段中出现其他字段。请使用助手单独导出的文件。 Unexpected fields. Use an unmodified export from AIM.")
    if (set(policy) - {"macos", "windows", "default_app_access"} or set(mac) - {"bundle_ids"}
            or not valid_windows(policy.get("windows", {}))):
        raise InvalidPolicy("请核对 Computer Use 字段与类型。 Check Computer Use keys and value types.")
    fallback = policy.get("default_app_access")
    if fallback not in (None, "allow", "deny") or (fragment and fallback == "allow"):
        raise InvalidPolicy("无法核对默认访问规则。 Invalid default access setting.")
    rules = mac["bundle_ids"]
    seen = set()
    for key, value in rules.items():
        if not re.fullmatch(r"[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)+", key) or len(key) > 255:
            raise InvalidPolicy("标识符无效。检查带点的键是否使用了引号。 Invalid bundle ID. Quote keys that contain dots.")
        if key.lower() in seen or value not in ("deny", "allow"):
            raise InvalidPolicy("发现重复的标识符或无效规则值。 Duplicate ID or invalid decision.")
        seen.add(key.lower())
    if fragment:
        if "deny" not in rules.values():
            raise InvalidPolicy("规则片段必须有明确的拒绝目标。 Include at least one explicit denial.")
        if (fallback == "deny") != ("allow" in rules.values()):
            raise InvalidPolicy("严格模式和允许例外不匹配。 Strict mode needs at least one allowed exception. Normal mode exports no exceptions.")
    return fallback, rules


def verify(fragment, config=None):
    fallback, expected = read_rules(fragment, fragment=True)
    if config is None:
        return
    current, actual = read_rules(config, fragment=False)
    if any(actual.get(key) != decision for key, decision in expected.items()):
        raise InvalidPolicy("存在缺失或不一致的精确规则，请检查标识符大小写和规则值。 Missing or different rules. Check capitalization and decisions.")
    if fallback == "deny":
        if current != "deny":
            raise InvalidPolicy("严格模式缺少默认拒绝。 Strict mode requires a default denial.")
        if any(value == "allow" and key not in expected for key, value in actual.items()):
            raise InvalidPolicy("严格模式下存在额外允许项，请复核。 Strict mode includes extra allowed apps.")
    elif current == "deny":
        raise InvalidPolicy("文件中已有默认拒绝，其他应用可能受影响。 Default deny is active. Other apps may be affected.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fragment", type=Path, help="助手导出的 TOML 片段 Exported TOML snippet")
    parser.add_argument("--config", type=Path, help="可选，用户手动合并后的配置文件 Optional configuration after merging the snippet")
    args = parser.parse_args()
    try:
        verify(args.fragment, args.config)
    except InvalidPolicy as issue:
        print(issue, file=sys.stderr)
        return 1
    except (OSError, ValueError, RecursionError):
        print("请选择不超过 1 MiB 的普通 TOML 文件，检查符号链接、重复表和重复键。 Choose a regular TOML file up to 1 MiB. Check symbolic links, duplicate tables and keys.", file=sys.stderr)
        return 2
    print("指定文件包含预期规则。 The selected file contains the expected rules." if args.config else "片段格式正确，尚未与配置比对。 Valid snippet. No configuration file was checked.")
    print("仅核对文件内容，未验证客户端加载、策略优先级或 Skydive 行为。 This check covers file contents only. Client loading, policy precedence and Skydive behavior remain unverified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
