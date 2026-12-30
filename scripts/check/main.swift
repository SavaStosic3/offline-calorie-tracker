// Checks the app's logic on the Mac, with the real nutrient file. From the folder that holds FoodLog.xcodeproj:
//   swiftc -o "$TMPDIR/foodlog-check" FoodLog/Logic.swift FoodLog/FoodFile.swift FoodLog/Files.swift FoodLog/LabelReader.swift FoodLog/Glance.swift FoodLog/Themes.swift scripts/check/main.swift && "$TMPDIR/foodlog-check"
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
// A product that came without a serving size (one in five at Open Food Facts) keeps its numbers when it's given one.
let sachets = OpenFoodFacts.parse(Data(#"{"status":1,"product":{"product_name":"Oats","quantity":"360 g","nutriments":{"energy-kcal_100g":380,"proteins_100g":13}}}"#.utf8), code: "2")!
assert(sachets.measures.isEmpty && Measure.serving(60) == Measure(name: "1 serving (60 g)", grams: 60))
let bagged = sachets.relabelled(["kcal": 228, "protein": 7.8], keys: ["kcal", "protein"], serving: .serving(60))
assert(bagged.per100 == sachets.per100 && bagged.measures == [.serving(60)])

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

// Totals: the sum of the items; unknown stays unknown.
var orange = entry("cnf:5", 4)
orange.unit = "g"; orange.unitGrams = 1; orange.qty = 200; orange.per100 = ["kcal": 47, "vitC": 53.2]
let day = Totals([eggs, orange])      // eggs: 100 g at 143 kcal and 12.6 g protein, no vitamin C
assert(day.kcal == 143 + 94 && day.amounts["kcal"] == day.kcal)
assert(day.amounts["protein"] == 12.6 && day.amounts["vitC"] == 106.4)
assert(day.amounts["iron"] == nil, "no food lists iron: unknown, not 0")
let none = Totals([Entry]())
assert(none.kcal == 0 && none.amounts.isEmpty)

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
assert(s.count("protein") { _ in .min(13) } == [.under: 1, .on: 1] && s.count("satFat") { _ in .max(6) } == [.on: 1, .over: 1])
assert(s.count("kcal") { $0 == "2026-12-16" ? .goal(400) : .goal(190) } == [.under: 1, .on: 1], "each day against its own target")
assert(s.sources("satFat").map(\.ref) == ["food:7", "cnf:6"], "eggs list no saturated fat")
assert(s.sources("protein").map(\.ref) == ["cnf:2", "food:7"] && abs(s.sources("protein")[0].amount - 18.9) < 1e-9)
assert(Summary([], from: "2026-12-18", to: "2026-12-18", cal).days == ["2026-12-18"])
assert(abs(s.balance("kcal") { _ in .goal(200) } - (14.7 - 7.6)) < 1e-9, "over and under days net out; the empty day counts for nothing")
let extra = ["2026-12-16": 50.0, "2026-12-17": 999]
assert(abs(s.balance("kcal") { Target.goal(200).raised(by: extra[$0] ?? 0, least: nil) } - (-35.3 - 7.6)) < 1e-9,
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
let fileItems = nutrientFile.foods.map(\.searchItem)
for q in ["bell pepper", "Heavy cream", "fiber", "flavored milk", "american cheese", "jello"] { assert(!search(q, in: fileItems).isEmpty, q) }
assert(search("zzz", in: fileItems).isEmpty)
// Everyday foods have a short name, and come first by it.
func first(_ q: String) -> String { search(q, in: fileItems).first?.name ?? "nothing" }
for (q, name) in ["cooked chicken breast": "Chicken breast, cooked", "chicken breast": "Chicken breast, cooked", "raw chicken breast": "Chicken breast, raw",
                  "eggs": "Egg, raw", "banana": "Banana", "rice": "White rice, cooked", "brown rice": "Brown rice, cooked", "milk": "Milk, whole",
                  "apples": "Apple", "salmon": "Salmon, cooked", "courgette": "Zucchini, raw", "prawns": "Shrimp, cooked", "butter": "Butter",
                  "ground beef": "Ground beef, lean, cooked"] { assert(first(q) == name, "\(q): \(first(q))") }
let simple = nutrientFile.foods.compactMap(\.simple)
assert(simple.count > 1200 && Set(simple.map(\.n)).count == simple.count, "a short name belongs to one food")
assert(search("chicken broiler breast roasted", in: fileItems).contains { $0.name == "Chicken breast, cooked" }, "still found by the file's own name")
let mine = SearchItem(ref: "food:1", name: "Chicken breast, my way", brand: nil, own: true)
assert(search("chicken breast", in: fileItems + [mine]).first?.ref == "food:1", "your own food comes first")
let rows = Dictionary(uniqueKeysWithValues: nutrientFile.foods.map { ($0.id, $0) })
for (name, id) in RecipeImport.aliases { assert(rows[id] != nil, "alias \(name): no food \(id)") }
func imported(_ s: String) -> (food: String, amount: String)? {
    let l = RecipeImport.line(s)
    guard let ref = RecipeImport.match(l.name, in: fileItems) else { return nil }
    let food = nutrientFile.food(rows[Int(ref.dropFirst(4))!]!)
    return (food.name, RecipeImport.amount(l, food).map { "\($0.qty.formatted()) \($0.unit)" } ?? "?")
}
assert(imported("2 cups all-purpose flour")! == ("Flour, all-purpose", "253.6 g"))
assert(imported("2 tbsp unsalted butter, melted")!.food == "Butter, unsalted", "the longer alias")
assert(imported("1/2 cup peanut butter")!.food.hasPrefix("Peanut butter"), "not butter")
assert(imported("1 cup packed light brown sugar")! == ("Brown sugar", "223.2 g"), "the packed measure")
assert(imported("2 large eggs")!.amount == "2 1 large egg" && imported("3 eggs")!.amount == "3 1 medium egg")
assert(imported("3 cloves garlic, minced")! == ("Garlic", "3 1 clove"))
assert(imported("1 medium onion, diced")!.amount == "1 1 large", "not 1 medium slice")
assert(imported("4 medium tomatoes")!.amount == "4 1 medium whole (6.6cm dia)", "not 1 cherry tomato")
assert(imported("4 slices bacon")! == ("Bacon, raw", "4 1 medium slice"))
assert(imported("2 cans diced tomatoes")! == ("Tomatoes, canned", "?"), "a can of unknown size")
assert(imported("8 slices tomato")!.amount == "?" && imported("2 salmon fillets")! == ("Salmon, raw", "340 g"))
assert(imported("400g can Mutti chopped tomatoes")!.food == "Tomatoes, canned", "a brand word is skipped")
assert(imported("3 Tbsp tamari or soy sauce")!.food == "Tamari")
assert(imported("1/2 cup store-bought tzatziki sauce") == nil, "no guess from 'sauce' alone")
assert(imported("1 tbsp Dijon mustard")!.amount == "15.8 g")
for (line, food, amount) in [
    ("2 15-ounce cans chickpeas", "Chickpeas, canned", "850.5 g"), ("2 x 400g tins chopped tomatoes", "Tomatoes, canned", "800 g"),
    ("350g/12½oz caster sugar", "Sugar", "350 g"), ("¾ cup (1½ sticks; 169 g) unsalted butter", "Butter, unsalted", "169 g"),
    ("28 (42 grams) raw cashews", "Cashews", "42 g"), ("2 (6-ounce) salmon fillets", "Salmon, raw", "340.2 g"),
    ("2 cups cooked quinoa", "Quinoa, cooked", "?"), ("4 burger buns", "Hamburger bun", "?"),
    ("Juice of 1/2 a lemon", "Lemon juice, fresh", "?"), ("4 cloves", "Cloves", "?"), ("4 garlic cloves", "Garlic", "4 1 clove"),
    ("1 inch ginger", "Ginger root", "?"), ("1 tablespoon red wine or balsamic vinegar", "Red wine vinegar", "?"), ("1 cup hot water", "Water", "?"),
    ("1 bulb of fennel, cut into wedges", "Fennel, raw", "1 1 bulb"), ("1 cup coriander leaves", "Cilantro, fresh", "?"),
] {
    let got = imported(line) ?? ("nothing", "")
    assert(got.food == food && (amount == "?" ? got.amount != "?" : got.amount == amount), "\(line): \(got)")
}

// How many it serves, from the site's own calories when it gives only a yield; and marks on the page's text instead of a JSON block.
func serves(_ s: String) -> Double { RecipeImport.page("<script type=\"application/ld+json\">{\"@type\":\"Recipe\",\"name\":\"x\",\"recipeIngredient\":[\"1 egg\"],\(s)}</script>")!.servings(total: 2400) }
assert(serves(#""recipeYield":"2 dozen""#) == 24 && serves(#""recipeYield":"1 loaf","nutrition":{"calories":"240 kcal"}"#) == 10)
assert(serves(#""recipeYield":"500 ml""#) == 4 && serves(#""recipeYield":8"#) == 8)
let blog = RecipeImport.page(#"<h3 itemprop="name">Pot <b>Roast</b></h3><li itemprop="recipeYield"><strong>Servings: </strong>6 to 8</li><li class="a" itemprop="recipeIngredient">1 bay leaf</li><li itemprop="recipeIngredient">2 cups <a href="/x">beef broth</a></li>"#)!
assert(blog.name == "Pot Roast" && blog.servings(total: 0) == 6 && blog.lines == ["1 bay leaf", "2 cups beef broth"], "\(blog)")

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
// The cooking view: which ingredients and which times a step names.
func cook(_ name: String, _ step: Int) -> (needs: [String], timers: [Int]) {
    let r = starters.first { $0.name == name }!.recipe { ref in rows[Int(ref.dropFirst(4))!].map(nutrientFile.food) }
    return (Cooking.needs(r.steps![step - 1], of: r.ingredients).map { GroceryList.words($0).name }, Cooking.timers(in: r.steps![step - 1]))
}
assert(cook("Veggie Egg Muffins", 3).needs == ["Eggs", "Liquid egg whites", "Part-skim mozzarella"], "salt and pepper isn't the bell pepper")
assert(cook("Chicken Burrito Bowls", 1) == (["Chicken breast", "Chili powder", "Avocado oil"], [360]))
assert(cook("Chicken Burrito Bowls", 3).needs.contains("Avocado") && !cook("Chicken Burrito Bowls", 3).needs.contains("Avocado oil"))
assert(cook("Peanut Tofu Noodle Bowls", 2).needs.contains("Whole-wheat spaghetti"), "the pasta")
assert(cook("Berry Soy Protein Smoothie", 1).needs.count == 5, "everything")
assert(cook("Spiced Red Lentil Soup", 1).timers == [300, 60] && cook("Veggie Egg Muffins", 4).timers == [1200], "not the 4 days it keeps")
for (text, want) in ["Bake 1½ hours": [5400], "1 hour 30 minutes": [5400], "1 1/2 to 2 hours": [5400], "a 5-minute rest": [300], "Simmer 10 to 12 mins.": [600],
                     "stir every 30 seconds for 2 minutes": [120], "350 ml at 180°C": [], "99999999999999999999 hours": []] {
    assert(Cooking.timers(in: text) == want, text)
}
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

// A weight goal: Mifflin-St Jeor by hand. 80 kg, 180 cm, 40: 800 + 1,125 - 200 + 5 = 1,730 kcal at rest.
var plan = Plan()
assert(plan.numbers(2026) == nil && plan.problem(2026)!.hasPrefix("Fill in"))
plan.goal = .maintain; plan.height = 180; plan.birthYear = 1986; plan.sex = .male
plan.weigh(80, at: Date(timeIntervalSince1970: 100))
let steady = plan.numbers(2026)!
assert(steady.kcal == 2380 && steady.usual == 2380 && steady.weekly == 0, "1,730 × 1.375, lightly active: \(steady)")
assert(steady.protein == 95 && steady.fat == 80 && steady.carbs == 320 && abs(steady.protein * 4 + steady.carbs * 4 + steady.fat * 9 - 2380) < 40)
plan.goal = .lose; plan.goalWeight = 75
let losing = plan.numbers(2026)!
assert(losing.kcal == 1830 && losing.protein == 130, "half a kilo a week is 550 kcal a day: \(losing)")
assert(abs(losing.weekly + 0.5) < 0.01 && abs(plan.weeks(2026)! - 10) < 0.3)
assert(plan.targets(2026)! == ["kcal": .goal(1830), "protein": .min(130), "carbs": .goal(195), "fat": .goal(60)], "\(plan.targets(2026)!)")
plan.goal = .gain; plan.goalWeight = 85; plan.pace = 4
assert(plan.numbers(2026)!.kcal == 2930 && plan.picked == 2 && plan.title == "Gain 0.5 kg a week", "gaining stops at half a kilo")
plan.goal = .lose; plan.goalWeight = nil; plan.pace = 2; plan.pounds = true
assert(plan.numbers(2026)!.kcal == 1880 && plan.title == "Lose 1 lb a week" && plan.text(80) == "176.4 lb", "a pound a week is 500 kcal a day")
// With Health's activity the target leaves it out, and the day adds it as it's burned.
plan.active = 600
let moving = plan.numbers(2026)!
assert(moving.kcal == 1400 && moving.usual == 2000, "1,730 × 1.1 - 500: \(moving)")
assert(Target.goal(moving.kcal).raised(by: 600, least: plan.least).value == moving.usual)
assert(Target.goal(moving.kcal).raised(by: 20, least: plan.least).value == 1500 && Target.goal(1400).raised(by: 20, least: nil).value == 1420, "never under the least")
// A small person: the calories stop at 1,200, and the pace that follows is the honest one.
var small = Plan(on: true, pace: 4, goalWeight: 48, weight: 52, height: 158, birthYear: 1966, sex: .female, activity: .low)
assert(small.paces == 1...2 && small.numbers(2026)!.usual == 1200 && small.numbers(2026)!.weekly > -0.1, "\(small.numbers(2026)!)")
assert(small.weeks(2026) != nil && small.weeks(2026)! > 50)
small.goalWeight = 45
assert(small.problem(2026)!.contains("46.2 kg"), "BMI 18.5 at 158 cm: \(small.problem(2026)!)")
small.weight = 45
assert(small.problem(2026)!.contains("Maintain") && small.targets(2026) == nil)
small.weight = 52; small.birthYear = 2010
assert(small.problem(2026)!.contains("adults"))
small.birthYear = .min
assert(small.numbers(2026) == nil && Plan(pace: .min, weight: 1e300).title == "Lose 0.25 kg a week", "a damaged export doesn't crash")
// Weigh-ins: only newer ones count, and reaching the goal turns to keeping it, once.
plan.pounds = false; plan.goalWeight = 75
plan.weigh(74, at: Date(timeIntervalSince1970: 50))
assert(plan.weight == 80 && plan.goal == .lose)
plan.weigh(74.9, at: Date(timeIntervalSince1970: 200))
assert(plan.goal == .maintain && plan.reached)
plan.weigh(76, at: Date(timeIntervalSince1970: 300))
assert(plan.goal == .maintain && plan.weight == 76 && plan.problem(2026) == nil)
assert(HealthPlan.usual([0, 500, 0, 300, 400]) == 400 && HealthPlan.usual([500, 300, 0]) == nil)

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
saved.plan = plan
try files.save(saved.targets, "targets"); try files.save(saved.groceries, "groceries"); try files.save(plan, "plan")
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
assert(phone == again && phone.plan == plan, "loading it twice changes nothing")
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

// Nutrition labels, as the text read from a photo. The numbers are the first column's.
func label(_ rows: String) -> LabelReading { LabelReader.parse(rows.components(separatedBy: "\n")) }
let american = label("""
Nutrition Facts
8 servings per container
Serving size 2/3 cup (55g)
Amount per serving
Calories 230
% Daily Value*
Total Fat 8g 10%
Saturated Fat 1g 5%
Trans Fat Og
Cholestero! 0mg 0%
Sodium 160mg 7%
Total Carbohydrate 379 13%
Dietary Fiber 4g 14%
Total Sugars 12g
Includes 10g Added Sugars 20%
Protein 3g
Vitamin D 2mcg 10%
Calcium 260mg 20%
Iron 8mg 45%
* The % Daily Value (DV) tells you how much a nutrient in a serving of food contributes to a daily diet. 2,000 calories
Potassium 9000mg
""")
assert(american == LabelReading(values: ["kcal": 230, "fat": 8, "satFat": 1, "transFat": 0, "cholesterol": 0, "sodium": 160, "carbs": 37, "fibre": 4,
                                         "sugars": 12, "protein": 3, "calcium": 260, "iron": 8], serving: "2/3 cup", amount: 55, ml: false), "\(american)")
let canadian = label("""
Nutrition Facts
Valeur nutritive
Per 1 cup (250 mL)
pour 1 tasse (250 mL)
Calories 110 % Daily Value*
% valeur quotidienne*
Fat / Lipides 2,5 g 3 %
Saturated / saturés 1 5 g 8 %
+ Trans / trans 0.1 g
Carbohydrate / Glucides 12 g
Fibre / Fibres 0 g 0 %
Sugars / Sucres less than 1 g 1 %
Protein / Protéines 9 g
Sodium 1,100 mg 5 %
Iron / Fer 0 mg 0 %
*5% or less is a little, 15% or more is a lot
""")
assert(canadian == LabelReading(values: ["kcal": 110, "fat": 2.5, "satFat": 1.5, "transFat": 0.1, "carbs": 12, "fibre": 0, "sugars": 0.5, "protein": 9,
                                         "sodium": 1100, "iron": 0], serving: "1 cup", amount: 250, ml: true), "\(canadian)")
let european = label("""
Nutrition Per 100g Per 30g serving
Energy 1592kJ 478kJ
378kcal 113kcal
Fat 2.4g 0.7g
of which saturates 0.5g 0.2g
Carbohydrate 68g 20g
of which sugars 18g 5.4g
Fibre 8.4g 2.5g
Protein 12g 3.6g
Salt 0.75g 0.23g
Reference intake of an average adult (8400kJ/2000kcal)
""")
assert(european == LabelReading(values: ["kcal": 378, "fat": 2.4, "satFat": 0.5, "carbs": 68, "sugars": 18, "fibre": 8.4, "protein": 12, "sodium": 300],
                                serving: "", amount: 100, ml: false), "\(european)")
assert(label("Energy 418 kJ\nFat 1 g").values["kcal"] == 100)
let paragraph = label("Nutrition Facts Serv. size: 1 bar (40g), Amount per serving: Calories 170, Total Fat 6g (8% DV), Sat. Fat 2.5g (13% DV), Total\nCarb. 26g (9% DV), Total Sugars 11g (Incl. 9g Added Sugars, 18% DV), Protein\n4g, Vit. D (0% DV), Iron\n1.1mg (6% DV)")
assert(paragraph.values == ["kcal": 170, "fat": 6, "satFat": 2.5, "carbs": 26, "sugars": 11, "protein": 4, "iron": 1.1] && paragraph.serving == "1 bar", "\(paragraph)")
assert(label("Serving size 2|3 cup (55g)\nCalories 230").serving == "2/3 cup", "a slash read as a bar")
// Only percentages, a day's worth, and more fat than food: left empty.
let halfRead = label("Serving Size 1 cup (228g)\nCalories 250 Calories from Fat 110\nTotal Fat 1200g 18%\nCalcium 20% • Iron 4%\nTotal Fat Less than 65g 80g\nSodium Less than 2,400mg")
assert(halfRead.values == ["kcal": 250] && label("INGREDIENTS: sugar, 2% milk fat, salt").values.isEmpty, "\(halfRead)")
let vegetables = label("Per 125 mL (87 g) / par 125 mL (87 g)\nCalories 80\nFibre less than 1 g Sugars 5 g\nProtein <1 g 2 %\nTotal Fat Less than 65g")
assert(vegetables == LabelReading(values: ["kcal": 80, "fibre": 0.5, "sugars": 5, "protein": 0.5], serving: "125 mL", amount: 87, ml: false), "\(vegetables)")
assert(label("NET WT 12 OZ (340g)\nPer serving (30g)") == LabelReading(serving: "", amount: 30) && label("NET WT 12 OZ (340g)").amount == nil)
let columns = "Typical values per 100g per 1/2 can (200g)\nEnergy 201kJ / 48kcal 402kJ / 96kcal\nFat 2.1g 4.2g"
assert(label(columns) == LabelReading(values: ["kcal": 48, "fat": 2.1], amount: 100), "\(label(columns))")
assert(label("per 1/2 can (200g)\nTypical values per 100g\nFat 2.1g 4.2g").amount == nil, "which column is which?")
// The columns slipped below the fat on a curved can: empty, not a line off.
let slipped = label("Fat 2.1g 4.2g\nof which saturates 0.2g\n0.49\nCarbohydrate 6.1g\n4.4g 12.2g\nof which sugars\n0.6g 8.8g\nFibre 0.8g 1.2g")
assert(slipped.values == ["fat": 2.1, "satFat": 0.2], "\(slipped)")
// The number beside each word, whatever order they were found in; a tall number stays with its line.
func piece(_ t: String, _ x: Double, _ y: Double, _ h: Double = 20) -> LabelReader.Piece { .init(text: t, x0: x, x1: x + Double(t.count) * 10, y: y, height: h) }
assert(LabelReader.rows([piece("10%", 300, 82), piece("230", 280, 44, 36), piece("Fat 8g", 0, 80), piece("Calories", 0, 46, 28), piece("Sodium", 0, 105)])
       == ["Calories 230", "Fat 8g 10%", "Sodium"])
assert(LabelReader.doubt(american.values, amount: 55) == nil && LabelReader.doubt(canadian.values, amount: 250) == nil && LabelReader.doubt(european.values, amount: 100) == nil)
assert(LabelReader.doubt(["kcal": 230, "fat": 8, "carbs": 3, "protein": 3], amount: 55) != nil, "37 g read as 3 g")
assert(LabelReader.doubt(["fat": 1, "satFat": 5], amount: nil) != nil && LabelReader.doubt(["carbs": 2, "sugars": 12], amount: nil) != nil)
assert(LabelReader.doubt(["kcal": 230], amount: nil) == nil)

// Widgets: the copy of the log they read.
func eaten(_ day: String, _ meal: Meal, _ per100: [String: Double], _ g: Double = 100) -> Entry {
    Entry(id: UUID().uuidString, date: day, meal: meal, ref: "cnf:2", name: "x", qty: g, unit: "g", unitGrams: 1, per100: per100, createdAt: .now, updatedAt: .now)
}
var diary = LogData()
diary.put([eaten("2026-03-01", .lunch, ["kcal": 900]), eaten("2026-03-08", .lunch, ["kcal": 500]), eaten("2026-03-09", .lunch, ["kcal": 1900]),
         eaten("2026-03-10", .breakfast, ["kcal": 300, "protein": 20], 200), eaten("2026-03-10", .lunch, ["kcal": 700, "sodium": 2500]), eaten("2026-03-11", .lunch, ["kcal": 100])])
diary.groceries.add("milk"); diary.groceries.add("eggs"); diary.groceries.done = ["item:eggs"]
var glance = Glance(diary, targets: ["kcal": .goal(2000), "protein": .min(50), "sodium": .max(2300), "iron": .min(18), "fat": .goal(75)], burned: ["2026-03-10": 200, "2026-02-01": 9],
                    nutrients: [.init(key: "kcal", name: "Calories", unit: "kcal"), .init(key: "protein", name: "Protein", unit: "g"), .init(key: "sodium", name: "Sodium", unit: "mg")],
                    highlight: "teal", theme: "olive", today: "2026-03-10")
assert(glance.days.keys.sorted() == ["2026-03-08", "2026-03-09", "2026-03-10", "2026-03-11"], "a week, and what's logged ahead")
assert(glance.days["2026-03-10"]?.meals == ["breakfast": 600, "lunch": 700] && glance.burned == ["2026-03-10": 200])
assert(glance.rest("kcal", "2026-03-10") == ("900", "kcal left", false), "2,000 and 200 burned, less 1,300")
assert(glance.rest("protein", "2026-03-10") == ("10", "g to go", false) && glance.rest("sodium", "2026-03-10") == ("200", "mg over", true))
assert(glance.rest("iron", "2026-03-10") == (nil, "Not listed", false) && glance.rest("protein", "2026-03-12") == ("50", "g to go", false))
glance.days["2026-03-10"]!.amounts["protein"] = 80
assert(glance.rest("protein", "2026-03-10") == (nil, "On target", false) && glance.progress("protein", "2026-03-10") == 1.6)
assert(["2026-03-10", "2026-03-11", "2026-03-12"].map(glance.streak) == [3, 4, 0], "the row goes on after midnight, and ends when a day is missed")
glance.least = 2300
assert(glance.target("kcal", "2026-03-10")?.value == 2300 && glance.target("sodium", "2026-03-10")?.value == 2300, "a weight goal's least")
assert(glance.list.map(\.name) == ["Milk", "Eggs"])
glance.tick("item:milk"); glance.tick("item:eggs"); glance.tick("item:eggs"); glance.tick("gone")
assert(glance.ticked == ["item:milk"], "ticked twice is as it was")
assert(!glance.list.contains { !$0.done }, "both are bought")
assert(try! JSONDecoder().decode(Glance.self, from: JSONEncoder().encode(glance)) == glance)
let toronto = { var c = Day.calendar; c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }()
let noon = toronto.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 12))!     // the clocks go forward that night
let turns = Meal.changes(after: noon, toronto)
assert(turns.count == 10 && turns == turns.sorted() && toronto.component(.hour, from: turns[0]) == 14 && turns.last == toronto.date(from: DateComponents(year: 2026, month: 3, day: 9)), "\(turns)")
assert(Meal.at(turns[4], toronto) == .breakfast && Meal.at(turns[0], toronto) == .snack)

// Themes: every one can be read, by day and by night.
for theme in Theme.allCases {
    guard let sides = theme.palettes else { assert(theme == .standard); continue }
    for (side, p) in [("light", sides.light), ("dark", sides.dark)] {
        let pairs = [("ink on card", p.ink, p.card, 7), ("ink on page", p.ink, p.page, 7), ("sub on card", p.sub, p.card, 4.5), ("sub on page", p.sub, p.page, 4.5),
                     ("accent on card", p.accent, p.card, 4.5), ("accent on page", p.accent, p.page, 4.5), ("on accent", p.onAccent, p.accent, 4.5),
                     ("over on card", p.over, p.card, 4.5), ("white on a switch", 0xFFFFFF, p.track, 2.9)]
            + [("kcal", p.kcal), ("protein", p.protein), ("carbs", p.carbs), ("fat", p.fat), ("good", p.good)].map { ("\($0) as text", p.text($1), p.card, 4.5) }
        for (what, a, b, least) in pairs { assert(Palette.contrast(a, b) >= least, "\(theme.name), \(side): \(what) is \(Palette.contrast(a, b))") }
    }
    assert(Palette.contrast(theme.cloth!, 0xFFFFFF) >= 4.5, "\(theme.name): white on the widgets' cloth")
}

print("logic OK")
