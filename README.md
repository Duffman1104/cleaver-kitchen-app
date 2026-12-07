# Cleaver Kitchen

Cleaver Kitchen is an iOS and iPad cooking app. Save a recipe, then actually cook it: hands-free steps, timers, and a plan that works backward from the time you want to serve.

- App Store: https://apps.apple.com/app/id6812535127
- Website: https://cleaverkitchen.com

This repository is a source snapshot of the app for evaluation. See [LICENSE](LICENSE).

## Features

- **Import recipes** from websites, photos, the share sheet, and the in-app browser.
- **Cooking Mode** walks you through a recipe one step at a time, hands-free.
- **Timers** are detected from step text. Several can run at once, with a Live Activity on the Lock Screen and Dynamic Island.
- **Cook Together** plans a multi-dish meal. It works backward from your serve time and tells you when to start each step. Free for 2 dishes; Cleaver Pro unlocks 3 or more.
- **Meal Plan** for the week or the month.
- **Shopping list** merges ingredients across recipes and groups them by aisle.
- **Tags** to organize your library.
- **Sharing** for recipes and Cook Together plans.
- **Spanish** localization ships alongside English.

## Project layout

The app is built with SwiftUI and SwiftData. The Xcode project is generated from `project.yml` (XcodeGen). Targets:

| Target | Role |
|---|---|
| **App** | SwiftUI app: library, import, Cooking Mode, Cook Together, Meal Plan, shopping list, settings |
| **Core** | Swift package with the models, importers, parsers, planning, and tests — no UI |
| **ShareExtension** | Share-sheet import |
| **TimerWidget** | Live Activity and widgets |

This snapshot is version 2.6.0 (build 38). It supports iPhone and iPad, with a minimum of iOS 17.

## Build

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate    # writes Cleaver.xcodeproj from project.yml
open Cleaver.xcodeproj
```

`Cleaver.xcodeproj` and the generated Info.plist / entitlements files are gitignored. Edit `project.yml`, then run `xcodegen generate` again after target or source-list changes.

Run the Core package tests without opening Xcode:

```bash
swift test --package-path Core
```

UI screenshot tests write to a temporary `cleaver-screenshots` folder unless you set a shots-directory environment variable (for example `SHOTS_DIR` or `COOK_SHOTS_DIR`).

## License

Copyright © 2026 Cleaver Kitchen. All rights reserved. The source in this repository is viewable for evaluation only. See [LICENSE](LICENSE).
