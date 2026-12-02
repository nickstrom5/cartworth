import Foundation

/// Query/product relevance scoring.
/// Store search engines return tangential products ("milk chocolate" for "milk"); every product
/// gets a 0…1 score so "best price" summaries only use true matches.
enum Match {
    static let relevant: Double = 0.55

    private static let stop: Set<String> = ["the", "a", "an", "of", "and", "or", "for", "with", "in", "to", "by", "fresh", "brand", "ct", "oz", "lb", "pack", "pk"]

    private static let synonyms: [String: [String]] = [
        "oatmilk": ["oat", "milk"], "oj": ["orange", "juice"], "tp": ["toilet", "paper"], "evoo": ["extra", "virgin", "olive", "oil"],
        "pb": ["peanut", "butter"], "pj": ["pajama"], "bsb": ["boneless", "skinless", "breast"], "bscb": ["boneless", "skinless", "chicken", "breast"],
        "hh": ["half", "half"], "half-and-half": ["half", "half"],
        // "100% Pure Pumpkin" is pumpkin puree (the Thanksgiving run, Dallas). Port of shared/match.js.
        "puree": ["pure"],
        // Toll House chocolate chips are "Morsels". Port of shared/match.js.
        "morsel": ["chip"], "morsels": ["chip"],
        // One spelling each ("bbq sauce" finds Barbecue Sauce, "black-eyed peas" Blackeye Peas).
        // One token each: split, the "in" of "Bone-In" hid the next words from the trap check. Port of shared/match.js.
        "bone-in": ["bonein"], "skin-on": ["skinon"],
        "barbecue": ["bbq"], "bar-b-q": ["bbq"], "blackeye": ["black", "eyed"], "blackeyed": ["black", "eyed"],
        // Kraft sells "Macaroni & Cheese"; shoppers type "mac and cheese". Port of shared/match.js.
        "mac": ["macaroni"],
    ]

    /// Phrases rewritten before tokenising, on both sides, so one product has one spelling: a dietary
    /// label is one claim ("gluten free stuffing" took half its credit from "Fat Free"), and regional
    /// names for one product (cornbread dressing, chitlins, prime rib, pernil, japchae, US yams). The
    /// Thanksgiving food styles run. Port of PHRASES in shared/match.js.
    private static let phrases: [(Rx, String)] = [
        (Rx("\\bgluten[- ]free\\b"), "glutenfree"),
        (Rx("\\b(?:dairy|milk)[- ]free\\b|\\bnon[- ]?dairy\\b"), "dairyfree"),
        (Rx("\\bmeat[- ]?free\\b|\\bmeatless\\b"), "meatless"),
        (Rx("\\bplant[- ]based\\b"), "plant"),
        (Rx("\\b(cornbread|oyster|sausage|southern|turkey) dressing\\b"), "$1 stuffing"),
        (Rx("\\bchitlins?\\b"), "chitterlings"),
        (Rx("\\bprime rib\\b"), "beef rib roast"), // BJ's "Boneless Pork Rib Roast" was Atlanta's prime rib
        (Rx("\\bpernil\\b"), "pork shoulder"),
        (Rx("\\b(?:japchae|jap chae|dangmyeon|dang myun)\\b"), "glass noodles"),
        (Rx("(?<!\\b(?:mountain|purple|chinese|japanese|white|african|true|ube) )\\byams?\\b"), "sweet potatoes"),
        // From re-scoring every cached Thanksgiving answer (18-19 Nov 2026). Port of shared/match.js.
        // "Bone In" with no hyphen scored 0.12 ('bone' is a pet-aisle trap): Stater Bros' $1.99/lb breast was hidden.
        (Rx("\\bbone[- ]in\\b"), "bonein"), (Rx("\\bskin[- ]on\\b"), "skinon"),
        // Label phrases that describe the product: Kroger's "Tender and Juicy Whole Frozen Turkey" ($0.99/lb,
        // hidden at 16 Kroger banners), "Broth Basted Turkey", "Dry Toasted" pecan pieces. ("Vitamin D" on
        // a milk label is forgiven in benignBefore, so the words still answer a search for vitamins.)
        (Rx("\\btender (?:and |n )?juicy\\b"), "juicy"), (Rx("\\bbroth[- ]basted\\b"), "basted"),
        (Rx("\\bdry[- ]toasted\\b"), "toasted"),
        // The trade's other names: "Whole Cranberry Sauce", "Crispy Fried Onions", brown-and-serve rolls.
        (Rx("\\bwhole cranberry sauce\\b"), "whole berry cranberry sauce"), (Rx("\\bcranberry sauce whole\\b(?! berr)"), "whole berry cranberry sauce"),
        (Rx("\\bcrispy fried onions?\\b|\\bfried onions? crispy\\b"), "french fried onion"),
        (Rx("\\bbrown (?:and |n )?serve rolls?\\b"), "brown and serve dinner roll"),
    ]

    /// Words that turn a product into something else when they follow the searched noun
    /// ("milk" -> "milk chocolate", "banana" -> "banana bread", "chicken" -> "chicken broth").
    private static let traps: Set<String> = [
        "chocolate", "candy", "cookie", "cracker", "cereal", "snack", "bread", "crumb", "muffin", "cake", "pie", "brownie", "donut",
        "sauce", "dressing", "soup", "broth", "stock", "bouillon", "seasoning", "marinade", "rub", "gravy", "mix", "powder",
        "drink", "juice", "smoothie", "shake", "yogurt", "creamer", "cheese", "noodle", "pasta", "ramen", "ricotta",
        "soap", "shampoo", "conditioner", "lotion", "candle", "freshener", "spray", "wipe", "detergent", "cleaner", "filter", "mug",
        "treat", "dog", "cat", "pet", "kibble", "bone", "infant", "toddler", "gummy", "gummies", "vitamin", "supplement",
        "extract", "syrup", "spread", "dip", "jam", "jelly", "preserve", "pudding", "gelatin", "hash", "fry", "surprise", "popsicle", "bar", "bite", "chip", "crisp",
        "nugget", "tender", "patty", "burger", "sausage", "jerky", "salad", "sandwich", "wrap", "pizza", "meal", "entree", "kit",
        // Compound-modifier nouns: "peanut butter", "cream cheese", "macaroni and cheese",
        // "beef base", "butter lettuce". Without these the head noun matched and the product
        // scored as a real hit. Every one is guarded by "not in the query" at the call site, so
        // searching for peanut butter still works.
        "peanut", "cream", "macaroni", "mac", "chili", "base", "lettuce", "dinner", "casserole", "bisque",
        // "Tomato Ketchup" was the best "tomatoes", "Spaghetti Squash" the best "spaghetti".
        "ketchup", "catsup", "paste", "squash",
        "tortillas", "manapua", "bao", "siopao", "fork", "spoon", "cutlery", "drop", "lozenge",
        "stew", "hummus", "pesto", "salsa", "guacamole", "dressing", "concentrate", "concentrated", "substitute", "flavoring",
        // Sam's "Kinder's Garlic Butter ... Crispy Tots" was Cheyenne's best "butter", "All Butter Panettone" its
        // butter in four more cities, and Vallarta's "Bravo Pavo Especias" its turkey breast (19 Nov 2026).
        "tot", "panettone", "especias",
        // Head nouns that make the searched word a modifier: "butter popcorn", "butter shrimp",
        // "all butter danish". Found in live Sam's Club and Costco results, where each produced an
        // absurd per-pound price that then set the scale of the per-store chart. Mirrors the same
        // addition in shared/match.js; the two must not diverge.
        "popcorn", "pretzel", "granola", "danish", "twist", "pastry", "scone", "croissant", "roll",
        "shrimp", "salmon", "tuna", "crab", "lobster", "scallop", "fish", "chicken", "beef", "pork",
        // The rest of the shellfish: "Garlic Butter Mussels" is seafood, not butter. "Oyster
        // mushrooms" are mushrooms: see benignBefore. Mirrors shared/match.js.
        "clam", "mussel", "oyster", "squid", "octopus",
        "turkey", "ham", "bacon", "steak", "ravioli", "lasagna", "pierogi", "dumpling", "taco", "burrito",
        "cupcake", "brownie", "toffee", "fudge", "caramel", "praline", "nut", "almond", "cashew", "pecan",
        // Single-serve and concentrated forms that cannot be compared on unit price with the thing
        // itself: a K-Cup box against ground coffee, a wellness shot against a carton of juice.
        // Found live at 16x to 59x the median. Mirrors shared/match.js.
        "pod", "keurig", "capsule", "shot", "concentrate", "instant", "powdered",
        // Non-food that shares a food word. "Body Butter" skincare matched a butter search at
        // $119/lb in live Sprouts results. NOT "pan" or "skillet": "Pan Pizza" is a real food and
        // adding them made a pizza search reject DiGiorno. Cookware is left to the plausibility
        // guard, which judges the unit price rather than guessing from the name.
        "skincare", "balm", "salve", "elixir", "tallow", "body", "wellness", "serum", "moisturizer",
        "cookware", "utensil",
        // Hardware that shares "aluminum foil" (a dryer-vent foil duct, HVAC foil tape). Mirrors shared/match.js.
        "duct", "hvac", "tape",
        "boiled", "deviled", "pickled",
        // Imitation products and prepared dishes. These eight words existed on the web and were
        // missing here, which is how "Best Choice Tastes Like Butter" — margarine — scored 0.920 on
        // the phone against 0.276 on the website and won the BEST PRICE card for a butter search,
        // and how a "Turkey, Sweet Potatoes Cranberries Recipe in Gravy" can of Whole Paws dog food
        // scored 0.800 here against 0.320 on the web and headlined "whole turkey".
        "margarine", "buttery", "imitation", "potato", "potatoes", "mashed", "gratin", "pilaf",
        "oil", "vinegar", "tea", "coffee", "cone", "waffle", "pancake", "bagel", "tortilla", "bun", "biscuit", "croissant",
        "pastry", "granola", "bouquet", "plant", "seed", "fertilizer", "toy", "costume", "card", "flavored", "flavor", "cream", "butter",
        // Legumes as a compound modifier: "Brown Sugar & Hickory Baked Beans" covered both words of
        // "brown sugar" and became the cheapest brown sugar at three chains. Safe for the basket
        // because a trap is skipped whenever the shopper typed it, so "green beans" is untouched.
        "bean", "lentil", "chickpea",
        // Bakery shapes that carry a fruit name: a "Cranberry Orange Walnut Boule" was Sam's Club's
        // headline price for fresh cranberries at $5.05/lb.
        "boule", "loaf", "baguette", "walnut", "pistachio",
        // Alcohol. Hard cider scored 0.80-0.90 against "apple cider" in every ZIP and at $170/gal
        // dragged the median far enough to move the plausibility floor. Guarded by the query, so
        // someone searching for wine or seltzer still finds it.
        "hard", "alcoholic", "beer", "ale", "lager", "ipa", "wine", "vodka", "whiskey", "whisky", "rum",
        "tequila", "bourbon", "liqueur", "brandy", "cocktail", "hopped", "cerveza", "seltzer",
        // Flyers print the grape, not the word "wine": JaM Cellars' "Butter" Chardonnay scored as
        // butter in the weekly-ad search. Mirrors shared/match.js.
        "chardonnay", "merlot", "cabernet", "pinot", "sauvignon", "riesling", "moscato", "zinfandel", "malbec",
        "prosecco", "stout", "perry", "cellars", "winery", "vineyard", "brewery", "brewing",
        // Health and beauty that borrows a food word: "Redken All Soft Heavy Cream Treatment" at
        // $632/gal was a relevant match for "heavy cream".
        "treatment", "tonic", "detox", "scalp", "hair", "cosmetic", "makeup", "deodorant",
        // Seasonings and dressings named after the dish. A 1.12 oz jar of "McCormick Pumpkin Pie
        // Spice" is correctly priced at $99.86/lb and has nothing to do with the price of a pie.
        "spice", "vinaigrette",
        // Christmas and Hanukkah look-alikes (ham glaze, cream cheese frosting, sardines in oil). Port of shared/match.js.
        "glaze", "frosting", "icing", "sardine", "anchovy", "mackerel", "herring",
        // Pie filling and marshmallows named after a Halloween treat: "Lucky Leaf Caramel Apple Fruit
        // Filling" answered "caramel apples", "Jet-Puffed Candy Corn Shaped Halloween Fall
        // Marshmallows" "halloween candy" (the Halloween run). Mirrors shared/match.js.
        "filling", "marshmallow",
        // Dough for the dish: "Traditional Prepared Tamale Masa" answered "tamales" (the Thanksgiving
        // food styles run). Mirrors shared/match.js.
        "masa",
        // "Tobagi Oyster Kimchi" answered "oysters" (Atlanta). Mirrors shared/match.js.
        "kimchi",
        // ALDI's "Chef's Cupboard Turkey Stuffing" answered "fresh turkey" (the Thanksgiving core list). Mirrors shared/match.js.
        // Costco's "Rodelle Gourmet Turkey Brine" answered Anchorage's "fresh turkey". Mirrors shared/match.js.
        "stuffing", "brine", "brining",
    ]

