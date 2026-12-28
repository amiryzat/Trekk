#!/usr/bin/env python3
"""Generate native icon resources from the shared vector artwork."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import tarfile
import urllib.request
import xml.etree.ElementTree as xml

folder = Path(__file__).resolve().parent
root = folder.parent
android = root / "Android/app/src/main"
ios = root / "Trekk/Assets.xcassets"
version = "3.62.0"
package_url = f"https://registry.npmjs.org/@tabler/icons/-/icons-{version}.tgz"
sha512 = "1809ddf7cf59767fd5b1d75d8b6a93c8c62b02309c764536f9699cb7660253854e2446d83b47f88db2b61a7b902ec08509ecdc4d5fc81dede8f16b5e54d8124a"
namespace = "http://www.w3.org/2000/svg"

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--fetch", action="store_true", help="Import missing vectors from the pinned upstream package.")
parser.add_argument("--check", action="store_true", help="Check that native resources match the registry and vectors.")
args = parser.parse_args()


def read_registry():
    entries = {}
    drawables = set()
    for line in (folder / "registry.tsv").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        symbol, vector, names = line.split("|")
        aliases = names.split() or ["glyph_" + re.sub("[^a-z0-9]+", "_", symbol.lower())]
        if symbol in entries or any(name in drawables for name in aliases):
            raise SystemExit(f"Duplicate icon in registry: {line}")
        if "/" not in vector:
            vector = "outline/" + vector
        entries[symbol] = (vector, aliases)
        drawables.update(aliases)
    return entries


def write(path, value):
    if args.check:
        if not path.exists() or path.read_text() != value:
            raise SystemExit(f"Outdated icon resource: {path.relative_to(root)}")
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value)


def vector_drawable(svg):
    element = xml.fromstring(svg)
    if element.get("viewBox") != "0 0 24 24":
        raise SystemExit("Expected a 24 × 24 icon")
    lines = [
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
        '    android:width="24dp" android:height="24dp"',
        '    android:viewportWidth="24" android:viewportHeight="24">',
    ]
    for path in element:
        if path.tag != f"{{{namespace}}}path" or path.get("transform"):
            raise SystemExit("Unsupported SVG element")
        stroke = path.get("stroke", element.get("stroke", "none"))
        fill = path.get("fill", element.get("fill", "black"))
        if fill == stroke == "none":
            continue
        attrs = []
        if fill != "none":
            attrs.append('android:fillColor="#FFFFFFFF"')
            if path.get("fill-rule", element.get("fill-rule")) == "evenodd":
                attrs.append('android:fillType="evenOdd"')
        if stroke != "none":
            attrs.extend([
                'android:strokeColor="#FFFFFFFF"',
                f'android:strokeWidth="{path.get("stroke-width", element.get("stroke-width", "2"))}"',
                'android:strokeLineCap="round"',
                'android:strokeLineJoin="round"',
            ])
        lines.append(f'    <path android:pathData="{path.attrib["d"]}"')
        lines.extend(f"        {attr}" for attr in attrs)
        lines[-1] += " />"
    return "\n".join(lines + ["</vector>", ""])


registry = read_registry()
vectors = sorted({vector for vector, _ in registry.values()})
ios_names = {name: "trekk_" + name.replace("/", "_").replace("-", "_") for name in vectors}
if args.fetch:
    with urllib.request.urlopen(package_url, timeout=30) as response:
        package = response.read()
    if hashlib.sha512(package).hexdigest() != sha512:
        raise SystemExit("Tabler package integrity check failed")
    with tarfile.open(fileobj=io.BytesIO(package)) as archive:
        missing = [name for name in vectors if f"package/icons/{name}.svg" not in archive.getnames()]
        if missing:
            raise SystemExit("Missing upstream icons: " + ", ".join(missing))
        write(folder / "TABLER-LICENSE.txt", archive.extractfile("package/LICENSE").read().decode())
        for name in vectors:
            path = ios / (ios_names[name] + ".imageset") / "icon.svg"
            if not path.exists():
                write(path, archive.extractfile(f"package/icons/{name}.svg").read().decode())

license_text = (folder / "TABLER-LICENSE.txt").read_text()
write(root / "Trekk/Tabler-Icons-LICENSE.txt", license_text)
write(android / "assets/tabler-icons-license.txt", license_text)

drawables = {}
contents = {
    "images": [{"filename": "icon.svg", "idiom": "universal"}],
    "info": {"author": "xcode", "version": 1},
    "properties": {"preserves-vector-representation": True, "template-rendering-intent": "template"},
}
for name in vectors:
    imageset = ios / (ios_names[name] + ".imageset")
    svg = (imageset / "icon.svg").read_text()
    write(imageset / "Contents.json", json.dumps(contents, indent=2) + "\n")
    drawables[name] = vector_drawable(svg)

swift = ["// Generated by icons/generate.py.", "enum SharedIcon {", "    static let names: [String: String] = ["]
kotlin = [
    "// Generated by icons/generate.py.", "package com.amiryzat.trekk.ui", "", "import com.amiryzat.trekk.R", "",
    "internal val sharedIcons = mapOf(",
]
for symbol, (vector, aliases) in registry.items():
    swift.append(f'        "{symbol}": "{ios_names[vector]}",')
    kotlin.append(f'    "{symbol}" to R.drawable.ic_{aliases[0]},')
    for alias in aliases:
        write(android / f"res/drawable/ic_{alias}.xml", drawables[vector])
write(root / "Trekk/Features/SharedIconNames.swift", "\n".join(swift + ["    ]", "}", ""]))
write(android / "java/com/amiryzat/trekk/ui/SharedIconNames.kt", "\n".join(kotlin + [")", ""]))
