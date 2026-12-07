# Localization tools (L10N-ES)

Cleaver Kitchen ships in English (source) and Spanish (`es`, neutral Latin
American / US Spanish). Strings live in String Catalogs:

| Catalog | Target |
|---|---|
| `App/Resources/Localizable.xcstrings` | app (App/Sources/App + Shared) |
| `App/Resources/InfoPlist.xcstrings` | permission prompts (display name stays "Cleaver Kitchen") |
| `App/Resources/AppShortcuts.xcstrings` | Siri / Shortcuts phrases |
| `App/Resources/es.lproj/AppIntentVocabulary.plist` | SiriKit Lists examples |
| `TimerWidget/Resources/Localizable.xcstrings` | widget + Live Activity (TimerWidget/Sources + Shared) |
| `ShareExtension/Resources/Localizable.xcstrings` | share extension |

Spanish text is kept in `es.tsv` (one `English<TAB>Spanish` per line) and
`es_plurals.tsv` (plural variations, English and Spanish).

```sh
python3 Tools/l10n/build_catalogs.py   # rewrite the catalogs from the sources + .tsv
python3 Tools/l10n/check_catalogs.py   # fail if any key lacks Spanish, is stale, or has mismatched placeholders
```

Run `check_catalogs.py` before committing UI text. When you add a string:
add its Spanish to `es.tsv` (or `es_plurals.tsv` for counts), then run
`build_catalogs.py`. Xcode also keeps the catalogs in sync when it builds;
translate any new key it adds (state "new") the same way.

Copy rule (both languages): Cook Together never promises that dishes
"finish together". It works backward from the serve time and tells you when
to start each step ("trabaja hacia atrás desde la hora de servir y te dice
cuándo empezar cada paso").

Not localized on purpose: recipe text the user imports, Core's English
parsers (ingredients, timers, voice lists), DEBUG-only screenshot tooling,
and the English grocery words used as Siri suggestions.
