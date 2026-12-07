#!/usr/bin/env python3
"""L10N-ES: writes the String Catalogs (.xcstrings) for the app, the timer
widget and the share extension from the Swift sources plus es.tsv /
es_plurals.tsv, and the App Shortcuts and InfoPlist catalogs.

    python3 Tools/l10n/build_catalogs.py          # rewrite the catalogs
    python3 Tools/l10n/check_catalogs.py          # verify (CI / before commit)

Xcode keeps the catalogs in sync on its own when it builds (it adds new keys
and marks removed ones stale); this script is how they were first filled in,
and how to refill them from the .tsv files after editing translations."""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import swift_strings  # noqa: E402

TARGETS = {
    "App/Resources/Localizable.xcstrings": ["App/Sources/App", "Shared"],
    "TimerWidget/Resources/Localizable.xcstrings": ["TimerWidget/Sources", "Shared"],
    "ShareExtension/Resources/Localizable.xcstrings": ["ShareExtension/Sources"],
}
SHORTCUTS = ("App/Resources/AppShortcuts.xcstrings", "App/Sources/App/Intents/CleaverShortcuts.swift")
INFOPLIST = "App/Resources/InfoPlist.xcstrings"

# Info.plist strings (project.yml). The display name stays "Cleaver Kitchen".
INFOPLIST_ES = {
    "CFBundleDisplayName": ("Cleaver Kitchen", "Cleaver Kitchen", "App name on the Home Screen; not translated"),
    "NSSiriUsageDescription": (
        "Siri adds items to your Cleaver Kitchen shopping list and reads it back when you ask.",
        "Siri agrega artículos a tu lista de compras de Cleaver Kitchen y te la lee cuando se lo pides.",
        "Siri permission prompt"),
    "NSSpeechRecognitionUsageDescription": (
        "Cleaver Kitchen uses speech recognition for hands-free cooking mode controls like “next” and “start timer.”",
        "Cleaver Kitchen usa el reconocimiento de voz para controlar el Modo cocina sin las manos, con órdenes como “siguiente” y “temporizador”.",
        "Speech recognition permission prompt"),
    "NSMicrophoneUsageDescription": (
        "Cleaver Kitchen uses the microphone for hands-free cooking mode voice controls.",
        "Cleaver Kitchen usa el micrófono para el control por voz del Modo cocina sin las manos.",
        "Microphone permission prompt"),
    "NSCameraUsageDescription": (
        "Cleaver Kitchen uses the camera to import recipes from cookbook pages and handwritten cards.",
        "Cleaver Kitchen usa la cámara para importar recetas de páginas de libros de cocina y tarjetas escritas a mano.",
        "Camera permission prompt"),
    "NSPhotoLibraryUsageDescription": (
        "Cleaver Kitchen imports recipes from photos you choose from your library.",
        "Cleaver Kitchen importa recetas de las fotos que eliges de tu fototeca.",
        "Photo library permission prompt"),
}

# Spanish App Shortcut phrases. Each must keep ${applicationName}; parameter
# phrases keep their ${param}. Keys are the English phrases.
SHORTCUTS_ES = {
    "What's for dinner in ${applicationName}": ["Qué hay de cenar en ${applicationName}"],
    "Ask ${applicationName} what's for dinner": ["Pregúntale a ${applicationName} qué hay de cenar"],
    "Start cooking ${recipe} with ${applicationName}": ["Empezar a cocinar ${recipe} con ${applicationName}"],
    "Cook ${recipe} in ${applicationName}": ["Cocinar ${recipe} en ${applicationName}"],
    "Add ${item} to my ${applicationName} list": ["Agrega ${item} a mi lista de ${applicationName}"],
    "Add ${item} to my shopping list in ${applicationName}": ["Agrega ${item} a mi lista de compras en ${applicationName}"],
    "Add to my ${applicationName} list": ["Agregar a mi lista de ${applicationName}"],
    "Add to my shopping list in ${applicationName}": ["Agregar a mi lista de compras en ${applicationName}"],
    "Add to the ${applicationName} shopping list": ["Agregar a la lista de compras de ${applicationName}"],
    "${applicationName} add to list": ["${applicationName} agregar a la lista"],
    "What's on my ${applicationName} list": ["Qué hay en mi lista de ${applicationName}"],
    "Read my ${applicationName} shopping list": ["Lee mi lista de compras de ${applicationName}"],
    "What's on my shopping list in ${applicationName}": ["Qué hay en mi lista de compras en ${applicationName}"],
    "Remove ${item} from my ${applicationName} list": ["Quita ${item} de mi lista de ${applicationName}"],
    "Check off ${item} in ${applicationName}": ["Marca ${item} en ${applicationName}"],
    "Remove from my ${applicationName} list": ["Quitar de mi lista de ${applicationName}"],
    "Remove items from my shopping list in ${applicationName}": ["Quitar artículos de mi lista de compras en ${applicationName}"],
    "${applicationName} remove from list": ["${applicationName} quitar de la lista"],
}


