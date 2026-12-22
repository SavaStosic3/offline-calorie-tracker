"""Turn the Canadian Nutrient File 2026 CSVs into FoodLog/cnf.json, the food list built into the app.

Get the ZIP from https://open.canada.ca/data/en/dataset/1b6139bd-ed7e-4043-bc28-ff00e10f3109 (all files),
unzip its CSVs into a folder, then run:  python3 -I scripts/build_cnf.py <csv folder>

Values are per 100 g. A nutrient the file doesn't list for a food is null (unknown), never 0.
Measures are household measures with their weight in grams.
Everyday foods also get a simple name, "s", from simple_names.txt. Without a folder, only those names are updated.
"""
import csv, json, os, sys

# Our key, CNF nutrient code, display name, unit. The order is the order of each food's values.
NUTRIENTS = [
    ("kcal", 208, "Calories", "kcal"),
    ("protein", 203, "Protein", "g"),
    ("carbs", 205, "Carbs", "g"),
    ("fibre", 291, "Fibre", "g"),
    ("sugars", 269, "Sugars", "g"),
    ("fat", 204, "Fat", "g"),
    ("satFat", 606, "Saturated fat", "g"),
    ("transFat", 605, "Trans fat", "g"),
    ("cholesterol", 601, "Cholesterol", "mg"),
    ("sodium", 307, "Sodium", "mg"),
    ("potassium", 306, "Potassium", "mg"),
    ("calcium", 301, "Calcium", "mg"),
    ("iron", 303, "Iron", "mg"),
    ("magnesium", 304, "Magnesium", "mg"),
    ("zinc", 309, "Zinc", "mg"),
    ("selenium", 317, "Selenium", "µg"),
    ("vitA", 320, "Vitamin A", "µg"),       # retinol activity equivalents
    ("vitC", 401, "Vitamin C", "mg"),
    ("vitD", 328, "Vitamin D", "µg"),       # D2 + D3
    ("vitE", 323, "Vitamin E", "mg"),       # alpha-tocopherol
    ("vitK", 430, "Vitamin K", "µg"),       # phylloquinone
    ("thiamin", 404, "Thiamin (B1)", "mg"),
    ("riboflavin", 405, "Riboflavin (B2)", "mg"),
    ("niacin", 406, "Niacin (B3)", "mg"),   # preformed, as on labels
    ("b6", 415, "Vitamin B6", "mg"),
    ("folate", 435, "Folate", "µg"),        # dietary folate equivalents
    ("b12", 418, "Vitamin B12", "µg"),
]
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "FoodLog", "cnf.json")
USER_MEASURE = "6"  # Measure_Type 6 is a household measure; 3 (refuse) and 9 (yield) aren't portions.


def rows(folder, name):
    with open(os.path.join(folder, name), encoding="utf-8-sig", newline="") as f:
        yield from csv.DictReader(f)


def build(folder):
    col = {code: i for i, (_, code, _, _) in enumerate(NUTRIENTS)}
    foods = {r["Food_Code"]: {"id": int(r["Food_Code"]), "name": r["Food_Description_EN"].strip(),
                              "v": [None] * len(NUTRIENTS), "m": []}
             for r in rows(folder, "Food_Name.csv")}
    for r in rows(folder, "Nutrient_Amount.csv"):
        i = col.get(int(r["Nutrient_Code"]))
        if i is not None and r["Food_Code"] in foods and r["Nutrient_Amount"].strip():
            foods[r["Food_Code"]]["v"][i] = round(float(r["Nutrient_Amount"]), 3)
    measures = {r["Measure_Code"]: r["Measure_Description_and_Unit_EN"].strip() for r in rows(folder, "Measure_Name.csv")}
    for r in rows(folder, "Measure_Weight_Conversion.csv"):
        g = float(r["Measure_Weight_Conversion"] or 0)
        if r["Measure_Type_Code"] == USER_MEASURE and g > 0 and r["Food_Code"] in foods and r["Measure_Code"] in measures:
            foods[r["Food_Code"]]["m"].append([measures[r["Measure_Code"]], round(g, 2)])
    return {
        "source": "Canadian Nutrient File 2026, Health Canada. Contains information licensed under the "
                  "Open Government Licence – Canada.",
        "nutrients": [{"key": k, "name": n, "unit": u} for k, _, n, u in NUTRIENTS],
        "foods": sorted(foods.values(), key=lambda f: f["id"]),
    }


def add_names(data):
    """Each simple name's "n" is the name, "w" more words to find it by, "o" its place in the list."""
    foods = {f["id"]: f for f in data["foods"]}
    for f in foods.values():
        f.pop("s", None)
    names = set()
    with open(os.path.join(HERE, "simple_names.txt"), encoding="utf-8") as lines:
        for order, line in enumerate(l.strip() for l in lines):
            if not line or line.startswith("#"):
                continue
            code, rest = line.split(" ", 1)
            name, _, words = (p.strip() for p in rest.partition("|"))
            food = foods[int(code)]
            assert "s" not in food and name.lower() not in names, f"twice: {line}"
            names.add(name.lower())
            food["s"] = {"n": name, "w": words, "o": order}


def check(data):
    foods = data["foods"]
    assert len(foods) == 5993, len(foods)
    assert all(f["v"][0] is not None for f in foods), "every food has calories"
    souffle = next(f for f in foods if f["id"] == 2)
    assert souffle["name"] == "Cheese souffle" and souffle["v"][1] == 9.544, souffle["v"][:2]  # protein per 100 g
    assert ["100 ml", 40.15] in souffle["m"], souffle["m"]
    assert sum(len(f["m"]) for f in foods) > 20000


if __name__ == "__main__":
    if len(sys.argv) > 1:
        data = build(sys.argv[1])
    else:
        with open(OUT, encoding="utf-8") as f:
            data = json.load(f)
    add_names(data)
    check(data)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    named = sum("s" in f for f in data["foods"])
    print(f"{len(data['foods'])} foods, {named} with a simple name -> {OUT} ({os.path.getsize(OUT) // 1024} KB)")
