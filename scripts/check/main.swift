// Checks the app's logic on the Mac, with the real nutrient file. From the folder that holds FoodLog.xcodeproj:
//   swiftc -o "$TMPDIR/foodlog-check" FoodLog/Logic.swift FoodLog/FoodFile.swift FoodLog/Files.swift scripts/check/main.swift && "$TMPDIR/foodlog-check"
import Foundation

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "America/New_York")!
func at(_ h: Int, _ m: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: h, minute: m))! }

// Meals by time of day.
assert(Meal.at(at(7, 0), cal) == .breakfast)
assert(Meal.at(at(10, 30), cal) == .lunch)
assert(Meal.at(at(15, 0), cal) == .snack)
assert(Meal.at(at(18, 45), cal) == .dinner)
assert(Meal.at(at(23, 30), cal) == .snack && Meal.at(at(2, 0), cal) == .snack)

// Days.
assert(Day.string(at(23, 59), cal) == "2026-12-18")
assert(Day.add(14, to: "2026-12-18", cal) == "2027-01-01")
assert(Day.add(-18, to: "2026-12-18", cal) == "2026-11-30")

// Barcodes.
assert(normalizeBarcode("064100110115") == "0064100110115")   // UPC-A
assert(normalizeBarcode("3017620422003") == "3017620422003")
assert(normalizeBarcode(" 3017 6204 22003 ") == "3017620422003")
assert(normalizeBarcode("12345") == nil)