def read_tsv(name):
    rows = []
    with open(os.path.join(HERE, name), encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line.strip() or line.startswith("//"):
                continue
            rows.append(line.split("\t"))
    return rows


def translations():
    es = {}
    for row in read_tsv("es.tsv"):
        if len(row) != 2:
            raise SystemExit(f"es.tsv: bad line {row!r}")
        es[row[0]] = row[1]
    plurals = {}
    for row in read_tsv("es_plurals.tsv"):
        key, lang = row[0], row[1]
        if len(row) == 4:
            plurals.setdefault(key, {})[lang] = {"one": row[2], "other": row[3]}
        elif len(row) == 7:
            plurals.setdefault(key, {})[lang] = {"value": row[2], "name": row[3], "argNum": int(row[4]),
                                                  "one": row[5], "other": row[6]}
        else:
            raise SystemExit(f"es_plurals.tsv: bad line {row!r}")
    return es, plurals


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def plural_localization(spec, key):
    if "value" not in spec:
        return {"variations": {"plural": {"one": unit(spec["one"]), "other": unit(spec["other"])}}}
    fmt = "lld"
    return {
        "stringUnit": {"state": "translated", "value": spec["value"]},
        "substitutions": {
            spec["name"]: {
                "argNum": spec["argNum"],
                "formatSpecifier": fmt,
                "variations": {"plural": {"one": unit(spec["one"]), "other": unit(spec["other"])}},
            }
        },
    }


def collect(roots):
    keys = {}
    for path in swift_strings.swift_files([os.path.join(ROOT, r) for r in roots]):
        for r in swift_strings.extract_file(path):
            entry = keys.setdefault(r["key"], {"comments": [], "files": []})
            if r["comment"] and r["comment"] not in entry["comments"]:
                entry["comments"].append(r["comment"])
            entry["files"].append(os.path.relpath(path, ROOT))
    return keys


def build_catalog(keys, es, plurals):
    strings = {}
    missing = []
    for key in sorted(keys, key=lambda k: k.lower()):
        entry = {}
        if keys[key]["comments"]:
            entry["comment"] = keys[key]["comments"][0]
        locs = {}
        if key in plurals:
            for lang, spec in plurals[key].items():
                locs[lang] = plural_localization(spec, key)
        elif key in es:
            locs["es"] = unit(es[key])
        if "es" not in locs:
            missing.append(key)
        if locs:
            entry["localizations"] = dict(sorted(locs.items()))
        strings[key] = entry
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}, missing


def write_json(rel, data):
    path = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        # Xcode's own formatting: 2-space indent, " : " separators.
        text = json.dumps(data, ensure_ascii=False, indent=2, separators=(",", " : "))
        f.write(text + "\n")


def shortcuts_catalog():
    phrases = swift_strings.extract_phrases(os.path.join(ROOT, SHORTCUTS[1]))
    strings = {}
    missing = []
    for p in phrases:
        es = SHORTCUTS_ES.get(p["key"])
        if not es:
            missing.append(p["key"])
            continue
        strings[p["key"]] = {"localizations": {"es": {"stringSet": {"state": "translated", "values": es}}}}
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}, missing


def infoplist_catalog():
    strings = {}
    for key, (en, es, comment) in INFOPLIST_ES.items():
        strings[key] = {
            "comment": comment,
            "extractionState": "extracted_with_value",
            "localizations": {"en": unit(en), "es": unit(es)},
        }
    return {"sourceLanguage": "en", "strings": strings, "version": "1.0"}


def main():
    es, plurals = translations()
    problems = []
    total = set()
    for rel, roots in TARGETS.items():
        keys = collect(roots)
        catalog, missing = build_catalog(keys, es, plurals)
        write_json(rel, catalog)
        total |= set(keys)
        print(f"{rel}: {len(keys)} strings")
        problems += [f"{rel}: no Spanish for {k!r}" for k in missing]
    catalog, missing = shortcuts_catalog()
    write_json(SHORTCUTS[0], catalog)
    print(f"{SHORTCUTS[0]}: {len(catalog['strings'])} phrases")
    problems += [f"{SHORTCUTS[0]}: no Spanish for {k!r}" for k in missing]
    write_json(INFOPLIST, infoplist_catalog())
    print(f"{INFOPLIST}: {len(INFOPLIST_ES)} strings")
    print(f"{len(total)} distinct app/widget/extension strings")
    for p in problems:
        print("MISSING", p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