    /// Whole-name markers for things that are not groceries at all.
    ///
    /// The position-aware trap loop cannot see these: it skips any word sitting behind an "in" or
    /// "with" phrase (so "tuna in oil" is not penalised), and that is exactly where the giveaway
    /// lands in "Turkey in Disguise (Hardcover)". Mirrors shared/match.js.
    /// Supplements named after a food ("NaturesPlus Apple Pectin 500 mg Tablets" was Dallas's best
    /// "apples"). Port of SUPPLEMENT_RE in shared/match.js.
    /// A dose alone is not enough ("Milk with Vitamin D 400 IU" is milk); the pill's form word is.
    /// A processed form of fresh fruit ("Diced Canned Tomatoes"). Port of PROCESSED_FORM_RE.
    private static let processedFormRx = Rx("\\bin (?:light |heavy )?(?:syrup|juice)\\b|\\b(?:canned|diced|crushed|stewed|sun[- ]?dried|freeze[- ]?dried|dried|dehydrated|pureed?|frozen)\\b")
    private static let aLaRx = Rx("\\ba la\\b")
    private static let supplementRx = Rx("\\b(?:tablets?|caplets?|softgels?|vegcaps?|veggie caps|lozenges?|chewables?)\\b")
    private static let wantsSupplementRx = Rx("\\b(?:tablets?|caplets?|capsules?|softgels?|supplements?|vitamins?|pectin|lozenges?|chewable|mg|mcg)\\b")
    /// Party goods, kitchen tools and costume pieces a shopper may search for, so asking for one
    /// finds it: a tablecloth, an eye mask, an ice mold, baking pans, a carving light (the third
    /// Halloween run), and Thanksgiving's table and roasting pan: a centerpiece, a gravy boat, a pie
    /// crust shield, oven bags (the Thanksgiving core list). Port of NON_FOOD_RE in shared/match.js.
    private static let nonFoodRx = Rx("\\b(?:(?:eye |face |sheet |sleep )?masks?|(?:ice |candy |chocolate |silicone |cake |cookie )?molds?|moulds?|tablecloths?|table ?covers?|table runners?|placemats?|napkins?|paper (?:plates?|cups?|bowls?|towels?)|(?:dessert|dinner|party|luncheon|beverage|cocktail) plates?|stencils?|balloons?|(?:glow|magic|bubble|wizard|witch|fairy|pumpkin|light-?up) wands?|glow sticks?|scratch art|coloring (?:books?|pages)|stickers?|costumes?|carving (?:kits?|tools?|sets?)|craft kits?|(?:baking|cake|muffin|loaf|sheet|roasting|bundt|pie|springform|cupcake) pans?|bakeware|silicone|\\d+ in 1 lights?|flashlights?|night ?lights?|tea lights?|wax melts?|candles?|centerpieces?|gravy boats?|gravy separators?|basters?|pie (?:crust )?shields?|(?:roasting|roaster|turkey) racks?|roaster pans?|foil roasters?|oven (?:[a-z]+ )?bags?|turkey lifters?|(?:meat |oven )?thermometers?|cookie cutters?|(?:dish|kitchen|hand|tea) towels?|plush)\\b")
    private static let nonGroceryRx = Rx("\\b(?:satin flowers?|silk flowers?|artificial flowers?|faux|hardcover|paperback|board book|audiobook|dvd|blu-?ray|vinyl record|jigsaw|puzzle|stainless steel|tumbler|cookbook|gift card|apparel|t-shirt|lawn|light-?up|led lights?|string lights|inflatable|ornaments?|wreaths?|garland|tree topper|gift wrap|wrapping paper|nativity|figurines?|pajamas|sweater|scrub|dolls?|gift bags?|battery[- ]operated|books?|scented)\\b")

    /// Imitation markers: a product that says it merely tastes like the thing is not the thing.
    /// Flavoured waters named after the drink they taste of ("Spiced Cider Sparkling Water" is not
    /// sparkling cider). Mirrors WATER_DRINK_RE / WANTS_WATER_RE in shared/match.js.
    /// Baby FOOD by what it is, not the word 'baby' (Baby Spinach and Baby Carrots are vegetables).
    /// Mirrors BABY_PRODUCT_RE / WANTS_BABY_RE in shared/match.js.
    private static let babyProductRx = Rx("\\bbaby (?:foods?|formula|wipes?|puree|cereal|shampoo|lotion|wash|oil|powder|snacks?|puffs|teethers?|yogurt melts)\\b|\\bgerber\\b|\\bbeech-?nut\\b|\\bstage [1-4]\\b|\\bfor babies\\b")
    private static let wantsBabyRx = Rx("\\bbaby (?:food|formula|cereal|wipes?)\\b|\\bformula\\b|\\bgerber\\b|\\bbeech-?nut\\b|\\binfant\\b|\\btoddler\\b")
    /// Fresh fruit bought loose (not vegetables: frozen green beans answer "green beans"). Port of FRESH_FRUIT_RE.
    private static let freshFruitRx = Rx("\\b(?:mandarins?|clementines?|tangerines?|bananas?|plantains?|apples?|oranges?|lemons?|limes?|grapefruits?|avocados?|mangos?|mangoes|pears?|peach(?:es)?|nectarines?|plums?|kiwis?|grapes?|strawberr(?:y|ies)|blueberr(?:y|ies)|raspberr(?:y|ies)|blackberr(?:y|ies)|cherr(?:y|ies)|pineapples?|melons?|watermelons?|cantaloupes?|tomato(?:es)?)\\b")
    private static let waterDrinkRx = Rx("\\b(?:sparkling|mineral|spring|flavou?red|still|infused) water\\b|\\bseltzer\\b|\\bla croix\\b")
    private static let wantsWaterRx = Rx("\\bwater\\b|\\bseltzer\\b|\\bla croix\\b")
    /// Juice-flavoured drinks: Costco's "Sunny D Citrus Punch", filed under Orange Juice, was
    /// Minneapolis's best orange juice. Port of JUICE_IMPOSTOR_RE in shared/match.js.
    private static let juiceImpostorRx = Rx("\\bpunch\\b|\\b(?:orange|lemon|lime|cherry|grape|power|gator)ade\\b|\\bjuice (?:drink|beverage|cocktail blend)s?\\b|\\bsunny ?d\\b|\\bhi[- ]?c\\b|\\bkool[- ]?aid\\b|\\bcapri ?sun\\b|\\btampico\\b|\\bdrink mix\\b")
    private static let wantsJuiceDrinkRx = Rx("\\bpunch\\b|\\bdrinks?\\b|\\bbeverage\\b|\\bsunny ?d\\b|\\bhi[- ]?c\\b|\\bkool[- ]?aid\\b|\\bcapri ?sun\\b|\\btampico\\b")
    private static let juiceWordRx = Rx("\\bjuice\\b")
    private static let imitationRx = Rx("\\btastes?\\s+like\\b|\\bimitation\\b|\\b(?:butter|cheese|milk|meat|crab)[- ]style\\b|\\balternative to\\b|\\bsubstitute\\b")
    /// ...unless the shopper is looking for the imitation category itself, in which case a name
    /// like "Tastes Like Butter Margarine" is exactly what they asked for.
    private static let imitationCategoryRx = Rx("\\bmargarine|spreads?|substitutes?|alternatives?|non-?dairy|plant[- ]?based|vegan\\b")

    /// Qualifiers that turn a trap noun back into an ordinary description of the searched product.
    ///
    /// "Sweet Cream Butter" is the standard US label for plain butter — Land O'Lakes, Kirkland and
    /// every ALDI store brand use it — but 'cream' is a trap so that "cream cheese" does not score
    /// as cheese. Plain butter scored 0.40 and lost to spreadable blends at 0.97.
    /// From the Christmas run: "Sprinkles Mix" is sprinkles, "Ocean Spray" is a brand, a "Juice Cocktail" is juice.
    private static let benignAfter: [String: Set<String>] = ["cream": ["sweet", "whipping"], "mix": ["sprinkle"], "spray": ["ocean"], "cocktail": ["juice"], "concentrate": ["from"], "squash": ["zucchini", "yellow", "summer", "butternut", "acorn"]]
    /// A trap noun forgiven when the next word names what it is: "King Oyster Mushrooms" are
    /// mushrooms. Mirrors BENIGN_BEFORE in shared/match.js.
    /// "Pecan Smoked Andouille" is smoked over pecan wood; PET is a brand of evaporated milk, not pet food.
    /// "Vitamin D" (or "Vitamins A & D") on a label is a fortification, not the supplement aisle; roll
    /// butter is butter in a roll. Port of BENIGN_BEFORE in shared/match.js.
    private static let benignBefore: [String: Set<String>] = ["oyster": ["mushroom"], "bread": ["flour"], "pecan": ["smoked", "wood"], "pet": ["evaporated"], "vitamin": ["d", "a"], "roll": ["butter"]]
    /// The index of the word before a "Vitamin D" label that sits between a base and its noun
    /// ("Evaporated Vitamin D Milk"), or before the noun. Port of beforeLabel in shared/match.js.
    private static func beforeLabel(_ words: [String], _ headIdx: Int) -> Int {
        func at(_ i: Int) -> String? { i >= 0 && i < words.count ? words[i] : nil }
        var i = headIdx - 1
        if at(i) == "added" { i -= 1 }
        guard at(i) == "d" else { return headIdx - 1 }
        i -= 1
        if at(i) == "and" { i -= 1 }
        if at(i) == "a" { i -= 1 }
        return at(i) == "vitamin" ? i - 1 : headIdx - 1
    }

