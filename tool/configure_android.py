#!/usr/bin/env python3
"""
Configures AndroidManifest.xml and build.gradle(.kts) idempotently during CI builds:
- Sets Arabic app label ("دوحة الولاية")
- Adds internet, location, vibration, notification, boot, and exact-alarm permissions
- Adds flutter_local_notifications scheduled + boot receivers
- Enables core library desugaring (desugar_jdk_libs:2.1.4) and multiDex
Uses Python standard library only.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

PERMISSIONS = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.VIBRATE",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.SCHEDULE_EXACT_ALARM",
]

RECEIVERS_SNIPPET = """
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver
            android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
"""


def configure_manifest(manifest_path: Path) -> None:
    if not manifest_path.is_file():
        print(f"Manifest not found at {manifest_path}; skipping.")
        return

    text = manifest_path.read_text(encoding="utf-8")

    # 1. Arabic app label
    text = re.sub(
        r'android:label="[^"]*"',
        'android:label="دوحة الولاية"',
        text,
        count=1,
    )

    # 2. Missing permissions before <application
    missing_perms = [
        f'    <uses-permission android:name="{p}" />'
        for p in PERMISSIONS
        if f'android:name="{p}"' not in text
    ]
    if missing_perms:
        block = "\n".join(missing_perms) + "\n\n"
        text = re.sub(
            r"([ \t]*)<application\b",
            lambda m: block + m.group(1) + "<application",
            text,
            count=1,
        )

    # 3. Notification receivers inside <application>
    if "com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver" not in text:
        text = re.sub(
            r"([ \t]*)</application>",
            lambda m: RECEIVERS_SNIPPET + m.group(1) + "</application>",
            text,
            count=1,
        )

    manifest_path.write_text(text, encoding="utf-8")
    print(f"Updated {manifest_path}")


def _inject_in_block(text: str, block_name: str, snippet: str, marker: str) -> str:
    if marker in text:
        return text
    pattern = re.compile(rf"(\b{re.escape(block_name)}\s*\{{)")
    if pattern.search(text):
        return pattern.sub(rf"\1\n{snippet}", text, count=1)
    return text


def configure_gradle(app_dir: Path) -> None:
    kts_path = app_dir / "build.gradle.kts"
    groovy_path = app_dir / "build.gradle"

    if kts_path.is_file():
        text = kts_path.read_text(encoding="utf-8")
        text = _inject_in_block(
            text,
            "defaultConfig",
            "        multiDexEnabled = true",
            "multiDexEnabled",
        )
        text = _inject_in_block(
            text,
            "compileOptions",
            "        isCoreLibraryDesugaringEnabled = true",
            "isCoreLibraryDesugaringEnabled",
        )
        if "desugar_jdk_libs" not in text:
            dep_line = '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")'
            if re.search(r"\bdependencies\s*\{", text):
                text = re.sub(
                    r"(\bdependencies\s*\{)",
                    rf"\1\n{dep_line}",
                    text,
                    count=1,
                )
            else:
                text = text.rstrip() + f"\n\ndependencies {{\n{dep_line}\n}}\n"
        kts_path.write_text(text, encoding="utf-8")
        print(f"Updated {kts_path} (Kotlin DSL desugaring enabled)")
        return

    if groovy_path.is_file():
        text = groovy_path.read_text(encoding="utf-8")
        text = _inject_in_block(
            text,
            "defaultConfig",
            "        multiDexEnabled true",
            "multiDexEnabled",
        )
        text = _inject_in_block(
            text,
            "compileOptions",
            "        coreLibraryDesugaringEnabled true",
            "coreLibraryDesugaringEnabled",
        )
        if "desugar_jdk_libs" not in text:
            dep_line = "    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'"
            if re.search(r"\bdependencies\s*\{", text):
                text = re.sub(
                    r"(\bdependencies\s*\{)",
                    rf"\1\n{dep_line}",
                    text,
                    count=1,
                )
            else:
                text = text.rstrip() + f"\n\ndependencies {{\n{dep_line}\n}}\n"
        groovy_path.write_text(text, encoding="utf-8")
        print(f"Updated {groovy_path} (Groovy desugaring enabled)")
        return

    print(f"No build.gradle(.kts) found in {app_dir}; skipping.")


def main() -> int:
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(".")
    configure_manifest(root / "android" / "app" / "src" / "main" / "AndroidManifest.xml")
    configure_gradle(root / "android" / "app")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
