#!/usr/bin/env python3
"""Проверить модуль уведомлений в готовом APK по двум выводам Android aapt (#915)."""

import argparse
from pathlib import Path
import re
import sys


PLUGIN_KEY = "org.godotengine.plugin.v2.NotificationSchedulerPlugin"
PLUGIN_CLASS = "org.godotengine.plugin.notification.NotificationSchedulerPlugin"
RECEIVERS = (
    "org.godotengine.plugin.notification.NotificationReceiver",
    "org.godotengine.plugin.notification.CancelNotificationReceiver",
)
REQUIRED_PERMISSIONS = ("POST_NOTIFICATIONS", "RECEIVE_BOOT_COMPLETED")
FORBIDDEN_PERMISSIONS = (
    "SCHEDULE_EXACT_ALARM",
    "USE_EXACT_ALARM",
    "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
)
ELEMENT = re.compile(r"^( *)E: ([\w-]+)\b")
ANDROID_ATTRIBUTE = re.compile(
    r'^\s*A: (?:android:|http://schemas\.android\.com/apk/res/android:)'
    r'(name|value)(?:\(0x[0-9a-fA-F]+\))?="([^"]*)"'
)
ICON = re.compile(
    r"^\s*(?:spec )?resource 0x[0-9a-fA-F]+ +(?:[\w.]+:)?drawable/ic_default_notification(?=[:\s]|$)",
    re.MULTILINE,
)


def manifest_elements(text: str) -> list[tuple[str, str, dict[str, str]]]:
    """Элемент, его родитель и строковые атрибуты android:name/value в выводе xmltree."""
    elements: list[tuple[str, str, dict[str, str]]] = []
    stack: list[tuple[int, str]] = []
    for line in text.splitlines():
        if element := ELEMENT.match(line):
            indent, tag = len(element[1]), element[2]
            while stack and stack[-1][0] >= indent:
                stack.pop()
            parent = stack[-1][1] if stack else ""
            elements.append((tag, parent, {}))
            stack.append((indent, tag))
        elif elements and (attribute := ANDROID_ATTRIBUTE.match(line)):
            elements[-1][2][attribute[1]] = attribute[2]
    return elements


def problems(manifest: str, resources: str) -> list[str]:
    elements = manifest_elements(manifest)
    errors: list[str] = []
    receivers = {
        attrs.get("name") for tag, parent, attrs in elements
        if tag == "receiver" and parent == "application"
    }
    if not any(
        tag == "meta-data" and parent == "application"
        and attrs.get("name") == PLUGIN_KEY and attrs.get("value") == PLUGIN_CLASS
        for tag, parent, attrs in elements
    ):
        errors.append("в приложении не зарегистрирован модуль уведомлений")
    for receiver in RECEIVERS:
        if receiver not in receivers:
            errors.append(f"в приложении нет приёмника {receiver.rsplit('.', 1)[-1]}")
    permissions = {
        attrs.get("name") for tag, parent, attrs in elements
        if parent == "manifest" and (tag == "uses-permission" or tag.startswith("uses-permission-sdk-"))
    }
    for permission in REQUIRED_PERMISSIONS:
        if f"android.permission.{permission}" not in permissions:
            errors.append(f"нет разрешения {permission}")
    for permission in FORBIDDEN_PERMISSIONS:
        if f"android.permission.{permission}" in permissions:
            errors.append(f"лишнее разрешение {permission}")
    if not ICON.search(resources):
        errors.append("нет значка уведомления drawable/ic_default_notification")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path, help="вывод aapt dump xmltree APK AndroidManifest.xml")
    parser.add_argument("resources", type=Path, help="вывод aapt dump resources APK")
    parser.add_argument("--label", default="APK", help="вариант APK для журнала сборки")
    args = parser.parse_args()
    try:
        errors = problems(
            args.manifest.read_text(encoding="utf-8"),
            args.resources.read_text(encoding="utf-8"),
        )
    except (OSError, UnicodeError) as error:
        errors = [f"не удалось прочитать вывод aapt: {error}"]
    for error in errors:
        print(f"::error::{args.label}: {error}", file=sys.stderr)
    if errors:
        return 1
    print(f"{args.label}: модуль уведомлений, оба приёмника, значок и разрешения проверены")
    return 0


if __name__ == "__main__":
    sys.exit(main())