    /// How the food is kept, not what it is. Only these are forgiven when the retailer's own
    /// category is exactly what was searched. 'dried' is deliberately absent: dried cranberries are
    /// a different commodity from fresh ones and sell at a wildly different price per pound.
    private static let storageState: Set<String> = ["frozen", "chilled", "refrigerated"]
    /// Named cheeses, as traps for the dairy searches only: Trader Joe's "Raw Milk Cave Aged Le
    /// Gruyère" ($19.99/lb, no word "cheese") scored 0.81 for "milk" and was named on the milk card
    /// (the 3 Nov review recording). For other searches a cheese name is a flavour ("White Cheddar
    /// Popcorn"). Port of CHEESE_NAMES / HEAD_TRAPS in shared/match.js.
    private static let cheeseNames: Set<String> = ["gruyere", "cheddar", "mozzarella", "parmesan", "parmigiano", "reggiano", "pecorino", "asiago", "brie",
        "camembert", "gouda", "havarti", "fontina", "provolone", "muenster", "colby", "monterey", "swiss", "emmental", "emmentaler", "comte",
        "jarlsberg", "manchego", "feta", "chevre", "gorgonzola", "roquefort", "stilton", "mascarpone", "burrata", "halloumi", "paneer",
        "raclette", "cotija", "queso", "fromage", "kase", "cheesecake"]
    /// Gravy granules are a dry mix: Grocery Outlet's "Bisto Gravy Granules" was Portland's and Washington's
    /// best "gravy" by weight against jars (19 Nov 2026). For gravy only; see HEAD_TRAPS in shared/match.js.
    /// Farina is a wheat cereal (Bravo's "Sa Farina Cream", filed under Heavy Cream; 20 Nov 2026), but only
    /// beside cream and milk: "Farina 00" is Italian flour. Port of NOT_DAIRY_WORDS in shared/match.js.
    private static let headTraps: [String: Set<String>] = ["milk": cheeseNames.union(["farina"]), "cream": cheeseNames.union(["farina"]), "butter": cheeseNames, "gravy": ["granule"]]
    /// Plant bases in front of the noun make a different product ("almond milk").
    private static let altBase: Set<String> = ["almond", "oat", "oatmilk", "soy", "coconut", "cashew", "rice", "hemp", "macadamia", "pea", "plant", "pistachio", "flax", "banana", "evaporated", "condensed", "powdered", "dry", "goat"]
    /// Prepared/processed forms are still the product but rarely what a price-checker wants.
    private static let mild: Set<String> = ["frozen", "dried", "liquid", "breaded", "stuffed", "rotisserie", "cooked", "grilled", "fried", "marinated", "seasoned", "smoked", "glazed", "sweetened", "mini", "snack", "kids",
        // "Candied Pecans" answered Dallas's "pecans" (the Thanksgiving core list). Mirrors shared/match.js.
        "candied"]
    /// Flavors make it a different product for comparison ("chocolate milk" vs "milk").
    private static let flavor: Set<String> = ["chocolate", "strawberry", "vanilla", "banana", "caramel", "mocha", "cinnamon", "honey", "maple", "pumpkin", "peppermint", "cookie", "cherry", "blueberry", "raspberry", "peach", "mango", "coconut", "hazelnut", "flavored", "flavor"]
    /// Flavours that ARE the product when the shopper names it: candy canes are peppermint. Keyed by
    /// a word of the query. Mirrors INHERENT_FLAVOR in shared/match.js.
    private static let inherentFlavor: [String: Set<String>] = ["cane": ["peppermint"], "bark": ["peppermint", "chocolate"], "fudge": ["chocolate"], "brownie": ["chocolate"], "truffle": ["chocolate"], "cocoa": ["chocolate"], "tomato": ["cherry"], "tomatoes": ["cherry"]]
    /// Qualifiers that are just variants (never penalized).
    /// Words that describe, rather than change, what a particular query asks for ("Beef Ribeye
    /// Steak" answers "steak", a Cabernet answers "wine"). Port of QUERY_ALLOWS in shared/match.js.
    private static let beefCut = ["beef", "bone", "frozen", "smoked"]
    private static let animals = ["beef", "pork", "chicken", "turkey", "lamb", "bone", "frozen", "smoked"]
    private static let alcoholWords = ["wine", "red", "white", "rose", "sparkling", "chardonnay", "merlot", "cabernet", "pinot", "sauvignon", "riesling", "moscato", "zinfandel", "malbec", "prosecco", "cellars", "winery", "vineyard", "brut", "champagne", "cava"]
    private static let queryAllows: [String: Set<String>] = [
        "wine": Set(alcoholWords), "prosecco": Set(alcoholWords), "champagne": Set(alcoholWords),
        "steak": Set(beefCut), "ribeye": Set(beefCut), "brisket": Set(beefCut), "rib": Set(animals), "chop": Set(animals), "roast": Set(animals + ["stuffed"]), "tenderloin": Set(animals),
        "sirloin": Set(animals), "wing": Set(animals), "dog": Set(animals + ["frank"]), "frank": Set(animals), "brat": Set(animals + ["beer"]), "sausage": Set(animals),
        "turkey": ["frozen"], "ham": ["honey", "spiral", "smoked", "pork", "glazed", "cooked"],
        "bun": ["hot", "dog", "hamburger", "seed", "sesame"], "croissant": ["butter", "mini"], "flower": ["bouquet", "cut", "mixed"],
        "pumpkin": ["pie", "carving"], "stuffing": ["mix", "turkey", "chicken", "cornbread", "herb", "seasoned", "broth", "flavor", "flavored"],
        "candy": ["snack", "halloween", "chocolate", "assortment"], "wrapper": ["wrap", "round", "frozen"], "chip": ["potato", "tortilla", "kettle"],
        "tortilla": ["taco", "soft"], "tortillas": ["taco", "soft"], "chocolate": ["bar", "dark"], "pea": ["dry", "dried"], "peas": ["dry", "dried"], "filling": ["mix"],
        "watermelon": ["mini", "seedless", "personal"], "bar": ["oat", "honey"],
        "bacon": ["smoked", "hardwood", "pork"],
        // Chitterlings and andouille are pork, tamales come pork, chicken or cheese, tres leches is a
        // cake, flan is caramel custard, boxed mac and cheese is a "Dinner", japchae's glass noodles
        // are sweet potato starch (the Thanksgiving food styles run). Port of shared/match.js.
        "chitterling": ["pork", "frozen", "cleaned"], "andouille": ["sausage", "pork", "chicken", "smoked", "cajun"],
        // Sold frozen ("Pamana Frozen Lumpia Wrapper" was refused in Houston). Port of shared/match.js.
        "tamale": ["pork", "chicken", "beef", "cheese", "bean", "sweet", "red", "green", "frozen"], "crust": ["frozen", "pastry", "graham", "cracker", "butter", "buttery"], "lech": ["cake"], "flan": ["caramel"],
        "macaroni": ["dinner"], "glass": ["sweet", "potato", "starch"],
        // Turkey gravy is gravy, a condensed soup is the soup, a pie crust is pastry (the Thanksgiving core list). Port of shared/match.js.
        "gravy": ["turkey", "chicken", "beef", "pork", "flavor", "flavored"], "soup": ["condensed"],
        // The cheapest row is the store brand and its label describes it: ALDI's "Real Chicken Broth Stuffing
        // Mix", "Beef Flavored" gravy, a "Graham Cracker" crust, Costco's "All Butter Dinner Rolls" (19 Nov 2026).
        "roll": ["butter", "buttery"],
    ]
    /// Products that normally come in flavours. Port of FLAVOR_OK_HEADS.
    private static let flavorOkHeads: Set<String> = ["roast", "flan", "lech", "bar", "chip", "cereal", "candy", "soda", "bread", "ham", "meat", "cracker", "cookie", "sauce", "bean", "granola", "applesauce"]
    /// Compound names that are a different product. Ports of HEAD_COMPOUNDS / MODIFIER_COMPOUNDS.
    private static let headCompounds = ["peanut butter cup", "bacon bit", "corn flake", "corn tortilla", "flour tortilla", "celery salt", "celery seed",
        "onion salt", "garlic salt", "yogurt raisin", "yogurt covered", "yogurt pretzel", "wine glass", "glass set", "champagne flute",
        "sugar free", "charcoal toothpaste", "chocolate milk",
        // A pumpkin pie is not a pumpkin (Halloween). Port of shared/match.js.
        "pumpkin pie",
        // Celery root is another vegetable (Thanksgiving, NYC). Port of shared/match.js.
        "celery root",
        // King oyster mushrooms are not oysters (Houston). Port of shared/match.js.
        "oyster mushroom",
        // Snack sticks ("Archer Beef Sticks with Prime Rib", Atlanta). Port of shared/match.js.
        "beef stick", "meat stick",

        // Brown Turkey is a fig (Key Food's "Brown Turkey Fig Tree" answered "fresh turkey"). Port of shared/match.js.
        "turkey fig",
        // Onion rings, celery soda, marshmallow Fluff and Peeps chicks (no aisle, 15 Nov 2026). Port of shared/match.js.
        "onion ring", "celery soda", "marshmallow fluff", "marshmallow creme", "marshmallow cream", "marshmallow chick", "marshmallow bunny",
        // Turkey is a wheat: Costco's "Lehi Roller Mills Turkey Flour, 25 lbs" answered "turkey" (18 Nov 2026). Port of shared/match.js.
        "turkey flour",
        // Celery cabbage is napa cabbage: Safeway's was Wilmington's runner-up for "celery" (19 Nov 2026).
        "celery cabbage", "celery flake",
        // Amish roll butter is butter: with "butter" allowed on a roll it answered "rolls" (the review of this change, 19 Nov 2026).
        "roll butter"].map { tokens($0) }
    private static let modifierCompounds = ["baking soda", "cooking wine", "creme egg", "cadbury egg", "chocolate egg", "plastic egg", "mini egg",
        "candy corn", "corned beef brisket", "cottage cheese", "salisbury steak",
        // Scallions are not onions (Thanksgiving, NYC). Port of shared/match.js.
        "green onion", "spring onion",
        // Knob onions are spring onions; filled milk is not evaporated milk (Thanksgiving core list, 13 Nov 2026).
        "knob onion", "filled milk",
        // Chinese celery is a leaf vegetable of its own (Woodman's, Milwaukee). Port of shared/match.js.
        "chinese celery",
        // Fruit and nut butters, and margarine that says so. Port of shared/match.js.
        "apple butter", "pumpkin butter", "shea butter", "cocoa butter", "not butter",
        // Nut and seed butters, said outright now that a plant base is no penalty for a vegan search. Port of shared/match.js.
        "almond butter", "cashew butter", "coconut butter", "sunflower butter", "seed butter", "cookie butter", "fig butter",
        // A chuck cross rib roast is shoulder, not prime rib (El Paso). Port of shared/match.js.
        "cross rib"].map { tokens($0) }
    /// Sauces named for another base, when the search is for cranberry sauce only (Stonewall Kitchen's
    /// "Horseradish Sauce, Cranberry", B.Bob's "Cranberry Chipotle Sauce", 20 Nov 2026): under any sauce
    /// search they refused Trader Joe's "Habanero Hot Sauce" for "habanero sauce". Port of
    /// CRANBERRY_SAUCE_OTHER_BASES in shared/match.js.
    private static let cranberrySauceOtherBases = ["horseradish sauce", "chipotle sauce", "dipping sauce", "apple sauce", "barbecue sauce", "bbq sauce", "hot sauce"].map { tokens($0) }
    /// "cranberry sauce", "whole berry cranberry sauce", "jellied cranberry sauce".
    private static func cranberrySauceQuery(_ qt: [String]) -> Bool { qt.last == "sauce" && qt.contains(where: { $0.hasPrefix("cranberr") }) }
    private static func stem(_ w: String) -> String { w.hasSuffix("s") ? String(w.dropLast()) : w }
    private static func hasPhrase(_ words: [String], _ phrase: [String]) -> Bool {
        guard !phrase.isEmpty, words.count >= phrase.count else { return false }
        for i in 0...(words.count - phrase.count) where phrase.indices.allSatisfy({ stem(words[i + $0]) == stem(phrase[$0]) }) { return true }
        return false
    }
    /// Canned and dried forms of vegetables and meats. Ports of FRESH_VEG_MEAT_RE / SHELF_FORM_RE.
    /// Cuts of a bird or animal ("Chicken Drumsticks" filed under Chicken Wings). Port of CUTS.
    private static let cuts: Set<String> = ["wing", "drumstick", "thigh", "breast", "leg", "tenderloin", "tender", "gizzard", "liver", "neck", "quarter", "drumette"]
    private static let champagneGrapesRx = Rx("\\bchampagne grapes?\\b")
    private static let grapeRx = Rx("\\bgrape")
    /// Ports of NON_FOOD_CATEGORY_RE, LUNCH_*_RE, PRODUCE_HEAD_RE, PRODUCE_WORD_RE (the state x holiday audit).
    private static let nonFoodCategoryRx = Rx("\\b(?:supplements?|vitamins?|cough|cold and flu|pain relief|first aid|toothpicks?|party (?:supplies|decorations)|decorations?|decor|gift bags?|crafts?|disposable|cutlery|utensils?|tableware|paper (?:goods|products)|napkins?|herbal tea|pet (?:food|treats|supplies)|dog|cat|cooking bags?|oven bags?)\\b")
    private static let lunchNameRx = Rx("\\b(?:deli|sliced|lunchmeat|lunch meat|cold cuts?)\\b")
    private static let lunchCatRx = Rx("\\b(?:deli|lunch ?meats?|lunchmeat|cold cuts?)\\b")
    private static let produceHeadRx = Rx("^(?:asparagus|carrot|celery|onion|cabbage|potato|cilantro|parsley|basil|choy|broccoli|spinach|kale|lettuce|mushroom|pepper|cucumber|zucchini|garlic|ginger|scallion|avocado)$")
    /// Shallots and leeks added from Las Vegas ("Onions Shallots" answered "onions").
    private static let produceWordRx = Rx("^(?:shallot|leek|onion|tomato|tomatoe|jalapeno|pepper|garlic|carrot|celery|potato|lime|lemon|apple|banana|strawberry|blueberry|mango|pineapple|cucumber|spinach|kale|cilantro|parsley|basil|mushroom|corn|pea|bean|avocado)$")
    /// "pumpkin" alone is a pumpkin to carve, not a mini or ornamental one or a licensed novelty
    /// (the Halloween run), nor "Tiger Striped Pumpkin" (the rerun). These are produce filed under
    /// Pumpkin, so this rule is about size. Port of DECORATIVE_PUMPKIN_RE.
    private static let decorativePumpkinRx = Rx("\\b(?:mini|miniature|ornamental|decorative|decor|jack be little|wee b(?:ee)? little|tigers?|licensed)\\b")
    /// ...and a pumpkin, not a thing shaped like one: sold by the pound, in a produce aisle,
    /// weighing pounds, or named as one. Not by word order: the first version accepted names that
    /// END in "Pumpkin", and the live rerun (26 Oct) found ALDI's "Kirkton House Fall Napkins,
    /// Pumpkin" best in nine states and Martin's "BGL Pumpkin RSN" (a bagel) in Baltimore, while
    /// "Pumpkin, Casper" failed. A whole-pumpkin name is only pumpkin words, or carries a mark only a
    /// whole pumpkin has (Jack-O-Lantern, Heirloom, Carving, a variety). A party, paper-goods or
    /// bakery aisle is evidence against. Ports of the same names in shared/match.js.
    private static let produceCategoryRx = Rx("\\b(?:produce|vegetables?|veggies|fruits?|pumpkins?|squash|gourds?)\\b")
    private static let notProduceCategoryRx = Rx("\\b(?:party|paper|napkins?|tableware|disposables?|bakery|breads?|baked|pastr(?:y|ies)|bagels?|donuts?|muffins?|decor|decorations?|crafts?|candy|snacks?|beer|wine|spirits|coffee|beverages?|home|kitchen|frozen|canned)\\b")
    private static let produceAisleRx = Rx("\\b(?:produce|vegetables?|veggies)\\b")
    private static let pumpkinVarieties: [String] = ["casper", "sparkler", "cinderella", "fairytale", "jarrahdale", "howden", "lumina", "knucklehead", "lolita", "connecticut", "galeux", "eysines", "porcelain", "warty", "goblin", "kabocha", "cushaw", "rouge", "vif", "etampes", "musque", "provence", "valenciano", "peanut"]
    private static let pumpkinMarks: Set<String> = Set(["lantern", "heirloom", "carving"] + pumpkinVarieties)
    private static let pumpkinWords: Set<String> = Set(["pumpkin", "pie", "sugar", "jack", "o", "each", "ea", "ct", "count", "lb", "pound", "oz", "size", "assorted", "color", "colour", "variety", "large", "medium", "small", "jumbo", "extra", "giant", "big", "max", "field", "orange", "white", "green", "red", "blue", "gray", "grey", "tan", "bin", "weight", "between", "approx", "approximately", "avg", "average", "organic", "fresh", "local", "locally", "grown", "regular", "whole", "halloween", "fall", "autumn", "harvest", "per", "x", "to", "and", "or", "mini", "miniature", "wee", "b", "bee", "little", "lil", "ornamental", "baby", "boo", "tiger", "stripe", "striped"] + Array(pumpkinMarks))
    private static let pumpkinNumberRx = Rx("^\\d+(?:\\.\\d+)?(?:lb|oz|ct)?$")
    private static let wholePumpkinMinOz = 32.0
    private static func wholePumpkinName(_ words: [String]) -> Bool {
        guard words.contains("pumpkin") else { return false }
        if words.contains(where: { pumpkinMarks.contains($0) }) { return true }
        return words.allSatisfy { pumpkinWords.contains($0) || pumpkinNumberRx.test($0) }
    }
    private static func wholePumpkin(words: [String], category: String?, dim: Dim?, base: Double?, soldBy: SoldBy) -> Bool {
        let cat = normalize(category ?? "")
        if notProduceCategoryRx.test(cat) && !produceAisleRx.test(cat) { return false }
        if soldBy == .lb { return true }
        if produceCategoryRx.test(cat) { return true }
        if dim == .weight, let b = base, b >= wholePumpkinMinOz { return true }
        return wholePumpkinName(words)
    }
    /// A dish named as a flavour: "Tootsie Pops Assorted Caramel Apple Pops Variety Pack" was the
    /// best caramel apples in Anchorage and Honolulu (the live rerun). Ports of FLAVOUR_DISH_RE and
    /// FLAVOUR_FORM_RE.
    private static let flavourDishRx = Rx("\\b(?:caramel|candy|candied) apples?\\b|\\b(?:pumpkin|apple|pecan|sweet potato) pies?\\b")
    private static let flavourFormRx = Rx("\\b(?:pops?|lollipops?|suckers?|hard candy|candies|taffy|chews?|gum|jelly beans?|gumm(?:y|ies)|scented|scents?|fragrance|coffee|creamer|k-?cups?|pods|lip balm|balm|lotion|soap|syrup|soda|latte|tea bags?|flavou?r(?:ed|s)?|variety pack)\\b")
    /// A pumpkin sold by the piece with a net weight under 2 lb is a can: Walmart's "Great Value
    /// Pumpkin", 15 oz (the rerun). Port of CANNED_PUMPKIN_MAX_OZ.
    private static let cannedPumpkinMaxOz = 32.0
    /// "canned pumpkin" and "pumpkin puree" ask for the can: the whole-pumpkin rules stay out of them,
    /// and a can answers both whatever its label says (Libby's "100% Pure Pumpkin" scored 0.06 against
    /// "canned pumpkin"; the Thanksgiving core list). Ports of PUMPKIN_CAN_WORDS and cannedPumpkin().
    private static let pumpkinCanWords = ["canned", "pure"]
    private static let beanKinds: Set<String> = ["green", "lima", "mung", "black", "kidney", "pinto", "fava", "navy", "garbanzo", "cannellini", "butter",
        "baked", "refried", "jelly", "coffee", "vanilla", "wax", "soy", "adzuki", "azuki", "red", "white", "northern", "pink", "mayocoba",
        "cranberry", "broad", "string", "snap", "romano", "runner", "yellow", "chili"]
    private static let sameBean: [String: Set<String>] = ["green": ["string", "snap", "romano", "runner"]]
    private static let blendVegetableRx = Rx("^(?:carrot|corn|peas?|potato|parsnip|cauliflower|broccoli|squash|zucchini|tomato|tomatoe)$")
    /// ...but a small pumpkin-something that is another food is not the can: gummy "Mello Creme
    /// Pumpkins" were Weis's canned pumpkin, a bakery "Pie, Pumpkin" C-Town's, pumpkin porridge H Mart's
    /// (20 Nov 2026). A pie pumpkin in a filling or canned aisle is the variety, canned. Ports of
    /// NOT_A_PUMPKIN_CAN_NAME_RE, NOT_A_PUMPKIN_CAN_AISLE_RE, PIE_WORD_RE, PIE_PUMPKIN_CAN_RE, CAN_AISLE_RE.
    private static let notAPumpkinCanNameRx = Rx("\\b(?:candy|candies|gumm(?:y|ies)|creme|porridge|croquettes?|dumplings?|mochi|rice cakes?|noodles?|jams?|spreads?|honey|sauces?|lentils?|oats?|oatmeal|yog(?:h)?urts?|cheesecakes?|seeds?|kernels?|paint|acrylic|crafters?|sticks?|snacks?|bites?|breads?|muffins?|spice|latte|coffee|butter|ravioli|pasta|bars?|cookies?|granola|cereal|puffs?|chips?|crackers?|treats?|dogs?|cats?|baby|toddler|pouch(?:es)?|smoothies?|kefir|ice cream|soup|bisque|cakes?|donuts?|pancakes?|waffles?|beer|ale)\\b")
    private static let notAPumpkinCanAisleRx = Rx("\\b(?:candy|candies|gumm(?:y|ies)|oats?|oatmeal|cereal|paint|crafts?|snacks?|bites?|yog(?:h)?urts?|cheesecakes?|bakery|desserts?|pies?(?! filling)|baby|seeds?|nuts?|spices?|coffee|beverages?)\\b")
    private static let pieWordRx = Rx("\\bpies?\\b")
    private static let piePumpkinCanRx = Rx("\\bpie pumpkin\\b")
    private static let canAisleRx = Rx("\\b(?:fillings?|canned|cans?|baking)\\b")
    private static func cannedPumpkin(name: String, category: String?, nameTok: Set<String>, catTok: Set<String>, dim: Dim?, base: Double?, soldBy: SoldBy) -> Bool {
        if soldBy == .lb { return false }
        let nameN = normalize(name), aisleN = normalize(category ?? "")
        if notAPumpkinCanNameRx.test(nameN) || notAPumpkinCanAisleRx.test(aisleN) { return false }
        if pieWordRx.test(nameN) && !(piePumpkinCanRx.test(name) && canAisleRx.test(aisleN)) { return false }
        if ["canned", "can", "pure"].contains(where: { nameTok.contains($0) }) || catTok.contains("canned") { return true }
        if dim == .weight, let b = base, b > 0, b < cannedPumpkinMaxOz { return true }
        return false
    }
    /// A turkey search names the part it wants; "turkey" with none named is the bird. Ground turkey, a
    /// wing, deli slices and necks answered "turkey", "frozen turkey" and "fresh turkey" in Newark, and
    /// deli turkey "turkey breast" (the Thanksgiving core list). Ports of TURKEY_PART_RE and otherTurkeyPart().
    private static let turkeyPartRx = Rx("\\b(?:ground|breasts?|tenderloins?|cutlets?|deli|sliced|lunch ?meat|lunchmeat|bacon|sausages?|kielbasa|burgers?|patt(?:y|ies)|meatballs?|legs?|drumsticks?|wings?|thighs?|necks?|gizzards?|giblets?|franks?|hot ?dogs?|pastrami|salami|pepperoni|ham|bologna|jerky|sticks?|strips?|chili|tails?|backs?|links?|pot pies?|shaved|(?:ultra )?thin|oven roasted|peppered|no salt|in house|herb|mesquite|cajun)\\b")
    private static let withTailRx = try! NSRegularExpression(pattern: "\\bwith\\b.*$")
    private static func turkeyPartStem(_ w: String) -> String {
        let v = w.replacingOccurrences(of: " ", with: "")
        if v.hasSuffix("ies") { return String(v.dropLast(3)) + "y" }
        return v.hasSuffix("s") ? String(v.dropLast()) : v
    }
    private static func otherTurkeyPart(query: String, nameNorm: String, category: String?) -> Bool {
        let want = Set(turkeyPartRx.matches(normalize(query)).compactMap { $0.first ?? nil }.map(turkeyPartStem))
        let head = withTailRx.stringByReplacingMatches(in: nameNorm, range: NSRange(nameNorm.startIndex..., in: nameNorm), withTemplate: "")
        var parts = turkeyPartRx.matches(head).compactMap { $0.first ?? nil }.map(turkeyPartStem)
        if lunchCatRx.test(normalize(category ?? "")) { parts.append("deli") }
        // The aisle names the part when the name does not ("Butterball Natural Roast Gold Turkey" in Turkey Breast).
        if !Rx("\\bwhole\\b").test(normalize(category ?? "")) { parts += turkeyPartRx.matches(normalize(category ?? "")).compactMap { $0.first ?? nil }.map(turkeyPartStem) }
        // Deli turkey is mostly sliced breast: "turkey lunch meat" is answered by "Turkey Breast Lunch Meat".
        let deli = ["deli", "sliced", "lunchmeat", "shaved", "thin", "ultrathin", "ovenroasted", "peppered", "nosalt", "inhouse", "herb", "mesquite", "cajun"]
        let deliOk: Set<String> = deli.contains(where: { want.contains($0) }) ? Set(deli + ["breast"]) : []
        return parts.contains { !want.contains($0) && !deliOk.contains($0) }
    }
    /// A cut is not the bird: Costco's "Fresh Hen Turkey" (a whole bird), filed under Turkey Breast,
    /// scored 0.88 for "turkey breast" in Phoenix (13 Nov 2026). Port of wholeBirdForCut().
    private static let poultryCutRx = Rx("\\b(?:breasts?|tenderloins?|tenders?|cutlets?|thighs?|wings?|drumsticks?|drummies|legs?|necks?|quarters?)\\b")
    private static let wholeBirdRx = Rx("\\b(?:whole|hens?|toms?|young turkey|fryers?|roasters?|broilers?|rotisserie|birds?)\\b")
    private static func wholeBirdForCut(query: String, nameNorm: String) -> Bool {
        let q = normalize(query)
        return Rx("\\b(?:turkey|chicken)\\b").test(q) && poultryCutRx.test(q) && wholeBirdRx.test(nameNorm) && !poultryCutRx.test(nameNorm)
    }
    private static let birdSoldRx = Rx("\\b(?:frozen|fresh|grade a|young|hens?|toms?|\\d+ ?(?:to \\d+ ?)?(?:lbs?|pounds?)(?: (?:and|&) (?:up|over))?|(?:under|over|less than) \\d+ ?(?:lbs?|pounds?))\\b")
    private static func wholeBirdImplied(_ nameNorm: String) -> Bool {
        Rx("\\bturkeys?\\b").test(nameNorm) && birdSoldRx.test(nameNorm) && turkeyPartRx.matches(nameNorm).isEmpty && !lunchNameRx.test(nameNorm)
    }
    /// "fresh" is a stop word, but "fresh turkey" is not a frozen one: a $0.84/lb frozen bird was
    /// Newark's best fresh turkey (the Thanksgiving core list). Port of FROZEN_RE.
    private static let frozenRx = Rx("\\bfrozen\\b")
    /// Kroger's "Tender & Juicy" is its frozen bird whatever the aisle says: filed under plain Whole
    /// Turkey at Fred Meyer, at $0.99/lb it was the best "fresh turkey" in Seattle, Boise and Portland
    /// (22 Nov 2026). Kroger's own line only. Port of KROGER_FROZEN_BIRD_RE.
    private static let krogerFrozenBirdRx = Rx("\\bkroger\\b.*\\btender (?:and |n )?juicy\\b.*\\bturkeys?\\b")
    /// Port of PREPARED_AISLE_RE.
    private static let preparedAisleRx = Rx("\\b(?:meals?|entrees?|dinners?|desserts?|bakery|pastr(?:y|ies)|dumplings?|snacks?|sides|prepared (?!produce|vegetables?|veggies|fruits?))\\b")
    private static let heavyRx = Rx("\\bheavy\\b")
    /// Table cream (media crema) is lighter still: "Lucerne Cream, Table" was Cheyenne's best heavy cream (19 Nov 2026).
    private static let lightRx = Rx("\\b(?:light|table|media)\\b")
    private static let turkeyDishAisleRx = Rx("\\b(?:prepared|sandwich(?:es)?|wraps?|meals?|entrees?|dinners?|salads?|seasonings?|spices?|herbs?)\\b")
    /// ...nor turnover and empanada discs: "Kikuet Plantillas Turnover Shells" was Providence's best pie crust (19 Nov 2026).
    private static let pastryCupRx = Rx("\\b(?:phyllo|filo|fillo|tart(?:let)?s?|mini|turnovers?|empanadas?|plantillas?|discos?|croustades?|dessert shells?)\\b")
    /// "Candies" too: "Durham-Ellis Pecan Co. Orange Slices" (Gummy Candies) answered "pecans" in Phoenix (13 Nov 2026).
    private static let nutDishAisleRx = Rx("\\b(?:cakes?|fruit ?cakes?|bakery|desserts?|pastr(?:y|ies)|pies?|cookies?|biscotti|cand(?:y|ies)|confection(?:s|ery)?|gumm(?:y|ies)|trail mix(?:es)?|granolas?|fish|seafood)\\b")
    private static let inShellRx = Rx("\\bin[- ]?(?:the )?shells?\\b")
    private static let nutHeadRx = Rx("^(?:pecan|walnut|almond|cashew|peanut|pistachio|hazelnut|macadamia|nut)$")
    /// A baked good or another food made with the nut ("Lady Linda Pecan Twirls", "Organic Raisin
    /// Pecan Sliced" bread answered "pecans", 14 Nov 2026). Port of NUT_FORM_RE.
    private static let nutFormRx = Rx("\\b(?:twirls?|danish|breads?|loaf|loaves|rolls?|buns?|muffins?|scones?|cookies?|sandies|bars?|clusters?|turtles?|brittle|pralines?|pies?|tarts?|cakes?|raisins?|pastr(?:y|ies)|coffee ?cake|granola|crostatas?|divinity|(?:pecan|walnut|almond|cashew|peanut|pistachio|hazelnut|macadamia|nut) delights?|biscotti|fruit ?cakes?|crusted|encrusted|cand(?:y|ies)|nougat)\\b")
    private static let snackNutRx = Rx("\\b(?:candied|glazed|sweet|spicy|honey|cinnamon|praline|chocolate|maple|caramel|seasoned|toffee|sugared|frosted)\\b")
    private static let whippedRx = Rx("\\bwhipped\\b")
    private static let freshRx = Rx("\\bfresh\\b")
    /// A pie that boasts of its crust is a pie: Mrs. Smith's "Original Flaky Crust Dutch Apple Pie" was
    /// the best "pie crust" at four Newark stores (the Thanksgiving core list). Port of PIES_AISLE_RE.
    private static let piesAisleRx = Rx("^(?!.*\\b(?:crusts?|dough|shells?)\\b).*\\bpies\\b")
    private static let sweetPotatoRx = Rx("\\bsweet potato")
    private static let otherPotatoRx = Rx("\\b(?:russet|yukon|red potato|gold potato|white potato)")
    private static let notBrownSugarRx = Rx("\\b(?:cane|raw|turbinado|demerara|piloncillo|panela|jaggery)\\b")
    private static let bakeryPieNameRx = Rx("\\bpie,\\s*pumpkin\\b|\\b\\d+(?:\\.\\d+)?\\s*(?:in\\b|inch(?:es)?\\b|\")")
    private static let freshVegMeatRx = Rx("^(?:asparagus|carrot|celery|onion|cabbage|potato|cilantro|choy|broccoli|spinach|kale|lettuce|mushroom|pepper|cucumber|zucchini|beef|brisket|ham|chicken|pork|lamb|turkey|steak)$")
    private static let shelfFormRx = Rx("\\b(?:canned|dehydrated|freeze[- ]?dried)\\b")

