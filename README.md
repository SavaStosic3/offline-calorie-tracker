<div align="center">

<img src="docs/icon.png" width="112" alt="Forkstead app icon: a fork and knife inside a progress ring">

# Forkstead

**An offline calorie and nutrition tracker for iPhone, with no account.**

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-E8590C) ![SwiftUI](https://img.shields.io/badge/SwiftUI-no%20dependencies-E8590C) [![MIT license](https://img.shields.io/badge/license-MIT-E8590C)](LICENSE)

<img src="docs/diary.webp" width="205" alt="The diary: a day's calories, macros and meals against their targets"> <img src="docs/recipes.webp" width="205" alt="The recipes, each with a photo, calories and protein per serving"> <img src="docs/groceries.webp" width="205" alt="The grocery list, with ingredients added up across recipes"> <img src="docs/trends.webp" width="205" alt="Trends over 30 days, in dark mode">

<img src="docs/widgets.webp" width="205" alt="Home Screen widgets: calories left today, each meal, potassium, and one tap to add dinner"> <img src="docs/widgets-more.webp" width="205" alt="More widgets: this week's calories, search, scan and quick add, and the grocery list"> <img src="docs/lock-screen.webp" width="205" alt="Lock Screen widgets: calories and macros left, scan a barcode, and protein">

</div>

Forkstead is an open-source food diary. Scan a barcode, search a food or log a recipe, and see your calories, macros,
vitamins and minerals against your own targets. Everything you log stays on your iPhone.

## Features

- **Fast logging.** Scan a barcode, search, pick a recent food, copy a meal or a whole day, or quick-add calories.
- **Label photos.** A product nobody has listed yet? Photograph its nutrition label and the numbers are filled in for you to check.
  The iPhone reads it by itself, so it works offline.
- **5,993 foods built in.** The Canadian Nutrient File works offline. Everyday foods have short names, such as "Chicken breast, cooked",
  and come first in a search. Packaged foods come from Open Food Facts.
- **A weight goal, if you want one.** Lose, maintain or gain at your own pace. Your calories and macros follow, and adjust as your weight and
  activity change in Apple Health.
- **27 nutrients.** Calories, macros, 7 minerals and 11 vitamins, each with a target you can change. Tap one to see the foods it came from.
- **Honest numbers.** A nutrient a food doesn't list counts as unknown, not zero.
- **Recipes.** Build your own, import one from a link or a pasted ingredient list, or start with the 16 included.
- **A cooking view.** One step at a time in large type, with the amounts that step needs, a timer for its times and a screen that stays on.
- **Grocery list.** Pick recipes and their ingredients are added up, ready to tick off.
- **Trends.** Averages, days on target, top sources and a chart, over any dates.
- **Widgets.** Today's calories and macros, one-tap logging, your week, any single nutrient, and a grocery list you can tick off,
  on the Home Screen and the Lock Screen.
- **Apple Health, if you want it.** Writes what you eat, and reads your active calories and weight.
- **Looks the way you like.** Ten themes, from plain iOS in one of eight highlight colors to a smoothie that fills up and a kitchen scale, each light, dark or like your iPhone. The Home Screen widgets follow along. Large text and VoiceOver work too.

## Privacy

There is no account, no server, no ads and no tracking. The app goes online only when you ask it to:

| When you | It contacts | And sends |
|---|---|---|
| Scan a barcode you haven't saved | Open Food Facts | The barcode |
| Search packaged foods | Open Food Facts | Your search words and your iPhone's region |
| Import a recipe from a link | That website | A request for the page |

The App Store version also asks Apple whether you've started the free trial or bought the app.

Your log is kept in plain JSON files in the app and in your iPhone's own backups. Deleting the app
deletes it from the phone. In **Settings → Your data** you can export everything as one file and load it back later or on a new
phone. You can also export the log as a CSV spreadsheet. The [privacy policy](docs/privacy.md) has the details.

## Get started

You need a Mac with Xcode 26 or later, and an iPhone on iOS 17 or later. The App Store version is on its way: free for 7 days, then one
payment for life. A copy you build yourself from Xcode has no trial and nothing to buy.

1. **Get the code.** Clone or download this repository.
2. **Set up signing.** Make a file named `Local.xcconfig` beside `Config.xcconfig`. Git ignores it.

   ```
   PRODUCT_BUNDLE_IDENTIFIER = com.yourname.foodlog
   DEVELOPMENT_TEAM = ABCDE12345
   ```

   Your team ID is under Membership details at [developer.apple.com/account](https://developer.apple.com/account).
   A free Apple account works too, but the app then has to be reinstalled every 7 days.
3. **Run it.** Open `FoodLog.xcodeproj`, pick your iPhone and press Run.

To just try it, skip step 2 and pick a simulator. The simulator has no camera, so type a barcode instead of scanning it,
and choose a photo of a label instead of taking one.

## Good to know

- Targets start from a 2,000 kcal day and the recommended intakes used in Canada and the United States. Change any of them in
  Settings, where the sources are linked.
- Days already logged keep their numbers when you edit a food or recipe later.
- Recipe links work on sites that put a standard recipe description in the page and let apps read it. For the rest, paste
  the ingredient list. You check each ingredient before saving.
- A weight goal uses the Mifflin-St Jeor equation. When losing, it never goes below 1,200 kcal a day for women or 1,500 for men.
  It's an estimate for healthy adults.
- Apple Health gets the last 60 days, then each change as you make it.
- Label photos work with U.S., Canadian and most European labels in English or French. Flat, sharp and well lit reads best;
  a line it can't read stays empty.
- Nutrition data can be incomplete or wrong, and this app is not medical advice. Check the label when it matters.
- The project was called Food Log before version 1.1, and the code still uses that name.

See also the [website](https://savastosic3.github.io/offline-calorie-tracker/), [help and support](docs/support.md) and the [terms of use](docs/terms.md).

## Development

The app is SwiftUI with no outside packages. To check its logic on the Mac:

```bash
swiftc -o "$TMPDIR/foodlog-check" FoodLog/Logic.swift FoodLog/FoodFile.swift FoodLog/Files.swift FoodLog/LabelReader.swift FoodLog/Glance.swift FoodLog/Themes.swift scripts/check/main.swift && "$TMPDIR/foodlog-check"
```

| File | What's in it |
|---|---|
| `Logic.swift` | Foods, entries, recipes, targets, the weight goal, totals, search and recipe import, with no UI |
| `FoodFile.swift`, `cnf.json` | The built-in food list, made by `scripts/build_cnf.py`. The short names are in `scripts/simple_names.txt` |
| `FoodLogWidget/` | The widgets. They read the small copy of the log that `Glance.swift` saves for them |
| `LabelReader.swift` | Reading a nutrition label from a photo, with Apple's Vision framework |
| `FoodLogApp.swift`, `Files.swift`, `Store.swift` | The app's start, the files on the phone, exports, and the app's state |
| `Health.swift` | Reading from and writing to Apple Health |
| `Unlock.swift`, `Welcome.swift` | The free trial, the one-time purchase and the welcome page, in Release builds only |
| `Views.swift`, `AddViews.swift`, `RecipeViews.swift`, `CookView.swift`, `GroceryViews.swift`, `DashboardView.swift`, `NutrientViews.swift`, `PlanView.swift`, `SettingsView.swift`, `Style.swift` | The screens |
| `Themes.swift` | The themes' colors and fonts |
| `Shared.swift`, `Drawings.swift` | Colors, rings and bars the app and its widgets both draw with |
| `Look.swift` | Puts the chosen theme on the app's lists, titles and controls |

Comments that start with `ponytail:` mark a deliberate shortcut and say when to replace it.

Bug reports and pull requests are welcome. Please add a line to the check when you change the logic. GitHub runs the check and
a build on each pull request. Report security problems privately, with **Report a vulnerability** under the Security tab.

## Data and credits

- **Canadian Nutrient File 2026**, Health Canada. Contains information licensed under the
  [Open Government Licence – Canada](https://open.canada.ca/en/open-government-licence-canada).
- **[Open Food Facts](https://world.openfoodfacts.org)**, under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/).
  The app asks for its data as you use it; none of it is in this repository.
- **Recipe photos** from Unsplash, under the [Unsplash License](https://unsplash.com/license). They're listed in [docs/photos.md](docs/photos.md).

## License

The code is under the [MIT License](LICENSE). The food data and the recipe photos keep their own licenses, above.
Forkstead isn't affiliated with Health Canada, Open Food Facts or Apple. The days in the screenshots are made up.
