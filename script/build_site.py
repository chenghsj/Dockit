#!/usr/bin/env python3
"""Builds the website from site/ into a folder.

Usage: build_site.py <output folder> [--version 0.3.3]

The version is the one the download button gets. Without it, the one in VERSION.
"""
import argparse
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
# What the page loads, beside the app's icon and its screenshots, which are the ones in docs/.
FILES = ["style.css", "dock.js", "lake.js", "lake.webp", "lake-narrow.webp"]


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("output", type=Path)
    parser.add_argument("--version", default=(ROOT / "VERSION").read_text().strip())
    arguments = parser.parse_args()
    version = arguments.version.lstrip("v")
    output = arguments.output

    if output.exists():
        shutil.rmtree(output)
    assets = output / "assets"
    assets.mkdir(parents=True)
    for name in FILES:
        shutil.copy(SITE / name, assets / name)
    shutil.copytree(SITE / "icons", assets / "icons")
    shutil.copy(ROOT / "docs" / "icon.png", assets / "icon.png")
    shutil.copytree(ROOT / "docs" / "screenshots", assets / "screenshots")

    page = (SITE / "template.html").read_text(encoding="utf-8")
    (output / "index.html").write_text(page.replace("{{version}}", version), encoding="utf-8")
    print(f"Built the page for version {version} in {output}")


if __name__ == "__main__":
    main()
