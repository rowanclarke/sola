#!/usr/bin/env python3
"""Generate English CLDR display names for language filter UI.

Downloads CLDR JSON data and writes assets/language_display_names_en.json.
The output is intentionally app-facing: plain maps for base languages, compound
locale names, regions, and scripts.
"""

import argparse
import json
import os
import urllib.request
from datetime import datetime, timezone


CLDR_BASE_URL = "https://raw.githubusercontent.com/unicode-org/cldr-json/main/cldr-json/cldr-localenames-full/main/en"
DEFAULT_OUTPUT = os.path.join("assets", "language_display_names_en.json")


def fetch_cldr_file(name):
    url = f"{CLDR_BASE_URL}/{name}.json"
    req = urllib.request.Request(url, headers={"User-Agent": "sola-cldr-generator/1.0"})
    with urllib.request.urlopen(req, timeout=30) as response:
        return json.load(response), url


def locale_display_names(data, key):
    return data["main"]["en"]["localeDisplayNames"][key]


def is_plain_key(key):
    return "-alt-" not in key and "-menu-" not in key


def split_languages(values):
    languages = {}
    locales = {}

    for key, value in values.items():
        if not is_plain_key(key):
            continue
        if "-" in key:
            locales[key] = value
        else:
            languages[key] = value

    return dict(sorted(languages.items())), dict(sorted(locales.items()))


def clean_plain_map(values):
    return dict(sorted((key, value) for key, value in values.items() if is_plain_key(key)))


def clean_scripts(values):
    scripts = {}
    for key, value in values.items():
        if key.endswith("-alt-stand-alone"):
            scripts[key.removesuffix("-alt-stand-alone")] = value
        elif is_plain_key(key) and key not in scripts:
            scripts[key] = value
    return dict(sorted(scripts.items()))


def build_dataset():
    languages_data, languages_url = fetch_cldr_file("languages")
    territories_data, territories_url = fetch_cldr_file("territories")
    scripts_data, scripts_url = fetch_cldr_file("scripts")

    languages, locales = split_languages(locale_display_names(languages_data, "languages"))

    return {
        "metadata": {
            "locale": "en",
            "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "sources": [languages_url, territories_url, scripts_url],
        },
        "languages": languages,
        "locales": locales,
        "regions": clean_plain_map(locale_display_names(territories_data, "territories")),
        "scripts": clean_scripts(locale_display_names(scripts_data, "scripts")),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        default=DEFAULT_OUTPUT,
        help=f"Output JSON path. Defaults to {DEFAULT_OUTPUT}",
    )
    args = parser.parse_args()

    dataset = build_dataset()
    os.makedirs(os.path.dirname(args.output), exist_ok=True)
    with open(args.output, "w", encoding="utf-8") as handle:
        json.dump(dataset, handle, indent=2, ensure_ascii=False, sort_keys=True)
        handle.write("\n")

    print(
        "Wrote {output}: {languages} languages, {locales} locales, "
        "{regions} regions, {scripts} scripts".format(
            output=args.output,
            languages=len(dataset["languages"]),
            locales=len(dataset["locales"]),
            regions=len(dataset["regions"]),
            scripts=len(dataset["scripts"]),
        )
    )


if __name__ == "__main__":
    main()
