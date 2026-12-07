#!/usr/bin/env python3
"""L10N-ES check: every String Catalog key has a Spanish translation, none is
missing from (or stale in) the catalogs, and placeholders match.

    python3 Tools/l10n/check_catalogs.py

Fails (exit 1) when:
  - a user-facing string in the Swift sources isn't in its target's catalog
    (run build_catalogs.py after adding it to es.tsv / es_plurals.tsv);
  - a catalog key no longer appears in the sources (stale);
  - a key has no "es" localization, or one that isn't "translated" or is empty;
  - the Spanish text's format specifiers (%@, %lld, …) don't match the key's;
  - an App Shortcut phrase loses ${applicationName} or a ${parameter};
  - an InfoPlist string has no Spanish.
Runs on macOS or Linux with plain Python 3."""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_catalogs as b  # noqa: E402
import swift_strings  # noqa: E402

SPEC = re.compile(r"%(?:(\d+)\$)?(#@\w+@|lld|ld|d|@|lf|f|arg|%)")


def specs(text):
    """Format specifiers as a sorted list of types (positions ignored)."""
    out = []
    for m in SPEC.finditer(text):
        kind = m.group(2)
        if kind == "%":
            continue
        out.append("#" if kind.startswith("#@") else kind)
    return sorted(out)


def load(rel):
    with open(os.path.join(b.ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def check_value(problems, where, key, loc):
    if "stringUnit" in loc:
        unit = loc["stringUnit"]
        if unit.get("state") != "translated" or not unit.get("value", "").strip():
            problems.append(f"{where}: {key!r} not translated")
            return
        value = unit["value"]
        if "substitutions" in loc:
            for name, sub in loc["substitutions"].items():
                if f"#@{name}@" not in value:
                    problems.append(f"{where}: {key!r} doesn't use substitution {name}")
                for form, v in sub.get("variations", {}).get("plural", {}).items():
                    text = v["stringUnit"]["value"]
                    if "%arg" not in text:
                        problems.append(f"{where}: {key!r} {name}.{form} has no %arg")
            # the count is the substitution; the rest must match
            expected = specs(key)
            got = specs(value)
            n_subs = got.count("#")
            got = [g for g in got if g != "#"]
            for _ in range(n_subs):
                for t in ("lld", "ld", "d"):
                    if t in expected:
                        expected.remove(t)
                        break
            if got != expected:
                problems.append(f"{where}: {key!r} placeholders {got} ≠ {expected}")
            return
        if specs(value) != specs(key):
            problems.append(f"{where}: {key!r} placeholders {specs(value)} ≠ {specs(key)}")
        return
    plural = loc.get("variations", {}).get("plural")
    if not plural or "other" not in plural:
        problems.append(f"{where}: {key!r} has no value")
        return
    for form, v in plural.items():
        unit = v.get("stringUnit", {})
        if unit.get("state") != "translated" or not unit.get("value", "").strip():
            problems.append(f"{where}: {key!r} plural {form} not translated")
        elif specs(unit["value"]) != specs(key):
            problems.append(f"{where}: {key!r} plural {form} placeholders {specs(unit['value'])} ≠ {specs(key)}")


def main():
    problems = []
    translated = 0
    for rel, roots in b.TARGETS.items():
        catalog = load(rel)
        if catalog.get("sourceLanguage") != "en":
            problems.append(f"{rel}: source language isn't en")
        strings = catalog["strings"]
        source = b.collect(roots)
        for key in source:
            if key not in strings:
                problems.append(f"{rel}: missing {key!r} (in {source[key]['files'][0]})")
        for key, entry in strings.items():
            # Xcode marks keys it no longer finds as "stale"; a key without an
            # extraction state is one this script wrote, so check it against
            # the sources. (Keys Xcode found that the script didn't are fine,
            # as long as they're translated.)
            state = entry.get("extractionState")
            if state == "stale" or (state is None and key not in source):
                problems.append(f"{rel}: stale {key!r} (no longer in the sources)")
            if entry.get("shouldTranslate") is False:
                continue
            locs = entry.get("localizations", {})
            if "es" not in locs:
                problems.append(f"{rel}: no Spanish for {key!r}")
                continue
            check_value(problems, f"{rel} [es]", key, locs["es"])
            if "en" in locs:
                check_value(problems, f"{rel} [en]", key, locs["en"])
            translated += 1

    rel = b.SHORTCUTS[0]
    phrases = {p["key"] for p in swift_strings.extract_phrases(os.path.join(b.ROOT, b.SHORTCUTS[1]))}
    strings = load(rel)["strings"]
    for key in phrases - set(strings):
        problems.append(f"{rel}: missing phrase {key!r}")
    for key in set(strings) - phrases:
        problems.append(f"{rel}: stale phrase {key!r}")
    for key, entry in strings.items():
        values = entry.get("localizations", {}).get("es", {}).get("stringSet", {}).get("values", [])
        if not values:
            problems.append(f"{rel}: no Spanish for {key!r}")
        params = sorted(re.findall(r"\$\{\w+\}", key))
        for v in values:
            if "${applicationName}" not in v:
                problems.append(f"{rel}: {v!r} must mention ${{applicationName}}")
            if sorted(re.findall(r"\$\{\w+\}", v)) != params:
                problems.append(f"{rel}: {v!r} parameters ≠ {params}")
        translated += 1

    rel = b.INFOPLIST
    for key, entry in load(rel)["strings"].items():
        es = entry.get("localizations", {}).get("es", {}).get("stringUnit", {})
        if es.get("state") != "translated" or not es.get("value"):
            problems.append(f"{rel}: no Spanish for {key}")
        translated += 1

    for p in problems:
        print("✘", p)
    print(f"{'FAILED' if problems else 'OK'}: {translated} catalog entries checked, {len(problems)} problems")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
