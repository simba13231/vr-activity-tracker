#!/usr/bin/env python3
"""Add the Meta Quest launch markers to a decoded AndroidManifest.xml.

Godot's plain Android export (no Gradle) does not add these. Without them,
Horizon OS opens the APK as a flat 2D panel, not a VR app.

Adds:
  <uses-feature android:name="android.hardware.vr.headtracking" ... required="true">
  <category android:name="com.oculus.intent.category.VR"> in the launcher intent-filter
  <meta-data android:name="com.oculus.supportedDevices" ...>

Safe to run twice.
"""
import re
import sys

VR_CATEGORY = '<category android:name="com.oculus.intent.category.VR" />'
HEAD_TRACKING = ('<uses-feature android:name="android.hardware.vr.headtracking" '
                 'android:version="1" android:required="true" />')
SUPPORTED = ('<meta-data android:name="com.oculus.supportedDevices" '
             'android:value="quest2|questpro|quest3|quest3s" />')
FOCUS_AWARE = '<meta-data android:name="com.oculus.vr.focusaware" android:value="true" />'


def main(path: str) -> int:
    text = open(path, encoding="utf-8").read()
    changed = False

    if "com.oculus.intent.category.VR" not in text:
        # Put the marker next to LAUNCHER, inside the same intent-filter.
        pattern = r'([ \t]*)<category android:name="android.intent.category.LAUNCHER"\s*/>'
        match = re.search(pattern, text)
        if not match:
            print("error: no LAUNCHER category found", file=sys.stderr)
            return 1
        indent = match.group(1)
        text = re.sub(
            pattern,
            lambda m: m.group(0) + "\n" + indent + VR_CATEGORY,
            text,
            count=1,
        )
        changed = True

    if "android.hardware.vr.headtracking" not in text:
        text = text.replace("</manifest>", "    " + HEAD_TRACKING + "\n</manifest>", 1)
        changed = True

    if "com.oculus.supportedDevices" not in text:
        text = re.sub(
            r"(<application\b[^>]*>)",
            lambda m: m.group(1) + "\n        " + SUPPORTED + "\n        " + FOCUS_AWARE,
            text,
            count=1,
        )
        changed = True

    if changed:
        open(path, "w", encoding="utf-8").write(text)
        print("manifest patched")
    else:
        print("manifest already has the Quest markers")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