    private static let soft: Set<String> = ["organic", "lactose", "free", "ultra", "filtered", "reduced", "fat", "low", "whole", "skim", "natural", "grass", "fed", "pasture", "raised", "cage", "large", "medium", "small", "extra", "jumbo", "grade", "fresh", "boneless", "skinless", "lean", "ground", "bonein", "skinon"]
    /// Product words that imply another ("ground chuck" is ground beef).
    private static let implies: [String: [String]] = ["champagne": ["sparkling", "wine"], "prosecco": ["sparkling", "wine"], "cava": ["sparkling", "wine"], "frank": ["dog"], "chuck": ["beef"], "sirloin": ["beef"], "brisket": ["beef"], "ribeye": ["beef", "rib"], "kcup": ["coffee"], "k-cup": ["coffee"], "espresso": ["coffee"], "cage": ["egg"], "clementine": ["mandarin"], "cutie": ["mandarin"], "tp": ["toilet"],
        // Stuffing is sold as a mix whether or not the bag says so; a pie shell is a pie crust (the Thanksgiving core list).
        "stuffing": ["mix"], "shell": ["crust"]]
    private static let chipNoise: Set<String> = ["carton", "bottle", "jug", "container", "package", "bag", "box", "can", "jar", "each", "value", "family", "size", "select", "original", "classic", "premium", "organic", "brand", "pack", "count", "ounce", "gallon", "gal", "quart", "half", "pint", "fl", "lb", "lbs", "oz", "ct", "with", "made", "great", "best", "store", "kroger", "signature", "good", "gather", "market", "pantry", "farm", "farms", "simple", "truth", "nature", "kirkland", "365", "everyday", "item", "items"]

