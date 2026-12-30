#!/usr/bin/env python3
"""Builds the website from site/ into a folder.

Usage: build_site.py <output folder> [--version 0.3.3]

The version is the one the download button gets. Without it, the one in VERSION.
"""
import argparse
import datetime
import html
import json
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
REPO = "https://github.com/chenghsj/Dockit"
BASE = "https://chenghsj.github.io/Dockit/"
# What the page loads, beside the app's icon and its screenshots, which are the ones in docs/.
FILES = ["style.css", "dark.css", "theme.js", "dock.js", "boat.js", "bird.js", "lake.js", "lake.webp",
         "lake-narrow.webp", "lake-night.webp", "lake-narrow-night.webp", "social.jpg"]


def plain(text):
    """The text of a piece of the page, without its tags."""
    return html.unescape(re.sub(r"<[^>]+>", "", text)).strip()


def structured_data(page, version):
    """What the page says, in the form search engines and AI tools read: the app, and its questions and answers.

    The questions are taken from the page, so the two always say the same.
    """
    description = re.search(r'<meta name="description" content="([^"]*)"', page).group(1)
    questions = re.findall(r"<summary>(.*?)<svg.*?</summary>\s*<p>(.*?)</p>", page, re.S)
    if not questions:
        raise ValueError("The page has no questions to describe.")
    data = {
        "@context": "https://schema.org",
        "@graph": [
            {
                "@type": "SoftwareApplication",
                "@id": BASE + "#app",
                "name": "Dockit",
                "description": html.unescape(description),
                "url": BASE,
                "image": BASE + "assets/icon.png",
                "screenshot": [BASE + "assets/screenshots/arrange.png", BASE + "assets/screenshots/separators.png"],
                "applicationCategory": "UtilitiesApplication",
                "operatingSystem": "macOS 14 or later",
                "softwareVersion": version,
                "downloadUrl": f"{REPO}/releases/download/v{version}/Dockit-{version}.dmg",
                "releaseNotes": f"{REPO}/releases",
                "license": f"{REPO}/blob/main/LICENSE",
                "isAccessibleForFree": True,
                "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
                "sameAs": [REPO],
            },
            {
                "@type": "FAQPage",
                "@id": BASE + "#questions",
                "mainEntity": [
                    {"@type": "Question", "name": plain(question),
                     "acceptedAnswer": {"@type": "Answer", "text": plain(answer)}}
                    for question, answer in questions
                ],
            },
        ],
    }
    # "</" would end the script the data is in.
    return json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")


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
    page = page.replace("{{structured_data}}", structured_data(page, version)).replace("{{version}}", version)
    (output / "index.html").write_text(page, encoding="utf-8")
    # The same in plain text, for AI tools that look for it.
    summary = (SITE / "llms.txt").read_text(encoding="utf-8").replace("{{version}}", version)
    (output / "llms.txt").write_text(summary, encoding="utf-8")
    today = datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    (output / "sitemap.xml").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        f"  <url><loc>{BASE}</loc><lastmod>{today}</lastmod></url>\n"
        "</urlset>\n", encoding="utf-8")
    print(f"Built the page for version {version} in {output}")


if __name__ == "__main__":
    main()
