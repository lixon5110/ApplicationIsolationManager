#!/usr/bin/env python3
"""Read-only comparison of an AIM export with local Computer Use settings."""
import argparse
import re
import sys
from pathlib import Path

if sys.version_info < (3, 11):
    sys.exit("需要 Python 3.11 或更新版本。")
import tomllib


class InvalidPolicy(ValueError):
    pass


def read_rules(path, *, fragment):
    with path.open("rb") as stream:
        config = tomllib.load(stream)
    policy = config.get("computer_use")
    if not isinstance(policy, dict):
        raise InvalidPolicy("缺少 computer_use 表。")
    mac = policy.get("macos")
    if not isinstance(mac, dict) or not isinstance(mac.get("bundle_ids"), dict):
        raise InvalidPolicy("缺少 computer_use.macos.bundle_ids 表。")
    if fragment and (set(config) != {"computer_use"} or
                     set(policy) - {"macos", "default_app_access"} or
                     set(mac) != {"bundle_ids"}):
        raise InvalidPolicy("规则片段中出现其他字段。请使用助手单独导出的文件。")
    fallback = policy.get("default_app_access")
    if fallback not in (None, "allow", "deny") or (fragment and fallback == "allow"):
        raise InvalidPolicy("无法核对默认访问规则。")
    rules = mac["bundle_ids"]
    seen = set()
    for key, value in rules.items():
        if not re.fullmatch(r"[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)+", key) or len(key) > 255:
            raise InvalidPolicy("标识符无效。检查带点的键是否使用了引号。")
        if key.lower() in seen or value not in ("deny", "allow"):
            raise InvalidPolicy("发现重复的标识符或无效规则值。")
        seen.add(key.lower())
    if fragment:
        if "deny" not in rules.values():
            raise InvalidPolicy("规则片段必须有明确的拒绝目标。")
        if (fallback == "deny") != ("allow" in rules.values()):
            raise InvalidPolicy("严格模式和允许例外不匹配。")
    return fallback, rules


def verify(fragment, config=None):
    fallback, expected = read_rules(fragment, fragment=True)
    if config is None:
        return
    current, actual = read_rules(config, fragment=False)
    if any(actual.get(key) != decision for key, decision in expected.items()):
        raise InvalidPolicy("存在缺失或不一致的精确规则，请检查标识符大小写和规则值。")
    if fallback == "deny":
        if current != "deny":
            raise InvalidPolicy("严格模式缺少默认拒绝。")
        if any(value == "allow" and key not in expected for key, value in actual.items()):
            raise InvalidPolicy("严格模式下存在额外允许项，请复核。")
    elif current == "deny":
        raise InvalidPolicy("文件中已有默认拒绝，其他应用可能受影响。")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fragment", type=Path, help="助手导出的 TOML 片段")
    parser.add_argument("--config", type=Path, help="可选，用户手动合并后的配置文件")
    args = parser.parse_args()
    try:
        verify(args.fragment, args.config)
    except InvalidPolicy as issue:
        print(issue, file=sys.stderr)
        return 1
    except (OSError, ValueError, RecursionError):
        print("文件无法读取或 TOML 格式错误，请检查重复表和重复键。", file=sys.stderr)
        return 2
    print("指定文件包含预期规则。" if args.config else "片段格式正确，尚未与配置比对。")
    print("仅核对文件内容，未验证客户端加载、策略优先级或 Skydive 行为。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