    private static let percentRx = Rx("(\\d)\\s*%")
    private static let junkRx = Rx("[^a-z0-9%.\\s-]", caseInsensitive: false)
    private static let looseDashRx = Rx("(?<![a-z0-9])-|-(?![a-z0-9])", caseInsensitive: false)
    private static let spaceRx = Rx("\\s+", caseInsensitive: false)
    private static let pureNumberRx = Rx("^\\d+(\\.\\d+)?$", caseInsensitive: false)
    private static let sizeTokenRx = Rx("^\\d+(oz|lb|ct|gal|fl)$")

    static func normalize(_ s: String?) -> String {
        guard var t = s, !t.isEmpty else { return "" }
        t = t.lowercased().folding(options: [.diacriticInsensitive], locale: nil)
        t = t.replacingOccurrences(of: "\u{00AE}", with: " ").replacingOccurrences(of: "\u{2122}", with: " ").replacingOccurrences(of: "\u{00A9}", with: " ")
        // Apostrophes are NOT deleted. shared/match.js simply leaves them out of the `[^a-z0-9%.\s-]`
        // keep-set, so both ' and U+2019 become a SPACE. Deleting them welded the halves into one
        // token, which singular() then mangled ("joes" -> "jo", because it ends in "oes"), and the
        // possessive brands that fill this catalog (Trader Joe's, Mariano's, Sam's Club, Raley's)
        // scored differently on the phone and on the web. junkRx below does the replacement.
        t = t.replacingOccurrences(of: "&", with: " and ")
        t = percentRx.replace(t, with: "$1%")
        t = junkRx.replace(t, with: " ")
        t = looseDashRx.replace(t, with: " ")
        t = spaceRx.replace(t, with: " ")
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Nouns that already end in -ie, so their plural -ies is just an added s.
    ///
    /// English cannot decide this from the letters: "anchovies" -> "anchovy" but "brownies" ->
    /// "brownie", and the two words rhyme. The -ies -> -y rule turned "cookies" into "cooky", a
    /// token in neither `traps` nor `flavor`, so every cookie product escaped the penalty its
    /// singular form receives — which is how a box of "Benton's Pecan Shortbread Cookies" became
    /// ALDI's cheapest pecans at $2.77/lb against real chopped pecans at $7.18/lb.
    private static let iePlurals: Set<String> = ["cookies", "brownies", "smoothies", "veggies", "hoagies"]

    static func singular(_ w: String) -> String {
        if w.count <= 3 || w.contains(where: \.isNumber) { return w }
        if w.hasSuffix("ss") || w.hasSuffix("us") || w.hasSuffix("is") || w.hasSuffix("as") { return w }
        if iePlurals.contains(w) { return String(w.dropLast()) }
        if w.hasSuffix("ies") && w.count > 4 { return String(w.dropLast(3)) + "y" }
        if w.hasSuffix("oes") { return String(w.dropLast(2)) }
        for suf in ["ches", "shes", "xes", "zes", "sses"] where w.hasSuffix(suf) { return String(w.dropLast(2)) }
        if w.hasSuffix("ves") && w.count > 5 { return String(w.dropLast(3)) + "f" }
        if w.hasSuffix("s") { return String(w.dropLast()) }
        return w
    }

    static func tokens(_ s: String?) -> [String] {
        var out: [String] = []
        let text = phrases.reduce(normalize(s)) { t, p in p.0.replace(t, with: p.1) }
        for raw in text.split(separator: " ").map(String.init) where !raw.isEmpty {
            if let syn = synonyms[raw] {
                out.append(contentsOf: syn)
                continue
            }
            for part in raw.split(separator: "-").map(String.init) where !part.isEmpty {
                var p = part
                if p.hasSuffix(".") { p.removeLast() }
                if !p.isEmpty { out.append(singular(p)) }
            }
        }
        return out
    }

    private static func productTokens(_ s: String) -> [String] {
        var t = tokens(s)
        for w in t { if let imp = implies[w] { t.append(contentsOf: imp) } }
        return t
    }

    static func queryTokens(_ q: String) -> [String] {
        let t = tokens(q).filter { !stop.contains($0) }
        return t.isEmpty ? tokens(q) : t
    }

    /// Dietary claims as tokens() spells them. A diet word in the query is a requirement, met by the
    /// stricter claims; dairy-free meets "vegan" only for a dairy food. Ports of DIET_MEETS and the
    /// rest in shared/match.js (the Thanksgiving food styles run: "vegan butter" never matched "Plant Butter").
    private static let dietMeets: [String: [String]] = [
        "vegan": ["vegan", "plant"], "plant": ["plant", "vegan"], "dairyfree": ["dairyfree", "vegan", "plant"],
        "vegetarian": ["vegetarian", "vegan", "plant", "meatless", "veggie"], "meatless": ["meatless", "vegan", "plant", "vegetarian", "veggie"],
    ]
    /// "Plant Butter with Olive Oil", "Plant-Based Roast & Gravy": forgiven only for a diet search.
    private static let dietCompanions: Set<String> = ["oil", "gravy", "stuffing"]
    private static let dairyHeads: Set<String> = ["butter", "cheese", "milk", "cream", "creamer", "yogurt", "topping", "whip"]
    private static let veganBrandRx = Rx("\\b(?:tofurky|gardein|beyond meat|impossible foods|field roast|lightlife|daring|miyoko s|violife|daiya|earth balance|follow your heart|so delicious|oatly)\\b")
    private static let vegetarianBrandRx = Rx("\\b(?:morningstar farms|boca|quorn)\\b")
    private static let dietNameRx = Rx("\\b(?:vegan|plant|meatless|vegetarian|dairyfree|tofu|seitan|tempeh|veggie (?:burger|roast|sausage|crumbles?))\\b")
    /// A plain "turkey" or "butter" is not answered by its vegan analogue ("Field Roast Celebration
    /// Roast Vegan", filed under Turkey, scored 0.88 for "turkey").
    private static let animalHeads: Set<String> = dairyHeads.union(["egg", "turkey", "ham", "chicken", "beef", "pork", "sausage", "bacon", "roast", "meat", "burger", "steak", "mayonnaise", "mayo", "wing", "breast", "nugget", "frank", "dog", "jerky", "shrimp", "fish", "salmon", "tuna"])
    /// Wild rice is the grain, not "Long Grain & Wild Rice" (the best wild rice in five of seven ZIPs). Port of WILD_RICE_BLEND_RE.
    private static let wildRiceBlendRx = Rx("\\b(?:long grain|brown|white|jasmine|basmati|grain)(?: rice)? and wild rice\\b|\\bwild rice (?:blend|medley|mix|pilaf|soup)\\b|\\bwild (?:and|blend)\\b|\\bwith wild rice\\b|\\bblend\\b|\\bmedley\\b")
    private static let wildRiceRx = Rx("\\bwild rice\\b")
    private static let wantsRiceBlendRx = Rx("\\b(?:blend|medley|mix|long grain)\\b")
    /// Hot Tamales are cinnamon candy ("HOT TAMALES 4.25OZ TROPICAL HEAT BOX", Chewy Candy, was Atlanta's
    /// tamales); Rouses' "Old Style Hot Tamales" are in a tamale aisle. Port of CANDY_AISLE_RE.
    private static let candyAisleRx = Rx("\\b(?:cand(?:y|ies)|confection(?:s|ery)?|gumm(?:y|ies)|chewy)\\b")
    private static let candyNameRx = Rx("\\b(?:candy|candies|box)\\b")
    /// A canned food says so in its liquid: "Princella Cut Yams in Light Syrup".
    private static let cannedNameRx = Rx("\\bin (?:light |heavy |extra light )?syrup\\b|\\bcanned\\b")

    /// 0…1 relevance of a product for a query. `include`/`exclude` are word lists the user picked.
    /// `dim`, `base` and `soldBy` are the product's size, when the caller has one (the web reads them
    /// off the same product object).
    static func relevance(query: String, name: String, brand: String? = nil, category: String? = nil, rank: Int? = nil, total: Int? = nil, include: [String] = [], exclude: [String] = [],
                          dim: Dim? = nil, base: Double? = nil, soldBy: SoldBy = .each) -> Double {
        let qt = queryTokens(query)
        if qt.isEmpty { return 0.5 }
        let full = "\(brand ?? "") \(name)"
        let nameNorm = normalize(full)
        var nameTok = Set(productTokens(full))
        // Shoppers say "lunch meat"; labels say "Deli Fresh", "Sliced", and aisles "Deli Meat".
        if lunchNameRx.test(normalize(name)) || lunchCatRx.test(normalize(category ?? "")) { nameTok.insert("lunch"); nameTok.insert("meat") }
        // A turkey that names no part but is sold as a bird is a whole one (Mariano's "Jennie-O Turkey,
        // Frozen, Grade A", 58¢/lb, 13 Nov 2026). Port of wholeBirdImplied().
        if qt.contains("whole") && wholeBirdImplied(nameNorm) { nameTok.insert("whole") }
        // The product's own words, after the brand when the name repeats it: in "Field Roast
        // Plant-Based Slices" the 'roast' is the maker's. Port of shared/match.js.
        let brandNorm = normalize(brand)
        let nameNormOnly = normalize(name)
        let ownName = !brandNorm.isEmpty && nameNormOnly.hasPrefix(brandNorm + " ") ? String(nameNormOnly.dropFirst(brandNorm.count + 1)) : name
        let selfTok = Set(productTokens(ownName))
        let brandTok = Set(productTokens(brand ?? ""))
        let catTok = Set(tokens(category))
        if cannedNameRx.test(nameNorm) || catTok.contains("canned") { nameTok.insert("canned") }
        // The diet a product claims, from its name or its maker. Port of shared/match.js.
        let dietText = tokens(full).joined(separator: " ")
        let veganBrand = veganBrandRx.test(nameNorm)
        let vegetarianBrand = veganBrand || vegetarianBrandRx.test(nameNorm)
        let dietProduct = vegetarianBrand || dietNameRx.test(dietText)
        let qDiet = qt.filter { dietMeets[$0] != nil }
        let qDietNorm = normalize(query)
        let wantsDiet = !qDiet.isEmpty || veganBrandRx.test(qDietNorm) || vegetarianBrandRx.test(qDietNorm)
        for t in qDiet {
            let byBrand = t == "vegetarian" || t == "meatless" ? vegetarianBrand : veganBrand
            let dairyFreeVegan = t == "vegan" && dairyHeads.contains(qt[qt.count - 1]) && nameTok.contains("dairyfree")
            if byBrand || dairyFreeVegan || dietMeets[t]!.contains(where: { nameTok.contains($0) }) { nameTok.insert(t) }
        }
        let wantsPumpkinCan = qt.contains("pumpkin") && qt.contains(where: { pumpkinCanWords.contains($0) })
        if wantsPumpkinCan && nameTok.contains("pumpkin") && cannedPumpkin(name: name, category: category, nameTok: nameTok, catTok: catTok, dim: dim, base: base, soldBy: soldBy) { nameTok.formUnion(pumpkinCanWords) }

        // A word that appears ONLY in the brand counts as a match when it identifies the product
        // ("Kerrygold" for a kerrygold search) but NOT when it is a generic grocery qualifier,
        // because then it is almost always part of the retailer's own trading name. "365 By Whole
        // Foods Market" supplied the word "whole" to every one of its products, so "whole turkey"
        // in Milwaukee headlined $5.99/lb ground turkey while Woodman's real $1.69/lb birds scored
        // below the cut. Mirrors shared/match.js.
        func fromBrandOnly(_ t: String) -> Bool { !selfTok.contains(t) && brandTok.contains(t) }
        func generic(_ t: String) -> Bool { soft.contains(t) || mild.contains(t) || stop.contains(t) }

        for ex in exclude {
            let et = tokens(ex)
            if !et.isEmpty && et.allSatisfy({ nameTok.contains($0) }) { return 0 }
        }
        for inc in include {
            let it = tokens(inc)
            if !it.isEmpty && !it.allSatisfy({ nameTok.contains($0) || catTok.contains($0) }) { return 0 }
        }

        // A product the retailer itself filed under the exact phrase the shopper typed is the
        // strongest evidence in the record — stronger than the product name, which is a marketing
        // string. Scoring a category hit at 0.6 of a name hit meant "Jennie-O Less Than 14 Pounds
        // Turkey", category "Whole Turkey", reached only 0.52 against a 0.55 cut, so every
        // category-only whole bird in Kenosha and Milwaukee was hidden.
        //
        // A category that ALSO names a different food does not count, or the aisle sign starts
        // matching instead of the product: Trader Joe's files apricot preserves under "Nut Butters
        // & Fruit Spreads", which contains "butter", and chicken thighs under "Chicken & Turkey".
        let qsetAll = Set(qt)
        // A category that names a processed FORM covers only a shopper who asked for that form
        // ("Dried Bananas", "Frozen Bananas" were each store's "bananas"). Only for fresh fruit. Port of `processedCat` in shared/match.js.
        let freshFruit = freshFruitRx.test(qt.last ?? "") // the head, not "apple juice"
        let processedCat = freshFruit && catTok.contains(where: { w in
            ["dried", "dehydrated", "freeze", "canned", "frozen"].contains(w) && !qt.contains(w)
        })
        let catCoversQuery = !catTok.isEmpty && qt.allSatisfy { catTok.contains($0) } && !processedCat
            && !catTok.contains(where: { traps.contains($0) && !qsetAll.contains($0) })

        // The same words are invisible to the prefix fallback below, or "Whole Foods Market" would
        // hand the query word back through hasPrefix at 0.7 instead of 1.
        let hitTok = nameTok.filter { !(fromBrandOnly($0) && generic($0)) }

        // A search for a whole brand ("tofurky", "kerrygold") is answered by what that brand makes;
        // a word of a brand is not ("Milk-Bone" is not "milk"). Port of shared/match.js.
        let wholeBrand = !brandTok.isEmpty && qt.allSatisfy { brandTok.contains($0) && !generic($0) } && brandTok.allSatisfy { qt.contains($0) }
        var hits = 0.0
        for t in qt {
            // The head noun from the brand alone is not the product ("Field Roast" slices). Port of shared/match.js.
            if t == qt[qt.count - 1] && qt.count > 1 && !wholeBrand && fromBrandOnly(t) && !catTok.contains(t) { continue }
            if nameTok.contains(t) && !(fromBrandOnly(t) && generic(t)) { hits += 1 }
            else if catTok.contains(t) { hits += catCoversQuery ? 1 : 0.6 }
            else if t.count >= 5 && hitTok.contains(where: { $0.hasPrefix(t) || ($0.count >= 5 && t.hasPrefix($0)) }) { hits += 0.7 }
        }
        let coverage = hits / Double(qt.count)
        var score = coverage >= 1 ? 0.8 : coverage * 0.55
        let qNorm = normalize(query)
        if !qNorm.isEmpty && nameNorm.contains(qNorm) { score += 0.12 }
        let head = qt[qt.count - 1]
        if !catTok.isEmpty && catTok.contains(head) && !processedCat { score += 0.08 }

        let words = tokens(name)
        let qset = Set(qt)
        let headIdx = words.lastIndex(of: head)
        var mult = 1.0
        if let hi = headIdx, hi > 0 {
            let before = words[max(0, hi - 3)..<hi]
            if before.contains(where: { ["with", "made", "from", "in"].contains($0) }) && words[0..<hi].contains(where: { traps.contains($0) && !qset.contains($0) }) {
                mult *= 0.3
            } else if let wi = words[0...hi].lastIndex(of: "with"), wi > 0,
                      words[(wi + 1)..<hi].allSatisfy({ qset.contains($0) }),
                      words[0..<wi].contains(where: { !qset.contains($0) && !soft.contains($0) && !stop.contains($0) && !fromBrandOnly($0) && !($0.first?.isNumber ?? false) }) {
                // "Sweet Corn With Butter" is corn (Sam's Club's butter in about ten ZIPs, 20 Nov 2026); only the
                // query's own words between. Port of the "with" rule in shared/match.js.
                mult *= 0.3
            }
        }
        let allowed = Set(qt.flatMap { Array(queryAllows[$0] ?? []) })
        // A word of the maker's name describes the maker, when the store has filed the product under exactly
        // what was searched: every "Stew Leonard's ..." product scored 0.40 on "stew"; "Hotel Bar" butter,
        // "Wonder Bread" dinner rolls, "Turkey Hill" milk and "Happy Tot" baby food the same way (19 Nov 2026).
        // Not when the aisle names a form that was not asked for ("Dried Onion"), and never a base ("Meyenberg
        // Goat Milk"). Port of makersWord in shared/match.js.
        let plainAisle = catCoversQuery && !catTok.contains(where: { mild.contains($0) && !storageState.contains($0) && !qset.contains($0) })
        func makersWord(_ w: String) -> Bool { plainAisle && fromBrandOnly(w) && !altBase.contains(w) }
        // ...whatever the product's own words (Tofurky's "Plant-Based Roast & Gravy" for "tofurky").
        let brandQuery = wholeBrand || (veganBrandRx.test(qDietNorm) && veganBrand)
        if brandQuery {
            // the name describes the brand's product
        } else if let hi = headIdx {
            var strong = 0
            // Look on BOTH sides of the head noun. A trap word before it is just as disqualifying
            // as one after: "peanut butter" is not butter and "cream cheese" is not cheese, but
            // scoring only the words after the head let both through as genuine matches.
            for i in words.indices {
                if i == hi { continue }
                let w = words[i]
                if qset.contains(w) || soft.contains(w) || allowed.contains(w) { continue }
                if makersWord(w) { continue }
                if wantsDiet && (altBase.contains(w) || dietMeets[w] != nil || dietCompanions.contains(w)) { continue } // "Plant Butter" is the vegan butter
                let prev = i >= 1 ? words[i - 1] : nil
                let prev2 = i >= 2 ? words[i - 2] : nil
                if prev == "in" || prev == "with" || prev2 == "in" { continue } // "tuna in oil", "with sauce"
                if let ok = benignAfter[w], let p = prev, ok.contains(p) { continue } // "sweet cream butter"
                if let ok = benignBefore[w], i + 1 < words.count, ok.contains(words[i + 1]) { continue } // "oyster mushrooms"
                if traps.contains(w) || headTraps[head]?.contains(w) == true { strong += 1 }
                // A base right before a dairy noun names another product: "Rouses Coconut Milk"
                // and "Carnation Evaporated Milk" scored 0.51 for "milk", over the weekly-ad
                // strip's 0.4 cut, so they were shown as milk deals (QA, 9 Nov 2026).
                else if altBase.contains(w) && i == beforeLabel(words, hi) && dairyHeads.contains(head) { strong += 1 }
            }
            var alt = 0, mildN = 0, flavorN = 0
            // A sauce comes in flavours, but when the query names the sauce's own fruit a second one is
            // another variety (Bravo's "Sa Strawberry Cranberry Sauce", 20 Nov 2026). Port of sauceFlavor.
            let sauceFlavor = cranberrySauceQuery(qt)
            for w in words {
                if qset.contains(w) || allowed.contains(w) || (wantsDiet && altBase.contains(w)) || makersWord(w) { continue }
                // Position-independent: "Frozen Orange Juice" and "Orange Juice Frozen" are the
                // same product and must score the same. Anchoring these to the head noun meant
                // word order alone changed the score by a factor of two.
                if altBase.contains(w) { alt += 1 }
                else if flavor.contains(w) && !qt.contains(where: { inherentFlavor[$0]?.contains(w) == true }) && (!flavorOkHeads.contains(head) || (sauceFlavor && w != "flavor" && w != "flavored")) { flavorN += 1 }
                // When the retailer filed the product under exactly what was searched, a storage
                // word in the name describes a variant OF that category rather than a different
                // product. "Jennie-O Whole Frozen Turkey" in category "Frozen Whole Turkey" scored
                // 0.510 against a 0.55 cut purely because of 'frozen'.
                else if mild.contains(w) { if !(catCoversQuery && storageState.contains(w)) { mildN += 1 } }
            }
            mult *= pow(0.4, Double(min(strong, 3))) * pow(0.55, Double(min(alt, 2))) * pow(0.58, Double(min(mildN, 3))) * (flavorN > 0 ? 0.5 : 1)
        } else {
            let trapCount = Set(words).filter { traps.contains($0) && !qset.contains($0) && !allowed.contains($0) }.count
            mult *= pow(0.6, Double(min(trapCount, 3)))
        }
        // A vegan analogue of an animal food answers a search for it only when the shopper asked for one.
        // A plant base in the query ("oat milk") asks for the analogue too: Oatly is on the vegan-brand
        // list, so "Oatly Oat Milk" scored 0.28 for "oat milk" (QA, 9 Nov 2026).
        if dietProduct && !wantsDiet && !qt.contains(where: { altBase.contains($0) }) && animalHeads.contains(head) { mult *= 0.3 }
        // "Tastes Like Butter" is margarine. Only penalize when the shopper did not ask for it.
        let qNormForImitation = normalize(query)
        let wantsImitation = imitationRx.test(qNormForImitation) || imitationCategoryRx.test(qNormForImitation)
        if imitationRx.test(nameNorm) && !wantsImitation { mult *= 0.3 }
        if waterDrinkRx.test(nameNorm) && !wantsWaterRx.test(qNormForImitation) { mult *= 0.3 }
        // "Chicken a la King" is a frozen dinner, "Coffee a la Jaggery" a sweetened mix: "<the thing>
        // a la <style>" names a prepared dish. Port of the same rule in shared/match.js.
        // Not "a la carte" (sold separately) or "a la mode".
        if !aLaRx.test(qNormForImitation) && Rx("(?:^|\\s)\(NSRegularExpression.escapedPattern(for: qNormForImitation)) a la (?!carte\\b|mode\\b)").test(nameNorm) { mult *= 0.3 }
        // A processed form of fresh fruit is not the fruit ("Diced Canned Tomatoes" was Salt Lake City's
        // best "tomatoes"), unless the query names one of the forms. Port of the rule in shared/match.js.
        if freshFruitRx.test(qt.last ?? "") {
            let q = qNormForImitation.replacingOccurrences(of: "-", with: " ")
            let forms = processedFormRx.matches(nameNorm).compactMap { $0.first ?? nil }
            if !forms.isEmpty && !forms.contains(where: { q.contains($0.replacingOccurrences(of: "-", with: " ")) }) { mult *= 0.3 }
        }
        do {
            let qstems = Set(qt.map(stem))
            let inQ = { (w: String) in qstems.contains(stem(w)) }
            if headCompounds.contains(where: { hasPhrase(words, $0) && $0.dropLast().contains(where: inQ) && !inQ($0.last!) }) { mult *= 0.2 }
            if modifierCompounds.contains(where: { hasPhrase(words, $0) && inQ($0.last!) && !inQ($0.first!) }) { mult *= 0.2 }
            if cranberrySauceQuery(qt), cranberrySauceOtherBases.contains(where: { hasPhrase(words, $0) && !inQ($0.first!) }) { mult *= 0.2 }
        }
        // Another kind of bean is another bean ("Goya Green Lima Beans" answered "green beans", 20 Nov
        // 2026), when the query names its own kind. Port of BEAN_KINDS / SAME_BEAN in shared/match.js.
        // Green beans only, where "green" also describes other beans; for any other kind the query's own
        // word says which bean ("Refried Pinto Beans" are refried beans). Port of the rule in shared/match.js.
        if head == "bean", qt.count == 2, qt[0] == "green" {
            if words.indices.contains(where: { i in i > 0 && words[i] == head && beanKinds.contains(words[i - 1]) && !qset.contains(words[i - 1]) && !(sameBean["green"]?.contains(words[i - 1]) ?? false) }) { mult *= 0.2 }
        }
        if let qCut = qt.first(where: { cuts.contains($0) }), words.contains(where: { cuts.contains($0) && $0 != qCut && !qset.contains($0) }), !words.contains(qCut) { mult *= 0.2 }
        // "Glaze for Strawberries" is to use WITH strawberries. Port of the "for" rule in shared/match.js.
        if !qset.contains("for"), Rx("\\bfor (?:[a-z]+ ){0,2}\(NSRegularExpression.escapedPattern(for: head))").test(words.joined(separator: " ")) { mult *= 0.2 }
        if champagneGrapesRx.test(nameNorm) && !grapeRx.test(qNormForImitation) { mult *= 0.2 }
        // Green beans in a blend of vegetables are a blend (Sam's Club's "Mixed Vegetables A Blend Of Carrots
        // Corn Green Beans And Peas"), but a seasoned side is still green beans. Port of BLEND_VEGETABLE_RE.
        if hasPhrase(qt, ["green", "bean"]) && words.contains(where: { !qset.contains($0) && blendVegetableRx.test($0) }) { mult *= 0.3 }
        // Fresh produce: another produce item named is a mix; a juice aisle is juice.
        if freshFruitRx.test(head) || produceHeadRx.test(head) {
            let others = words.filter { w in !qset.contains(w) && produceWordRx.test(w) && !qt.contains(where: { $0.hasPrefix(w) || w.hasPrefix($0) }) }
            if !others.isEmpty { mult *= 0.3 }
            if (catTok.contains("juice") || catTok.contains("juices") || catTok.contains("pressed")) && !qset.contains("juice") { mult *= 0.3 }
        }
        // ...and a meal or dessert aisle is a dish ("Sweet Potato Bungeo Pang" in Frozen Asian Meals, Trader Joe's
        // "Garlic Shiitake Green Beans" in Entrées & Sides; the Thanksgiving core list). Port of shared/match.js.
        if (freshFruitRx.test(head) || produceHeadRx.test(head) || hasPhrase(qt, ["green", "bean"]))
            && preparedAisleRx.test(normalize(category ?? "")) && !preparedAisleRx.test(normalize(query)) { mult *= 0.3 }
        // A frozen vegetable is not the fresh one: frozen pearl onions were Honolulu's best onions at an estimated $0.33/lb. Port of shared/match.js.
        if produceHeadRx.test(head) && !frozenRx.test(normalize(query)) && (frozenRx.test(nameNorm) || frozenRx.test(normalize(category ?? ""))) { mult *= 0.3 }
        let wholePumpkinQuery = head == "pumpkin" && !wantsPumpkinCan
        if wholePumpkinQuery && decorativePumpkinRx.test(nameNorm) && !decorativePumpkinRx.test(normalize(query)) { mult *= 0.2 }
        if wholePumpkinQuery && !wholePumpkin(words: words, category: category, dim: dim, base: base, soldBy: soldBy) { mult *= 0.2 }
        if flavourDishRx.test(normalize(query)) && flavourFormRx.test(nameNorm) && !flavourFormRx.test(normalize(query)) { mult *= 0.2 }
        if wholePumpkinQuery && soldBy != .lb && dim == .weight, let b = base, b > 0, b < cannedPumpkinMaxOz { mult *= 0.2 }
        // A pie pumpkin is the produce, not the pie (Jewel's per-lb "Pumpkin Pie", Chicago). Port of shared/match.js.
        // ...unless the bakery wrote its catalogue name backwards: "Publix Bakery Pie, Pumpkin" in the Pumpkin Pie
        // aisle (19 Nov 2026). The comma or the pie's width says so, with the aisle; the aisle alone does not,
        // because stores file the squash there too and a can of "Golden Pie Pumpkin" under Pie Fillings.
        let bakeryPie = catTok.contains("pie") && !catTok.contains("filling") && bakeryPieNameRx.test(name)
        if hasPhrase(qt, ["pumpkin", "pie"]) && (soldBy == .lb || (hasPhrase(words, ["pie", "pumpkin"]) && !hasPhrase(words, ["pumpkin", "pie"]) && !bakeryPie)) { mult *= 0.2 }
        if qt.contains("turkey") && otherTurkeyPart(query: query, nameNorm: nameNorm, category: category) { mult *= 0.2 }
        if wholeBirdForCut(query: query, nameNorm: nameNorm) { mult *= 0.2 }
        // ...nor a dish made of it ("The Turkey Trot (Half Panini)", "Turkey Carnitas"; Greenville). Port of shared/match.js.
        if qt.contains("turkey") && turkeyDishAisleRx.test(normalize(category ?? "")) && !turkeyDishAisleRx.test(normalize(query)) { mult *= 0.2 }
        // ...nor are phyllo cups and tart shells ("Pastry Shells, Mini Phyllo", Las Vegas). Port of shared/match.js.
        if head == "crust" && pastryCupRx.test(nameNorm) && !pastryCupRx.test(normalize(query)) { mult *= 0.2 }
        if head == "crust" && ((words.lastIndex(of: "pie") ?? -1) > (["crust", "shell", "dough"].compactMap { words.lastIndex(of: $0) }.max() ?? -1) || piesAisleRx.test(normalize(category ?? ""))) { mult *= 0.2 }
        // Cream is sold by fat: "Wellsley Farms Light Cream" in Heavy Creams was Newark's best heavy cream. Port of shared/match.js.
        let creamGrade = { (s: String) -> String? in heavyRx.test(s) ? "heavy" : lightRx.test(s) ? "light" : nil }
        if head == "cream", let want = creamGrade(normalize(query)), let got = creamGrade(nameNorm), got != want { mult *= 0.2 }
        // Snack nuts are not baking nuts ("Sweet & Spicy Pecans", "Candied Pecans"; the Thanksgiving core list). Port of shared/match.js.
        if nutHeadRx.test(head) && snackNutRx.test(nameNorm) && !snackNutRx.test(normalize(query)) { mult *= 0.3 }
        if nutHeadRx.test(head) && nutFormRx.test(nameNorm) && !nutFormRx.test(normalize(query)) { mult *= 0.2 }
        // ...and nuts in the shell are weighed with it (Food Lion's "Diamond In Shell Pecans"). Port of shared/match.js.
        // ...and a cake made with them is a cake ("Pecan Brazo Gitano" in Other Cakes, Las Vegas). Port of shared/match.js.
        if nutHeadRx.test(head) && nutDishAisleRx.test(normalize(category ?? "")) && !nutDishAisleRx.test(normalize(query)) { mult *= 0.2 }
        if nutHeadRx.test(head) && inShellRx.test(nameNorm) && !inShellRx.test(normalize(query)) { mult *= 0.3 }
        // Whipped cream is not heavy cream ("Sweetened Whipped Heavy Cream", Dallas). Port of shared/match.js.
        if head == "cream" && whippedRx.test(nameNorm) && !whippedRx.test(normalize(query)) { mult *= 0.2 }
        if freshRx.test(normalize(query)) && !frozenRx.test(normalize(query)) && (frozenRx.test(nameNorm) || frozenRx.test(normalize(category ?? "")) || krogerFrozenBirdRx.test(nameNorm)) { mult *= 0.3 }
        if sweetPotatoRx.test(normalize(query)) && otherPotatoRx.test(nameNorm) { mult *= 0.2 }
        // Cane, raw and turbinado sugar, piloncillo and jaggery are filed under Brown Sugars and are not brown
        // sugar: "Zulka Sugar, Pure Cane" was Miami's runner-up (19 Nov 2026). Port of shared/match.js.
        if hasPhrase(qt, ["brown", "sugar"]) && !words.contains("brown") && notBrownSugarRx.test(nameNorm) { mult *= 0.3 }
        if freshVegMeatRx.test(head) {
            if let m = shelfFormRx.match(nameNorm)?.first ?? nil {
                if !qNormForImitation.contains(m) { mult *= 0.3 }
            } else if catTok.contains("canned") && !qset.contains("canned") { mult *= 0.3 } // "Brookdale Corned Beef" in Canned Meat
        }
        if juiceWordRx.test(qNormForImitation) && juiceImpostorRx.test(nameNorm) && !wantsJuiceDrinkRx.test(qNormForImitation) { mult *= 0.3 }
        if babyProductRx.test(nameNorm) && !wantsBabyRx.test(qNormForImitation) { mult *= 0.2 }
        if head == "tamale" && (candyAisleRx.test(normalize(category ?? "")) || candyNameRx.test(nameNorm)) && !candyAisleRx.test(qNormForImitation) { mult *= 0.2 }
        // ...and the two words together ("Nature's Wild Sweet Rice" is glutinous rice, Brooklyn).
        if wildRiceRx.test(qNormForImitation) && !wildRiceRx.test(nameNorm) && !wantsRiceBlendRx.test(qNormForImitation) { mult *= 0.3 }
        if wildRiceRx.test(qNormForImitation) && wildRiceBlendRx.test(nameNorm) && !wildRiceBlendRx.test(qNormForImitation) && !wantsRiceBlendRx.test(qNormForImitation) { mult *= 0.3 }
        // Books, cookware and apparel that happen to name a food. Applied to the whole name because
        // the position rules deliberately look past "in"/"with" phrases, which is where the
        // giveaway sits.
        if nonGroceryRx.test(nameNorm) { mult *= 0.15 }
        else if nonFoodRx.test(nameNorm) && !nonFoodRx.test(normalize(query)) { mult *= 0.15 }
        // The retailer's aisle says it is not food (supplements, cough drops, toothpicks, decorations).
        if nonFoodCategoryRx.test(normalize(category ?? "")) && !nonFoodCategoryRx.test(normalize(query)) { mult *= 0.15 }
        if supplementRx.test(nameNorm) && !wantsSupplementRx.test(normalize(query)) { mult *= 0.15 }

        score *= mult
        if let rank, let total, total > 1 { score *= 1 - 0.15 * (Double(rank) / Double(total)) }
        return max(0, min(1, score))
    }

    struct RefineChip: Hashable, Identifiable {
        var chip: String
        var count: Int
        var id: String { chip }
    }

    /// Refinement chips from words common in relevant results ("whole", "2%", "lactose free"…).
    static func refineChips(query: String, names: [(name: String, brand: String?)], max limit: Int = 10) -> [RefineChip] {
        let qt = Set(queryTokens(query))
        let brands = Set(names.flatMap { normalize($0.brand).split(separator: " ").map(String.init) }.filter { $0.count > 2 }.map(singular))
        var counts: [String: Int] = [:]
        var order: [String] = []
        for item in names {
            var seen = Set<String>()
            let words = normalize(item.name).split(separator: " ").map(String.init)
            for (i, raw) in words.enumerated() {
                let w = singular(raw)
                if w.isEmpty || qt.contains(w) || stop.contains(w) || chipNoise.contains(w) || (w.count < 3 && !w.hasSuffix("%")) { continue }
                // shared/match.js skips a chip only when it matches /^\d+(\.\d+)?$/. Using
                // Double(w) != nil also swallowed "nan", "inf", "infinity" and "1e3" — and NAN is
                // a real infant-formula brand, so that refinement chip silently vanished.
                if pureNumberRx.test(w) || sizeTokenRx.test(w) { continue }
                if brands.contains(w) { continue }
                var chip = raw
                let next = i + 1 < words.count ? words[i + 1] : ""
                let prev = i > 0 ? words[i - 1] : ""
                if w == "lactose" && next == "free" { chip = "lactose free" }
                if w == "cage" && next == "free" { chip = "cage free" }
                if w == "grass" && next.hasPrefix("fed") { chip = "grass fed" }
                if w == "free" && ["lactose", "cage", "gluten", "sugar"].contains(prev) { continue }
                if w == "fed" && prev == "grass" { continue }
                if seen.contains(chip) { continue }
                seen.insert(chip)
                if counts[chip] == nil { order.append(chip) }
                counts[chip, default: 0] += 1
            }
        }
        let n = Double(max(names.count, 1))
        return order
            .compactMap { c -> RefineChip? in
                let k = counts[c] ?? 0
                return k >= 2 && Double(k) <= n * 0.85 ? RefineChip(chip: c, count: k) : nil
            }
            .sorted { $0.count > $1.count }
            .prefix(limit)
            .map { $0 }
    }
}
