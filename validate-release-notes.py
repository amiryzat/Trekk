#!/usr/bin/env python3
"""Check the release notes for the version about to be installed."""
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent
folder = root / "Trekk/ReleaseNotes"
platform = sys.argv[1]
if platform == "ios":
    project = (root / "Trekk.xcodeproj/project.xcproj").read_text()
    build = re.search(r'"CURRENT_PROJECT_VERSION"\s*:\s*"([^"]+)"', project)[1]
    version = re.search(r'"MARKETING_VERSION"\s*:\s*"([^"]+)"', project)[1]
else:
    gradle = (root / "Android/app/build.gradle.kts").read_text()
    build = int(re.search(r'versionCode\s*=\s*(\d+)', gradle)[1])
    version = re.search(r'versionName\s*=\s*"([^"]+)"', gradle)[1]

releases = json.loads((folder / "releases.json").read_text())
matches = [release for release in releases if release.get(platform + "Build") == build]
if len(matches) != 1 or matches[0].get(platform + "Version") != version:
    sys.exit(f"Expected one {platform} release note for version {version}, build {build}.")

release = matches[0]
sections = [release.get(key, []) for key in ("features", "improvements", "fixes")]
if not all(isinstance(section, list) and all(isinstance(item, str) and item.strip()
                                           for item in section) for section in sections):
    sys.exit("Release notes must contain lists of short user-facing descriptions.")
if not any(sections):
    sys.exit("Add the verified user-facing changes for this release.")