// Open Food Facts: grams per 100 g into our units.
let nutella = #"{"status":1,"code":"3017620422003","product":{"product_name":"Nutella","brands":"Ferrero, Nutella","serving_quantity":"15","serving_size":"1 tbsp (15 g)","nutriments":{"energy-kcal_100g":539,"proteins_100g":6.3,"fat_100g":30.9,"saturated-fat_100g":10.6,"sodium_100g":0.0428,"vitamin-d_100g":1.45833333333333e-06,"fiber_100g":0}}}"#
let f = OpenFoodFacts.parse(Data(nutella.utf8), code: "3017620422003")!
assert(f.ref == "food:3017620422003" && f.name == "Nutella" && f.brand == "Ferrero" && f.source == "off")
assert(f.per100["kcal"] == 539 && f.per100["sodium"] == 42.8 && f.per100["vitD"] == 1.458 && f.per100["fibre"] == 0)
assert(f.per100["iron"] == nil, "missing stays unknown")
assert(f.measures == [Measure(name: "1 tbsp (15 g)", grams: 15)])
assert(OpenFoodFacts.parse(Data(#"{"status":0,"code":"0064100110115"}"#.utf8), code: "0064100110115") == nil)
let bare = OpenFoodFacts.parse(Data(#"{"status":1,"product":{"brands":""}}"#.utf8), code: "123")!
assert(bare.name == "Product 123" && bare.per100.isEmpty && bare.brand == nil)
let hits = #"{"hits":[{"code":"0068100084665","product_name":"Peanut butter","brands":["xx:ONLY PEANUTS Kraft"],"serving_quantity":15.0,"serving_size":"1 tbsp (15 g)","nutriments":{"energy-kcal_100g":600,"proteins_100g":25}},{"code":"123","product_name":"No calories","nutriments":{}},{"code":"0068100084665","product_name":"Again","nutriments":{"energy-kcal_100g":1}}]}"#
let found = OpenFoodFacts.parseSearch(Data(hits.utf8))
assert(found.count == 1 && found[0].ref == "food:0068100084665" && found[0].brand == "ONLY PEANUTS Kraft", "no calories, or seen already: left out")
assert(found[0].per100 == ["kcal": 600, "protein": 25] && found[0].measures == [Measure(name: "1 tbsp (15 g)", grams: 15)])
assert(OpenFoodFacts.parseSearch(Data(#"{"errors":[]}"#.utf8)).isEmpty)
let kj = OpenFoodFacts.parse(Data(#"{"status":1,"product":{"nutriments":{"energy_100g":1000}}}"#.utf8), code: "1")!
assert(kj.per100["kcal"] == 239.006, "only kJ on the label")

// Correcting a saved food: the label's lines per serving, the rest kept.
let bar = Food(ref: "food:1", name: "Bar", per100: ["kcal": 450, "fat": 18, "iron": 3, "vitD": 2.5],
               measures: [Measure(name: "1 bar (40 g)", grams: 40), Measure(name: "1 box", grams: 200)], source: "off")
let fixed = bar.relabelled(["kcal": 200, "fat": 5], keys: ["kcal", "fat", "iron"], serving: Measure(name: "1 bar (50 g)", grams: 50))
assert(fixed.per100 == ["kcal": 400, "fat": 10, "vitD": 2.5], "iron cleared from the label is unknown; vitamin D stays")
assert(fixed.measures == [Measure(name: "1 bar (50 g)", grams: 50), Measure(name: "1 box", grams: 200)])

// Search.
let items = [
    SearchItem(ref: "cnf:1", name: "Eggnog, 4% to 8% M.F.", brand: nil, own: false),
    SearchItem(ref: "cnf:2", name: "Egg, chicken, whole, raw, fresh or frozen", brand: nil, own: false),
    SearchItem(ref: "cnf:3", name: "Bread, whole-wheat, commercial", brand: nil, own: false),
    SearchItem(ref: "food:9", name: "Sprouted grain bread", brand: "Silver Hills", own: true),
    SearchItem(ref: "cnf:4", name: "Crème fraîche", brand: nil, own: false),
]
assert(search("eggs", in: items).map(\.ref) == ["cnf:2", "cnf:1"])
assert(search("whole wheat bread", in: items).map(\.ref) == ["cnf:3"])
assert(search("bread", in: items).map(\.ref) == ["food:9", "cnf:3"])
assert(search("silver hills", in: items).map(\.ref) == ["food:9"])
assert(search("creme", in: items).map(\.ref) == ["cnf:4"])
assert(search("  ", in: items).isEmpty)

assert(amountText(1, "1 serving") == "1 serving" && amountText(1, "serving") == "1 serving" && amountText(1.5, "1 serving") == "1.5 × 1 serving")

// Entries, recent and frequent foods.
func entry(_ ref: String, _ minute: Int, qty: Double = 1) -> Entry {
    Entry(id: UUID().uuidString, date: "2026-12-18", meal: .breakfast, ref: ref, name: ref, brand: nil, qty: qty,
          unit: "1 large", unitGrams: 50, per100: ["kcal": 143, "protein": 12.6],
          createdAt: at(8, minute), updatedAt: at(8, minute))
}
let eggs = entry("cnf:2", 0, qty: 2)
assert(eggs.grams == 100 && eggs.amount("kcal") == 143 && eggs.amount("iron") == nil)
let log = [eggs, entry("food:9", 1), entry("cnf:2", 2, qty: 3), entry("cnf:3", 3)]
assert(recentFoods(log).map(\.ref) == ["cnf:3", "cnf:2", "food:9"])
assert(recentFoods(log).first { $0.ref == "cnf:2" }!.qty == 3, "the last amount used")
assert(frequentFoods(log).map(\.ref) == ["cnf:2", "cnf:3", "food:9"])
assert(Food.distinct([Measure(name: "g", grams: 1), Measure(name: "1 cup", grams: 240), Measure(name: "1 cup", grams: 250)])
       == [Measure(name: "1 cup", grams: 240)])

// Targets.
assert(Target.min(140).status(139) == .under && Target.min(140).status(140) == .on)
assert(Target.max(15).status(15) == .on && Target.max(15).status(15.1) == .over)
assert(Target.goal(2200).status(1970) == .under && Target.goal(2200).status(2400) == .on && Target.goal(2200).status(2430) == .over)
assert(Set(Target.defaults.keys) == Set(Nutrients.all), "every nutrient has a starting target")
assert(Set(Target.women.keys) == Set(Nutrients.micros + ["fibre"]).subtracting(["sodium"]) && Target.men.keys == Target.women.keys)
assert(Target.defaults["iron"] == .min(18) && Target.defaults["magnesium"] == .min(420), "the higher of women's and men's")
assert(Target.defaults["fibre"] == .min(28) && Target.defaults["kcal"] == .goal(2000))
let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../FoodLog/cnf.json")
let cnf = try! JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
assert((cnf["nutrients"] as! [[String: Any]]).map { $0["key"] as! String } == Nutrients.all, "same nutrients as cnf.json")
assert(Nutrients.micros.count == 18 && Nutrients.macros.last == "cholesterol")

// Totals: the sum of the items; unknown stays unknown; completeness by share of calories.
var orange = entry("cnf:5", 4)
orange.unit = "g"; orange.unitGrams = 1; orange.qty = 200; orange.per100 = ["kcal": 47, "vitC": 53.2]
let day = Totals([eggs, orange])      // eggs: 100 g at 143 kcal and 12.6 g protein, no vitamin C
assert(day.kcal == 143 + 94 && day.amounts["kcal"] == day.kcal)
assert(day.amounts["protein"] == 12.6 && day.amounts["vitC"] == 106.4)
assert(day.amounts["iron"] == nil, "no food lists iron: unknown, not 0")
assert(abs(day.known["vitC"]! - 94.0 / 237) < 1e-9 && day.known["protein"] == 143.0 / 237 && day.known["kcal"] == 1)
assert(abs(day.microsKnown! - (94.0 / 237) / 18) < 1e-9)
let none = Totals([Entry]())
assert(none.kcal == 0 && none.amounts.isEmpty && none.microsKnown == nil)

// Recipes: per 100 g of the dish and per serving, logged as 1.5 servings.
let lentils = Ingredient(ref: "cnf:1", name: "Lentils, red, raw", qty: 300, unit: "g", unitGrams: 1,
                         per100: ["kcal": 358, "protein": 24, "iron": 7.4])
let stock = Ingredient(ref: "food:1", name: "Vegetable stock", qty: 2, unit: "1 cup", unitGrams: 250,
                       per100: ["kcal": 5, "protein": 0.2, "sodium": 300])
var soup = Recipe(id: "soup", name: "Spiced Red Lentil Soup", servings: 6, ingredients: [lentils, stock])
assert(soup.weight == 800, "no cooked weight: the raw total")
soup.cookedGrams = 1500
let dish = soup.food
assert(dish.ref == "recipe:soup" && dish.source == "recipe" && dish.measures == [Measure(name: "1 serving", grams: 250)])
assert(dish.per100["kcal"] == round3((1074 + 25) * 100 / 1500.0) && dish.per100["sodium"] == 100 && dish.per100["vitC"] == nil)
var bowl = entry("recipe:soup", 1)
bowl.qty = 1.5; bowl.unit = "1 serving"; bowl.unitGrams = 250; bowl.per100 = dish.per100
assert(abs(bowl.amount("kcal")! - 1099 / 4) < 0.01 && abs(bowl.amount("iron")! - 22.2 / 4) < 0.01)
assert(Recipe(id: "x", name: "Empty", servings: 4).food.measures.isEmpty)

// A range of days: an empty day is a gap, not a zero.
func on(_ date: String, _ e: Entry) -> Entry { var e = e; e.date = date; return e }
var butter = entry("cnf:6", 1)
butter.name = "Butter, salted"; butter.unit = "g"; butter.unitGrams = 1; butter.qty = 10; butter.per100 = ["kcal": 717, "satFat": 51]
var cheddar = entry("food:7", 2)
cheddar.name = #"Cheddar, "old""#; cheddar.unit = "g"; cheddar.unitGrams = 1; cheddar.qty = 30
cheddar.per100 = ["kcal": 403, "satFat": 21, "protein": 24.9]
let span = [on("2026-12-16", eggs), on("2026-12-16", butter), on("2026-12-18", entry("cnf:2", 3)), on("2026-12-18", cheddar),
            on("2026-12-19", butter)]
let s = Summary(span, from: "2026-12-16", to: "2026-12-18", cal)
assert(s.days == ["2026-12-16", "2026-12-17", "2026-12-18"] && s.totals.count == 2 && s.entries.count == 4,
       "the 17th is a gap; the 19th is outside")
assert(abs(s.average("kcal")! - (214.7 + 192.4) / 2) < 1e-9, "averaged over the 2 logged days, not 3")
assert(abs(s.average("protein")! - (12.6 + 13.77) / 2) < 1e-9)
assert(s.average("iron") == nil, "no food lists iron: unknown")
assert(s.count("protein", .min(13)) == [.under: 1, .on: 1] && s.count("satFat", .max(6)) == [.on: 1, .over: 1])
assert(s.sources("satFat").map(\.ref) == ["food:7", "cnf:6"], "eggs list no saturated fat")
assert(s.sources("protein").map(\.ref) == ["cnf:2", "food:7"] && abs(s.sources("protein")[0].amount - 18.9) < 1e-9)
assert(abs(s.all.known["satFat"]! - 192.6 / 407.1) < 1e-9)
assert(Summary([], from: "2026-12-18", to: "2026-12-18", cal).days == ["2026-12-18"])
assert(abs(s.balance("kcal", 200) - (14.7 - 7.6)) < 1e-9, "over and under days net out; the empty day counts for nothing")
assert(abs(s.balance("kcal", 200, plus: ["2026-12-16": 50, "2026-12-17": 999]) - (-35.3 - 7.6)) < 1e-9,
       "a day's calories burned raise its goal; burned on an unlogged day changes nothing")
let table = csv(s.entries).split(separator: "\n")
assert(table.count == 5 && table[0].hasPrefix("date,meal,food,brand,amount,unit,grams,kcal,protein,"))
assert(table[2] == "2026-12-16,breakfast,\"Butter, salted\",,10.0,g,10.0,71.7,,,,,,5.1" + String(repeating: ",", count: 20))
assert(table[3].hasPrefix(#"2026-12-18,breakfast,"Cheddar, ""old""",,30.0,g,"#), "commas and quotes escaped")

// Recipe import: a page's schema.org Recipe, inside a graph, with entities and a line break in a string.
let html = """
<html><script type="application/ld+json">{"@context":"https://schema.org","@type":"WebSite","name":"x"}</script>
<script type='application/ld+json' class="yoast">{"@graph":[{"@type":"Article"},{"@type":["Recipe","NewsArticle"],
"name":"Mom&#039;s Chili &amp; Rice","recipeYield":["6","6 servings"],"recipeIngredient":["1 lb <a href=\\"/x\\">ground beef</a>",
"2 tbsp olive
oil","  ","1 &frac12; cups water"]}]}</script></html>
"""
let page = RecipeImport.page(html)!
assert(page.name == "Mom's Chili & Rice" && page.servings == 6)
assert(page.lines == ["1 lb ground beef", "2 tbsp olive oil", "1 ½ cups water"], "\(page.lines)")
assert(RecipeImport.page("<html>no recipe</html>") == nil)
assert(RecipeImport.text("Ingredients\n• 2 cups flour\n\nFor the glaze:\n- 1 tbsp honey\n").lines == ["2 cups flour", "1 tbsp honey"])

assert(RecipeImport.link("www.example.com/chili")?.absoluteString == "https://www.example.com/chili")
assert(RecipeImport.link("Best chili http://example.com/a?b=1")?.absoluteString == "https://example.com/a?b=1")
assert(RecipeImport.link("2 cups flour") == nil && RecipeImport.link("1 egg\nhttps://example.com") == nil)

// Lines: amounts, units, notes and names.
func parsed(_ s: String) -> (Double?, Double?, Double?, String) { let l = RecipeImport.line(s); return (l.qty, l.grams, l.ml, l.name) }
assert(parsed("1 1/2 cups whole milk") == (1.5, nil, 360, "whole milk"))
assert(parsed("1½ tsp kosher salt") == (1.5, nil, 7.5, "kosher salt"))
assert(parsed("1 cup (120 g) all-purpose flour, sifted") == (1, 120, nil, "all-purpose flour"), "the weight beats the cup")
assert(parsed("2 (14.5-ounce) cans diced tomatoes") == (2, 2 * 14.5 * 28.35, nil, "cans diced tomatoes"))
assert(parsed("2-3 tablespoons olive oil") == (2, nil, 30, "olive oil"), "a range: the low end")
assert(parsed("500g lean ground beef") == (500, 500, nil, "lean ground beef"))
assert(parsed("1 1/2 pounds boneless, skinless chicken thighs").3 == "skinless chicken thighs")
assert(parsed("a pinch of salt") == (1, nil, 0.3, "salt"))
assert(parsed("1 heaped tsp chilli powder (or 1 level tbsp mild)") == (1, nil, 5, "chilli powder"))
assert(parsed("Salt and pepper, to taste") == (nil, nil, nil, "salt and pepper"))
assert(RecipeImport.clean("4 cloves garlic ((minced))") == "4 cloves garlic (minced)")
assert(parsed(RecipeImport.clean("1 cup extra-firm tofu* ((8 ounces yields ~1 cup))")).1 == 8 * 28.35, "the note's weight wins")

// Matching and amounts, on the real nutrient file.
let nutrientFile = try! JSONDecoder().decode(FoodFile.self, from: Data(contentsOf: URL(fileURLWithPath: "FoodLog/cnf.json")))

// American words find the Canadian file's foods.
let fileItems = nutrientFile.foods.map { SearchItem(ref: "cnf:\($0.id)", name: $0.name, brand: nil, own: false) }
for q in ["bell pepper", "Heavy cream", "fiber", "flavored milk", "american cheese", "jello"] { assert(!search(q, in: fileItems).isEmpty, q) }
assert(search("zzz", in: fileItems).isEmpty)
let rows = Dictionary(uniqueKeysWithValues: nutrientFile.foods.map { ($0.id, $0) })
for (name, id) in RecipeImport.aliases { assert(rows[id] != nil, "alias \(name): no food \(id)") }
let cnfItems = nutrientFile.foods.map { SearchItem(ref: "cnf:\($0.id)", name: $0.name, brand: nil, own: false) }
func imported(_ s: String) -> (food: String, amount: String)? {
    let l = RecipeImport.line(s)
    guard let ref = RecipeImport.match(l.name, in: cnfItems) else { return nil }
    let food = nutrientFile.food(rows[Int(ref.dropFirst(4))!]!)
    return (food.name, RecipeImport.amount(l, food).map { "\($0.qty.formatted()) \($0.unit)" } ?? "?")
}
assert(imported("2 cups all-purpose flour")! == ("Grains, wheat flour, white, all purpose, bleached", "253.6 g"))
assert(imported("2 tbsp unsalted butter, melted")!.food == "Butter, unsalted", "the longer alias")
assert(imported("1/2 cup peanut butter")!.food.hasPrefix("Peanut butter"), "not butter")
assert(imported("1 cup packed light brown sugar")! == ("Sweets, sugars, brown", "223.2 g"), "the packed measure")
assert(imported("2 large eggs")!.amount == "2 1 large egg" && imported("3 eggs")!.amount == "3 1 medium egg")
assert(imported("3 cloves garlic, minced")! == ("Garlic, raw", "3 1 clove"))
assert(imported("1 medium onion, diced")!.amount == "1 1 large", "not 1 medium slice")
assert(imported("4 medium tomatoes")!.amount == "4 1 medium whole (6.6cm dia)", "not 1 cherry tomato")
assert(imported("4 slices bacon")! == ("Pork, cured, bacon, raw", "4 1 medium slice"))
assert(imported("2 cans diced tomatoes")! == ("Tomato, red, ripe, canned, whole", "?"), "a can of unknown size")
assert(imported("8 slices tomato")!.amount == "?" && imported("2 salmon fillets")!.amount == "?")
assert(imported("400g can Mutti chopped tomatoes")!.food == "Tomato, red, ripe, canned, whole", "a brand word is skipped")
assert(imported("3 Tbsp tamari or soy sauce")!.food.hasPrefix("Soy sauce"))
assert(imported("1/2 cup store-bought tzatziki sauce") == nil, "no guess from 'sauce' alone")
assert(imported("1 tbsp Dijon mustard")!.amount == "15.8 g")

// Starter recipes: every food code exists, and per serving each lands within 15% (or 1 g) of the list's own estimate,
// apart from the misses named here, which are the nutrient file's, not the matching's.
let starters = try! JSONDecoder().decode([Starter].self, from: Data(contentsOf: URL(fileURLWithPath: "FoodLog/starters.json")))
var misses: [String] = []
for st in starters {
    let r = st.recipe { ref in rows[Int(ref.dropFirst(4))!].map(nutrientFile.food) }
    assert(r.ingredients.count == st.ingredients.count, "\(st.name): a food code is missing")
    let serving = r.food.measures[0].grams
    for (key, want) in zip(["kcal", "protein", "fibre", "satFat"], st.approx) {
        let got = (r.per100[key] ?? 0) * serving / 100
        if abs(got - want) > max(0.15 * want, 1) { misses.append("\(st.name) \(key)") }
    }
}
assert(starters.count == 16 && Set(starters.map(\.id)).count == 16)
for st in starters {   // each starter's photo, found by its name
    assert(FileManager.default.fileExists(atPath: "FoodLog/Starter photos/\(st.name).jpg"), "\(st.name): no photo")
}
assert(misses == [
    "Tofu and Egg Scramble kcal", "Tofu and Egg Scramble protein", "Tofu and Egg Scramble fibre",  // the file's tofu is soft tofu
    "Peanut Tofu Noodle Bowls kcal", "Peanut Tofu Noodle Bowls protein", "Peanut Tofu Noodle Bowls fibre",
    "Peanut Butter Banana Sprouted Toast fibre",
], "\(misses)")

// Apple Health: every day in the range, a meal's time, amounts, and a fingerprint that notices edits.
func entry(_ id: String, _ date: String, _ meal: Meal, _ qty: Double, updated: Double = 0) -> Entry {
    Entry(id: id, date: date, meal: meal, ref: "cnf:1", name: "Oats", qty: qty, unit: "1/2 cup", unitGrams: 40,
          per100: ["kcal": 380, "protein": 13, "vitD": 0], createdAt: .now, updatedAt: Date(timeIntervalSince1970: updated))
}
let oats = entry("a", "2026-12-17", .breakfast, 1.5)
let week = HealthPlan.days([oats, entry("b", "2026-11-01", .lunch, 1)], from: "2026-12-14", to: "2026-12-20", cal)
assert(week.count == 7 && week["2026-12-17"]! == [oats] && week["2026-12-14"]!.isEmpty && week["2026-11-01"] == nil)
assert(HealthPlan.time(.dinner, on: "2026-12-17", cal) == cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 18, minute: 30)))
assert(HealthPlan.amounts(oats) == ["kcal": 228, "protein": 7.8])      // 60 g; vitamin D 0 is left out
assert(HealthPlan.fingerprint([]) == "")
assert(HealthPlan.fingerprint([oats]) != HealthPlan.fingerprint([entry("a", "2026-12-17", .breakfast, 2, updated: 1)]))

// Copying an entry: a new id on the new day; the meal changes only when one is given.
let copy = oats.copied(to: "2026-12-20", meal: nil, at: Date(timeIntervalSince1970: 5))
assert(copy.id != oats.id && copy.date == "2026-12-20" && copy.meal == .breakfast && copy.qty == oats.qty && copy.updatedAt.timeIntervalSince1970 == 5)
assert(oats.copied(to: "2026-12-20", meal: .snack, at: .now).meal == .snack)

// Quick add: the amounts typed are the entry's amounts; calories can come from the macros.
assert(QuickAdd.kcal(["protein": 30, "fat": 10]) == 210 && QuickAdd.kcal(["kcal": 5]) == nil)
let quick = QuickAdd.entry(id: "q", name: "Lunch out", amounts: ["kcal": 850, "protein": 40], meal: .lunch, day: "2026-12-19",
                           created: .now, now: .now)
assert(quick.amount("kcal") == 850 && quick.amount("protein") == 40 && quick.amount("fibre") == nil)
assert(HealthPlan.amounts(quick) == ["kcal": 850, "protein": 40] && Totals([quick]).kcal == 850)

// Two quick adds are two foods, in Recent, Frequent and Top sources.
var pizza = quick
pizza.id = "p"; pizza.name = "Pizza night"; pizza.createdAt = quick.createdAt.addingTimeInterval(1)
assert(recentFoods([quick, pizza]).map(\.name) == ["Pizza night", "Lunch out"])
assert(frequentFoods([quick, quick, pizza]).map(\.name) == ["Lunch out", "Pizza night"])
assert(Summary([quick, pizza], from: "2026-12-19", to: "2026-12-19", cal).sources("kcal").count == 2)

// Copied after its recipe changed: a serving takes the new serving's weight; grams stay grams.
var portion = bowl
portion.unitGrams = 200
assert(portion.updated(from: dish).unitGrams == 250 && portion.updated(from: dish).amount("kcal") == bowl.amount("kcal"))
assert(butter.updated(from: dish).unitGrams == 1)

// Grocery list: the same food adds up across recipes and batches, in the recipes' own words; typed items and ticks.
func ing(_ ref: String, _ name: String, _ grams: Double, _ note: String?) -> Ingredient {
    Ingredient(ref: ref, name: name, qty: grams, unit: "g", unitGrams: 1, per100: [:], note: note)
}
let egg = "Egg, chicken, whole, fresh or frozen, raw"
let muffins = Recipe(id: "m", name: "Veggie Egg Muffins", servings: 4,
                     ingredients: [ing("cnf:125", egg, 400, "Eggs, large · 8 eggs"),
                                   ing("cnf:3418", "Tofu, regular", 150, "Firm tofu, crumbled (scan the pack) · 1/2 block"),
                                   ing("cnf:1705", "Blueberry, raw", 100, "Blueberries · 2/3 cup")])
let hash = Recipe(id: "h", name: "Breakfast Hash", servings: 2,
                  ingredients: [ing("cnf:125", egg, 100, "2 large eggs, beaten"), ing("cnf:2401", "Onion, raw", 120, nil),
                                ing("cnf:1706", "Blueberry, frozen", 300, "Blueberries, frozen · 2 cups")])
var groceries = Groceries(recipes: ["m": 2, "h": 1, "gone": 1], items: ["Paper towels"], done: ["cnf:3418"])
let shop = GroceryList.lines(groceries, ["m": muffins, "h": hash])
assert(shop.map(\.name) == ["Blueberries", "Blueberries, frozen", "Eggs", "Onion, raw", "Paper towels", "Firm tofu"], "\(shop.map(\.name))")
let shopEggs = shop[2], onion = shop[3]
assert(shopEggs.id == "cnf:125" && shopEggs.grams == 900
       && shopEggs.uses == ["2 large eggs, beaten · Breakfast Hash", "8 eggs · Veggie Egg Muffins ×2"], "\(shopEggs)")
assert(onion.grams == 120 && onion.uses == ["120 g · Breakfast Hash"], "\(onion)")
assert(shop[0].grams == 200 && shop[4].typed && shop[4].grams == 0 && shop[5].done && shop[5].grams == 300)
assert(GroceryList.weight(0.3) == "1 g" && GroceryList.weight(450) == "450 g")
assert(GroceryList.text(shop) == "Blueberries, 200 g\nBlueberries, frozen, 300 g\nEggs, 900 g\nOnion, raw, 120 g\nPaper towels", GroceryList.text(shop))
// Ticks go when their line does, but not when the recipes couldn't be read.
var ticks = Groceries(recipes: ["m": 1], items: ["Milk"], done: ["cnf:125", "cnf:2401", "item:Milk"])
ticks.dropOldTicks([:])
assert(ticks.done.count == 3)
ticks.dropOldTicks(["m": muffins, "h": hash])
assert(ticks.done == ["cnf:125", "item:Milk"], "the onion's recipe is off the list")
ticks.add("Milk")
assert(ticks.items == ["Milk"] && ticks.done == ["cnf:125"], "added again: wanted again")
groceries.done = []
assert(GroceryList.lines(groceries, [:]).map(\.name) == ["Paper towels"])

// Saved data: what's written comes back, a damaged file is set aside and not lost, and an export adds without removing.
let files = Files(folder: FileManager.default.temporaryDirectory.appending(path: "foodlog-check-\(UUID().uuidString)"))
defer { try? FileManager.default.removeItem(at: files.folder) }
func logged(_ id: String, _ day: String, _ at: Double) -> Entry {
    Entry(id: id, date: day, meal: .lunch, ref: "cnf:125", name: "Egg", brand: nil, qty: 2, unit: "g", unitGrams: 1, per100: ["kcal": 143.123],
          createdAt: Date(timeIntervalSince1970: at), updatedAt: Date(timeIntervalSince1970: at + 0.123456))
}
assert(files.load().data == LogData() && files.load().damaged.isEmpty && !files.has("recipes"), "a new phone starts empty")
var saved = LogData()
saved.foods["1"] = FoodDoc(name: "Bar", brand: nil, per100: ["kcal": 400], measures: [], source: "app")
var pictured = muffins
pictured.photo = Data([0xFF, 0xD8, 0x00])
saved.recipes["m"] = pictured
saved.targets["kcal"] = .goal(1800)
saved.groceries = Groceries(recipes: ["m": 1], items: ["Milk"], done: ["item:Milk"])
saved.put([logged("b", "2026-12-01", 200), logged("a", "2026-11-30", 100)])
assert(saved.entries.map(\.id) == ["a", "b"])
try files.save(saved.foods, "foods"); try files.save(saved.recipes, "recipes")
try files.save(saved.targets, "targets"); try files.save(saved.groceries, "groceries")
for e in saved.entries { try files.save([e], Files.month(e)) }
assert(files.load().data == saved && files.has("recipes"), "everything comes back exactly")
try Data("{".utf8).write(to: files.folder.appending(path: "log-2026-11.json"))
let hurt = files.load()
assert(hurt.damaged == ["log-2026-11"] && hurt.data.entries.map(\.id) == ["b"])
let kept = try FileManager.default.contentsOfDirectory(atPath: files.folder.path)
assert(kept.contains { $0.hasPrefix("log-2026-11.damaged") }, "kept, not deleted")
assert(files.load().damaged.isEmpty)

var phone = LogData()
phone.put([logged("a", "2026-10-05", 100), logged("c", "2026-12-02", 300)])
phone.targets = ["kcal": .goal(2500), "protein": .min(90)]
let export = try LogData(export: JSONEncoder().encode(saved))
assert(export == saved)
phone.merge(export)
assert(phone.entries.map(\.id) == ["a", "b", "c"] && phone.entries[0].date == "2026-11-30", "the export's version, once")
assert(phone.targets == ["kcal": .goal(1800), "protein": .min(90)] && phone.recipes["m"]?.photo == pictured.photo)
let again = phone
phone.merge(export)
assert(phone == again, "loading it twice changes nothing")
let older = #"{"version":1,"foods":{"1":{"name":"Bar","barcode":"1","per100":{"kcal":400},"measures":[],"source":"app","updatedAt":5}},"recipes":{"x":{"id":"x","name":"Soup","servings":4,"ingredients":[],"notes":"","updatedAt":5}},"targets":{},"groceries":{"recipes":{},"items":[],"done":[]},"entries":[]}"#
let fromOlder = try LogData(export: Data(older.utf8))
assert(fromOlder.foods["1"] == saved.foods["1"] && fromOlder.recipes["x"]?.name == "Soup", "exports from before barcode and updatedAt were dropped")
func refused(_ d: Data) -> Bool { (try? LogData(export: d)) == nil }
func json(_ d: LogData) -> Data { try! JSONEncoder().encode(d) }
var bad = saved
bad.entries[0].date = "../../x"
assert(refused(json(bad)) && refused(Data("[]".utf8)) && refused(Data("id,date".utf8)) && refused(Data()))
bad = saved; bad.version = 2
assert(refused(json(bad)), "from a newer app")
assert(Day.isValid("2028-02-29") && !Day.isValid("2026-02-30") && !Day.isValid("2026-13-01") && !Day.isValid("26-1-1") && !Day.isValid(""))

let began = Date(timeIntervalSince1970: 1_800_000_000)
func left(_ seconds: Double) -> Int { trialDaysLeft(from: began, now: began.addingTimeInterval(seconds)) }
assert(left(0) == 7 && left(1) == 7 && left(86400) == 6 && left(7 * 86400 - 1) == 1 && left(7 * 86400) == 0 && left(90 * 86400) == 0)
assert(dayCount(1) == "1 day" && dayCount(7) == "7 days")

print("logic OK")
