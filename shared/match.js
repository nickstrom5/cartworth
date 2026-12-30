// Query/product relevance scoring. Shared by the server and the browser.
//
// Store search engines return plenty of tangential products ("milk chocolate" for "milk").
// We score every product so that summaries ("cheapest milk per gallon") only use true matches,
// while still letting the user see everything.

import { freshProduceAisle } from './units.js';

const STOP = new Set(['the', 'a', 'an', 'of', 'and', 'or', 'for', 'with', 'in', 'to', 'by', 'fresh', 'brand', 'ct', 'oz', 'lb', 'pack', 'pk']);

const SYNONYMS = {
  __proto__: null, // here and below: without it the word "constructor" finds the object's own and stops the comparison
  oj: ['orange', 'juice'],
  // "Oatly Original Oatmilk" scored 0 for "oat milk": one word, so neither query word was in the name (QA, 9 Nov 2026).
  oatmilk: ['oat', 'milk'],
  // Whole Foods' "Strawberry Rhubarb Yoghurt" was its strawberries in three metros: the British spelling missed the trap.
  yoghurt: ['yogurt'], yoghurts: ['yogurt'],
  // One spelling each, so "bbq sauce" finds Sweet Baby Ray's Barbecue Sauce and "black-eyed peas"
  // finds Bush's Blackeye Peas (the holiday matrix).
  // One token: split, its "in" made the "tuna in oil" rule skip the next words, so "Bone-In Butt Pork
  // Shoulder Steak" hid its 'pork' and answered Valentine's "steak" (the state x holiday audit).
  'bone-in': ['bonein'], 'skin-on': ['skinon'],
  barbecue: ['bbq'], 'bar-b-q': ['bbq'], blackeye: ['black', 'eyed'], blackeyed: ['black', 'eyed'],
  tp: ['toilet', 'paper'],
  evoo: ['extra', 'virgin', 'olive', 'oil'],
  pb: ['peanut', 'butter'],
  pj: ['pajama'],
  bsb: ['boneless', 'skinless', 'breast'],
  bscb: ['boneless', 'skinless', 'chicken', 'breast'],
  hh: ['half', 'half'],
  'half-and-half': ['half', 'half'],
  // One word for one product: Libby's "100% Pure Pumpkin" is pumpkin puree, and Thanksgiving's
  // "pumpkin puree" missed it, and ALDI's, by name (the Thanksgiving run, Dallas).
  puree: ['pure'],
  // Nestle Toll House sells chocolate chips as "Morsels"; "chocolate chips" missed the best-known bag.
  morsel: ['chip'], morsels: ['chip'],
  // Kraft sells "Macaroni & Cheese"; shoppers type "mac and cheese" (the Thanksgiving food styles run).
  mac: ['macaroni'],
};

// Phrases rewritten before tokenising, on both sides, so one product has one spelling. From the
// Thanksgiving food styles run (3 Nov):
// - Dietary labels are one claim each. Split, "gluten free stuffing" took half its credit from
//   "Fat Free" and "Sugar Free", and "vegan butter" could never match "Plant-Based Butter".
// - Regional names for the same product: Southern "cornbread dressing" is stuffing, "chitlins" are
//   chitterlings, "prime rib" is sold as a rib roast, pernil is a pork shoulder, japchae is made
//   with glass noodles, and US "yams" are sweet potatoes (not the mountain, purple or Chinese yam).
const PHRASES = [
  [/\bgluten[- ]free\b/g, 'glutenfree'],
  [/\b(?:dairy|milk)[- ]free\b|\bnon[- ]?dairy\b/g, 'dairyfree'],
  [/\bmeat[- ]?free\b|\bmeatless\b/g, 'meatless'],
  [/\bplant[- ]based\b/g, 'plant'],
  [/\b(cornbread|oyster|sausage|southern|turkey) dressing\b/g, '$1 stuffing'],
  [/\bchitlins?\b/g, 'chitterlings'],
  // Beef, said outright: BJ's "Boneless Pork Rib Roast" was Atlanta's prime rib.
  [/\bprime rib\b/g, 'beef rib roast'],
  [/\bpernil\b/g, 'pork shoulder'],
  [/\b(?:japchae|jap chae|dangmyeon|dang myun)\b/g, 'glass noodles'],
  [/(?<!\b(?:mountain|purple|chinese|japanese|white|african|true|ube) )\byams?\b/g, 'sweet potatoes'],
  // From re-scoring every cached Thanksgiving answer (18-19 Nov 2026).
  // "Bone In" with no hyphen: split, 'bone' is a pet-aisle trap and "Jennie-O Bone In Turkey Breast"
  // scored 0.12; Stater Bros' $1.99/lb breast tied Los Angeles' winner and was hidden.
  [/\bbone[- ]in\b/g, 'bonein'], [/\bskin[- ]on\b/g, 'skinon'],
  // Label phrases that describe the product and are not another one: Kroger's "Tender and Juicy
  // Whole Frozen Turkey" ($0.99/lb, hidden at 16 Kroger banners by 'tender'), Jewel's "Broth Basted
  // Turkey", Trader Joe's "Pecan Pieces Dry Toasted" ('dry' is a milk base). ("Vitamin D" on a milk
  // label is forgiven in BENIGN_BEFORE, so the words still answer a search for vitamins.)
  [/\btender (?:and |n )?juicy\b/g, 'juicy'], [/\bbroth[- ]basted\b/g, 'basted'],
  [/\bdry[- ]toasted\b/g, 'toasted'],
  // The film of ice on raw frozen poultry and fish, not a sweet glaze: Walmart's "Great Value Chicken Party Wings,
  // Ice Glazed" scored 0.47 (the Big Game list, 29 Dec 2026).
  [/\bice[- ]glazed\b/g, ''],
  // The trade's other names for the same can or bag: Ocean Spray's catalogue says "Whole Cranberry
  // Sauce" (69 store rows missed "whole berry cranberry sauce"), French's own product is "Crispy
  // Fried Onions" (the brand alone supplied 'french'; every store brand was hidden), and
  // brown-and-serve rolls are dinner rolls.
  [/\bwhole cranberry sauce\b/g, 'whole berry cranberry sauce'], [/\bcranberry sauce whole\b(?! berr)/g, 'whole berry cranberry sauce'],
  [/\bcrispy fried onions?\b|\bfried onions? crispy\b/g, 'french fried onion'],
  [/\bbrown (?:and |n )?serve rolls?\b/g, 'brown and serve dinner roll'],
  // The Lunar New Year run (29 Dec 2026): "pak choi" and "bokchoy" found no bok choy, and H Mart's "Hanrabong
  // Mandarine" is a mandarin.
  [/\b(?:bok|pak|pac|pok|boc|buk)[- ]?cho[iy]\b/g, 'bok choy'], [/\bmandarines?\b/g, 'mandarin'],
];

// Words that turn a product into something else when they FOLLOW the searched noun:
// "milk" -> "milk chocolate", "banana" -> "banana bread", "chicken" -> "chicken broth", "egg" -> "egg noodles".
const TRAPS = new Set([
  'chocolate', 'candy', 'cookie', 'cracker', 'cereal', 'snack', 'bread', 'crumb', 'muffin', 'cake', 'pie', 'brownie', 'donut',
  'sauce', 'dressing', 'soup', 'broth', 'stock', 'bouillon', 'seasoning', 'marinade', 'rub', 'gravy', 'mix', 'powder',
  'drink', 'juice', 'smoothie', 'shake', 'yogurt', 'creamer', 'cheese', 'noodle', 'pasta', 'ramen', 'ricotta',
  'soap', 'shampoo', 'conditioner', 'lotion', 'candle', 'freshener', 'spray', 'wipe', 'detergent', 'cleaner', 'filter', 'mug',
  'treat', 'dog', 'cat', 'pet', 'kibble', 'bone', 'infant', 'toddler', 'gummy', 'gummies', 'vitamin', 'supplement',
  'extract', 'syrup', 'spread', 'dip', 'jam', 'jelly', 'preserve', 'pudding', 'gelatin', 'hash', 'fry', 'surprise', 'popsicle', 'bar', 'bite', 'chip', 'crisp',
  'nugget', 'tender', 'patty', 'burger', 'sausage', 'jerky', 'salad', 'sandwich', 'wrap', 'pizza', 'meal', 'entree', 'kit',
  // Compound-modifier nouns: "peanut butter", "cream cheese", "macaroni and cheese", "beef base",
  // "butter lettuce". Without these the head noun matched and the product scored as a real hit.
  'peanut', 'cream', 'macaroni', 'mac', 'chili', 'base', 'lettuce', 'dinner', 'casserole', 'bisque',
  // "Tomato Ketchup" and "Tomato Paste" were the best "tomatoes", "Spaghetti Squash" the best
  // "spaghetti" (the nationwide audit, Nashville/Burlington/New Orleans).
  'ketchup', 'catsup', 'paste', 'squash',
  // singular() keeps an -as ending, so the plural needs its own entry ("Tortillas, White Corn" won
  // "corn"); and filled buns that are not bread buns ("Manapua" won Hawaii's "buns").
  'tortillas', 'manapua', 'bao', 'siopao', 'fork', 'spoon', 'cutlery', 'drop', 'lozenge',
  'stew', 'hummus', 'pesto', 'salsa', 'guacamole', 'dressing', 'concentrate', 'concentrated', 'substitute', 'flavoring',
  // Sam's Club's "Kinder's Garlic Butter Restaurant-Style Crispy Tots" (Frozen Tater Tots) was
  // Cheyenne's best "butter", and its "Bauducco All Butter Panettone" its butter in four more cities;
  // Vallarta's "Bravo Pavo Especias" (a spice blend filed under Turkey Breast) was its turkey breast
  // (every cached answer re-scored, 19 Nov 2026).
  'tot', 'panettone', 'especias',
  // Head nouns that make the searched word a modifier: "butter popcorn", "butter shrimp",
  // "all butter danish". Found in live Sam's Club and Costco results, where each one produced an
  // absurd per-pound price that then set the scale of the per-store chart.
  'popcorn', 'pretzel', 'granola', 'danish', 'twist', 'pastry', 'scone', 'croissant', 'roll',
  'shrimp', 'salmon', 'tuna', 'crab', 'lobster', 'scallop', 'fish', 'chicken', 'beef', 'pork',
  // The rest of the shellfish, for the same reason: "Garlic Butter Mussels", "Clams in Butter
  // Sauce" and "Butter Garlic Squid" are seafood, not butter. Handoff from the round-2 directory
  // fixer. "Oyster mushrooms" are mushrooms: see BENIGN_BEFORE.
  'clam', 'mussel', 'oyster', 'squid', 'octopus',
  'turkey', 'ham', 'bacon', 'steak', 'ravioli', 'lasagna', 'pierogi', 'dumpling', 'taco', 'burrito',
  'cupcake', 'brownie', 'toffee', 'fudge', 'caramel', 'praline', 'nut', 'almond', 'cashew', 'pecan',
  // Single-serve and concentrated forms that cannot be compared on unit price with the thing
  // itself: a K-Cup box against ground coffee, a wellness shot against a carton of juice. Found in
  // live Cermak, Tony's and Whole Foods results at 16x to 59x the median.
  'pod', 'keurig', 'capsule', 'shot', 'concentrate', 'instant', 'powdered',
  // Non-food that shares a food word. "Body Butter" skincare was matching a butter search at
  // $119/lb in live Sprouts results, alongside a belly balm and a tallow elixir. Cookware too:
  // Whole Foods lists a "One Egg Pan" against a search for eggs.
  'skincare', 'balm', 'salve', 'elixir', 'tallow', 'body', 'wellness', 'serum', 'moisturizer',
  // NOT 'pan' or 'skillet': "Pan Pizza" and "skillet meal" are real foods, and adding them made a
  // pizza search reject DiGiorno. Cookware like Whole Foods' "One Egg Pan" is left to the
  // plausibility guard, which flags it on unit price instead of guessing from the name.
  'cookware', 'utensil',
  // Hardware that shares "aluminum foil": Meijer's cheapest "aluminum foil" match in round 2's
  // Milwaukee and Kenosha captures was a "Flexible Aluminum Foil Duct" for a dryer vent, at $11.99,
  // and the next a roll of HVAC foil tape. No grocery search contains these words.
  'duct', 'hvac', 'tape',
  // Prepared forms that are not the raw ingredient.
  'boiled', 'deviled', 'pickled',
  // Imitation products and prepared dishes, found in live results: margarine sold as "Tastes Like
  // Butter", and "Buttery Mashed Potatoes" scoring as butter.
  'margarine', 'buttery', 'imitation', 'potato', 'potatoes', 'mashed', 'casserole', 'gratin', 'pierogi', 'pilaf',
  'oil', 'vinegar', 'tea', 'coffee', 'cone', 'waffle', 'pancake', 'bagel', 'tortilla', 'bun', 'biscuit', 'croissant',
  'pastry', 'granola', 'bouquet', 'plant', 'seed', 'fertilizer', 'toy', 'costume', 'card', 'flavored', 'flavor', 'cream', 'butter',
  // Legumes as a compound modifier: "Brown Sugar & Hickory Baked Beans" covered both words of
  // "brown sugar" and became ALDI's, Mariano's and Meijer's cheapest brown sugar in live results,
  // beating the real 4 lb bag sitting in the same response. Safe for the basket because a trap is
  // skipped whenever the shopper typed it, so "green beans" is untouched.
  'bean', 'lentil', 'chickpea',
  // Bakery shapes that carry a fruit name: Sam's Club's "Cranberry Orange Walnut Boule" was the
  // store's headline price for fresh cranberries at $5.05/lb.
  'boule', 'loaf', 'baguette', 'walnut', 'pistachio',
  // Alcohol. Hard cider scored 0.80-0.90 against "apple cider" in every ZIP and at $170/gal it
  // dragged the median far enough to move the plausibility floor. A grocery price comparison also
  // should not answer "apple cider" with a six-pack of 6.9% ABV. Guarded by the query, so someone
  // searching for wine or seltzer still finds it.
  'hard', 'alcoholic', 'beer', 'ale', 'lager', 'ipa', 'wine', 'vodka', 'whiskey', 'whisky', 'rum',
  'tequila', 'bourbon', 'liqueur', 'brandy', 'cocktail', 'hopped', 'cerveza', 'seltzer',
  // 'wine' alone missed the wine itself: flyers print the grape, not the word. JaM Cellars'
  // "Butter" Chardonnay ($16.99) scored 0.92 against butter in the weekly-ad search, the same as a
  // pound of Land O Lakes (handoff from the round-2 directory fixer). Grapes and producer words
  // only; not 'champagne' or 'rose', which also name grapes, vinegars and rose water.
  'chardonnay', 'merlot', 'cabernet', 'pinot', 'sauvignon', 'riesling', 'moscato', 'zinfandel', 'malbec',
  'prosecco', 'stout', 'perry', 'cellars', 'winery', 'vineyard', 'brewery', 'brewing',
  // Health and beauty that borrows a food word. "Redken All Soft Heavy Cream Treatment" at
  // $632/gal was a relevant match for "heavy cream", and a "Rosemary Apple Cider Scalp Detox
  // Tonic" for apple cider.
  'treatment', 'tonic', 'detox', 'scalp', 'hair', 'cosmetic', 'makeup', 'deodorant',
  // Seasonings and dressings named after the dish. A 1.12 oz jar of "McCormick Pumpkin Pie Spice"
  // is correctly priced at $99.86/lb and has nothing to do with the price of a pumpkin pie, but it
  // scored as one in every ZIP and then tripped the plausibility guard on a price that was right.
  'spice', 'vinaigrette',
  // Christmas and Hanukkah look-alikes: a ham glaze packet is not a ham, cream cheese frosting is not
  // cream cheese, and "Sardines in Vegetable Oil" is not vegetable oil (tuna was already a trap).
  'glaze', 'frosting', 'icing', 'sardine', 'anchovy', 'mackerel', 'herring',
  // A can of pie filling and a bag of marshmallows named after what they taste of or look like:
  // "Lucky Leaf Caramel Apple Fruit Filling" (Meijer, Food Lion) answered "caramel apples", and
  // "Jet-Puffed Candy Corn Shaped Halloween Fall Marshmallows" (Rouses, ShopRite) "halloween candy"
  // (the Halloween run).
  'filling', 'marshmallow',
  // Dough for the dish: El Super's "Traditional Prepared Tamale Masa" answered "tamales" in El Paso
  // (the Thanksgiving food styles run). Asking for masa finds it.
  'masa',
  // H Mart's "Tobagi Oyster Kimchi" answered "oysters" in Atlanta.
  'kimchi',
  // ALDI's "Chef's Cupboard Turkey Stuffing" answered "fresh turkey" in Charlotte (the Thanksgiving
  // core list). A search for stuffing still finds it: a trap is skipped when the shopper typed it.
  // Costco's "Rodelle Gourmet Turkey Brine", 25 oz of seasoning, answered Anchorage's "fresh turkey".
  'stuffing', 'brine', 'brining',
]);

/**
 * Whole-name markers for things that are not groceries at all.
 *
 * The position-aware trap loop cannot see these: it skips any word sitting behind an "in" or
 * "with" phrase (so "tuna in oil" is not penalised), and that is exactly where the giveaway word
 * lands in "Turkey in Disguise (Hardcover)". Sam's Club returned that children's book at 0.87 for
 * a turkey search, and Meijer returned an "Owala ... Stainless Steel Bottle" at $28.66/lb for
 * marshmallows. Matching the whole name sidesteps the position rules entirely.
 *
 * Holiday decor joined the list in the Christmas run: Walmart's "LED Light-Up Christmas Candy Cane
 * Lawn Stakes" (10 ct, $12.88) was Chicago's best price for candy canes. Not 'christmas tree' (Little
 * Debbie's Christmas Tree Cakes are food), 'decorations' (cake decorations are baking aisle) or
 * 'stocking' (a candy-filled stocking is candy).
 */
const NON_GROCERY_RE = /\b(?:satin flowers?|silk flowers?|artificial flowers?|faux|hardcover|paperback|board book|audiobook|dvd|blu-?ray|vinyl record|jigsaw|puzzle|stainless steel|tumbler|cookbook|gift card|apparel|t-shirt|lawn|light-?up|led lights?|string lights|inflatable|ornaments?|wreaths?|garland|tree topper|gift wrap|wrapping paper|nativity|figurines?|pajamas|sweater|scrub|dolls?|gift bags?|battery[- ]operated|books?|scented)\b/i;

// Party goods, kitchen tools and costume pieces named after a food or a holiday. Unlike
// NON_GROCERY_RE these are things a shopper may well search for, so asking for one finds it. The
// third Halloween run (24 Oct) found them answering "pumpkin": a vinyl tablecloth, an eye mask, an
// ice mold, scratch art, silicone baking pans, a carving light, a balloon and a glow wand. Only
// compound or unambiguous words: 'pan' alone is pan dulce, 'light' alone is light cream and light
// tuna, 'kit' alone is a salad kit, 'wand' alone is a candy wand. Candles and wax melts moved here
// from NON_GROCERY_RE so that a search for birthday candles finds them. Napkins and paper plates
// from the live rerun (26 Oct): ALDI's "Kirkton House Fall Napkins, Pumpkin" was the best pumpkin in
// nine states. Thanksgiving's (3 Nov) are the table and the roasting pan: a turkey centerpiece, a
// gravy boat, a pie crust shield, a baster, turkey-size oven bags and a roasting rack.
const NON_FOOD_RE = /\b(?:(?:eye |face |sheet |sleep )?masks?|(?:ice |candy |chocolate |silicone |cake |cookie )?molds?|moulds?|tablecloths?|table ?covers?|table runners?|placemats?|napkins?|paper (?:plates?|cups?|bowls?|towels?)|(?:dessert|dinner|party|luncheon|beverage|cocktail) plates?|stencils?|balloons?|(?:glow|magic|bubble|wizard|witch|fairy|pumpkin|light-?up) wands?|glow sticks?|scratch art|coloring (?:books?|pages)|stickers?|costumes?|carving (?:kits?|tools?|sets?)|craft kits?|(?:baking|cake|muffin|loaf|sheet|roasting|bundt|pie|springform|cupcake) pans?|bakeware|silicone|\d+ in 1 lights?|flashlights?|night ?lights?|tea lights?|wax melts?|candles?|centerpieces?|gravy boats?|gravy separators?|basters?|pie (?:crust )?shields?|(?:roasting|roaster|turkey) racks?|roaster pans?|foil roasters?|oven (?:[a-z]+ )?bags?|turkey lifters?|(?:meat |oven )?thermometers?|cookie cutters?|(?:dish|kitchen|hand|tea) towels?|plush|(?:avocado|apple|cheese|egg|onion|potato) (?:slicers?|savers?|tools?|corers?|mashers?))\b/;

/**
 * Qualifiers that turn a trap noun back into an ordinary description of the searched product.
 *
 * "Sweet Cream Butter" is the standard US label for plain butter — Land O'Lakes, Kirkland, Dutch
 * Farms and every ALDI store brand use it — but 'cream' is a trap so that "cream cheese" does not
 * score as cheese. The result was that plain butter scored 0.40 and lost to spreadable blends at
 * 0.97, and the per-store chart overstated Costco's cheapest butter by 100% and ALDI's by 42%.
 * Only the occurrence immediately after the qualifier is forgiven, so "Sweet Cream ICE Cream" is
 * still trapped on its second 'cream'.
 */
// From the Christmas run: "Sprinkles Mix" is sprinkles; "Ocean Spray" is a brand, not a household
// spray (its Jellied Cranberry Sauce scored 0.37 and was refused in every cranberry search); and a
// "Juice Cocktail" is juice, not alcohol.
const BENIGN_AFTER = { __proto__: null, cream: new Set(['sweet', 'whipping']), mix: new Set(['sprinkle']), spray: new Set(['ocean']), cocktail: new Set(['juice']), concentrate: new Set(['from']), drop: new Set(['dew']), squash: new Set(['zucchini', 'yellow', 'summer', 'butternut', 'acorn']) };
/** The mirror image: a trap noun forgiven when the word right AFTER it names what it is. "King
 * Oyster Mushrooms" are mushrooms, so 'oyster' must not bury them in a mushroom search. */
// Bread flour is flour: 'bread' is a trap so that "banana bread" is not bananas.
// "Pecan Smoked Andouille" is smoked over pecan wood (Rouses, New Orleans).
// PET is a brand of evaporated milk, not pet food (the Thanksgiving core list).
// "Vitamin D" (or "Vitamins A & D") on a label is a fortification, not the supplement aisle:
// "Carnation Evaporated Milk Vitamin D" and every "Vitamin D Whole Milk" scored 0.40 (19 Nov 2026).
// Roll butter is butter in a roll ("Minerva Dairy Amish Roll Butter"), not a bread roll.
// Cracker Barrel is a cheese maker and a cracker cut a slice of cheese: both read as crackers, so every Cracker
// Barrel cheddar scored 0.37 for "cheddar cheese" (29 Dec 2026).
const BENIGN_BEFORE = { __proto__: null, oyster: new Set(['mushroom']), cream: new Set(['cracker']), cheese: new Set(['cracker']), bread: new Set(['flour']), pecan: new Set(['smoked', 'wood']), pet: new Set(['evaporated']), vitamin: new Set(['d', 'a']), roll: new Set(['butter']), cracker: new Set(['barrel', 'cut']), macaroni: new Set(['product']) };
// ...and it does not come between a base and its noun: "Weis Quality Evaporated Vitamin D Milk" is
// evaporated milk, not milk. The index of the word before the label, or before the noun.
function beforeLabel(words, headIdx) {
  let i = headIdx - 1;
  if (words[i] === 'added') i -= 1;
  if (words[i] !== 'd') return headIdx - 1;
  i -= 1;
  if (words[i] === 'and') i -= 1;
  if (words[i] === 'a') i -= 1;
  return words[i] === 'vitamin' ? i - 1 : headIdx - 1;
}

// Named cheeses, as traps for the dairy searches only. Trader Joe's "Raw Milk Cave Aged Le Gruyère",
// $19.99/lb and without the word "cheese", scored 0.81 for "milk" and was named on the milk card
// ("Sold by the lb, so not ranked per gal", the 3 Nov review recording). Not general TRAPS: for most
// searches a cheese name is a flavour of the product ("White Cheddar Popcorn", "Cheddar Crackers").
const CHEESE_NAMES = new Set(['gruyere', 'cheddar', 'mozzarella', 'parmesan', 'parmigiano', 'reggiano', 'pecorino', 'asiago', 'brie',
  'camembert', 'gouda', 'havarti', 'fontina', 'provolone', 'muenster', 'colby', 'monterey', 'swiss', 'emmental', 'emmentaler', 'comte',
  'jarlsberg', 'manchego', 'feta', 'chevre', 'gorgonzola', 'roquefort', 'stilton', 'mascarpone', 'burrata', 'halloumi', 'paneer',
  'raclette', 'cotija', 'queso', 'fromage', 'kase', 'cheesecake']);
// Gravy granules are a dry mix, like the 'mix' the general list refuses: Grocery Outlet's "Bisto Gravy
// Granules for Beef" (6 oz, aisle Gravy Mix) was Portland's and Washington's best "gravy", by weight
// against jars (19 Nov 2026). For gravy only: as a general trap it took onion granules out of
// "onions", which moved a median that a size-outlier flag in Oklahoma City rested on.
// Farina is a wheat cereal: Bravo files "Sa Farina Cream" under Heavy Cream, and once its slug gave it a
// price per gallon it was Bravo's heavy cream in Queens (every cached answer re-scored, 20 Nov 2026).
// Only beside cream and milk: "Farina 00" is Italian flour, and farina a hot cereal (the review).
const NOT_DAIRY_WORDS = new Set([...CHEESE_NAMES, 'farina']);
// The varieties a shopper searches by. Not "queso", which is the dip as often as the cheese.
const CHEESE_VARIETIES = new Set([...CHEESE_NAMES, 'ricotta', 'romano', 'jack'].filter((w) => !['queso', 'cheesecake', 'fromage', 'kase'].includes(w)));
// Neufchatel is cream cheese with a third less fat, and a search for cheese is not answered by cream cheese.
const HEAD_TRAPS = { __proto__: null, cheese: new Set(['neufchatel']), milk: NOT_DAIRY_WORDS, cream: NOT_DAIRY_WORDS, butter: CHEESE_NAMES, gravy: new Set(['granule']) };

// Plant bases in front of the noun make a different product: "almond milk", "coconut milk", "oat creamer".
const ALT_BASE = new Set(['almond', 'oat', 'oatmilk', 'soy', 'coconut', 'cashew', 'rice', 'hemp', 'macadamia', 'pea', 'plant', 'pistachio', 'flax', 'banana', 'evaporated', 'condensed', 'powdered', 'dry', 'goat']);

// Prepared/processed forms are still the product but rarely what a price-checker wants.
const MILD = new Set(['frozen', 'dried', 'liquid', 'breaded', 'stuffed', 'rotisserie', 'cooked', 'grilled', 'fried', 'marinated', 'seasoned', 'smoked', 'glazed', 'sweetened', 'mini', 'snack', 'kids',
  // Trader Joe's "Candied Pecans", 5 oz at $15.97/lb, answered Dallas's "pecans" (the Thanksgiving core list).
  'candied']);

// How the food is kept, not what it is. Only these are forgiven when the retailer's own category
// is exactly what was searched (see catCoversQuery). 'dried' is deliberately NOT here: dried
// cranberries are a different commodity from fresh ones and sell at a wildly different price per
// pound, and 'smoked' likewise makes a turkey a different purchase.
const STORAGE_STATE = new Set(['frozen', 'chilled', 'refrigerated']);

// Flavors make it a different product for price comparison ("chocolate milk" vs "milk").
const FLAVOR = new Set(['chocolate', 'strawberry', 'vanilla', 'banana', 'caramel', 'mocha', 'cinnamon', 'honey', 'maple', 'pumpkin', 'peppermint', 'cookie', 'cherry', 'blueberry', 'raspberry', 'peach', 'mango', 'coconut', 'hazelnut', 'flavored', 'flavor']);
// Flavours that ARE the product when the shopper names it: candy canes are peppermint, fudge and
// brownies are chocolate. Without this, "Brach's Peppermint Candy Canes" scored 0.46 against
// "candy canes" and every real cane was refused, leaving a light-up lawn stake as the best price
// (the Christmas run). Keyed by a word of the query.
const INHERENT_FLAVOR = { __proto__: null, cane: new Set(['peppermint']), bark: new Set(['peppermint', 'chocolate']), fudge: new Set(['chocolate']), brownie: new Set(['chocolate']), truffle: new Set(['chocolate']), cocoa: new Set(['chocolate']), tomato: new Set(['cherry']), tomatoes: new Set(['cherry']) };

// Words that describe, rather than change, what a particular query asks for. The trap and flavour
// rules are general ("beef" before a noun usually makes it a different food), but for some queries
// the word is simply the product's own description: a steak search is answered by "Beef Ribeye
// Steak", a wine search by a Cabernet, "buns" by "Hot Dog Buns". Found by the holiday matrix
// (test/qa-holiday-matrix.test.js), where each of these hid the real product from a holiday list.
const BEEF_CUT = ['beef', 'bone', 'frozen', 'smoked'];
const ANIMALS = ['beef', 'pork', 'chicken', 'turkey', 'lamb', 'bone', 'frozen', 'smoked'];
const ALCOHOL_WORDS = ['wine', 'red', 'white', 'rose', 'sparkling', 'chardonnay', 'merlot', 'cabernet', 'pinot', 'sauvignon', 'riesling', 'moscato', 'zinfandel', 'malbec', 'prosecco', 'cellars', 'winery', 'vineyard', 'brut', 'champagne', 'cava',
  // "Extra Dry" is a sweetness, not dry milk: Cook's 1.5 L Extra Dry (Ralphs) scored 0.50.
  'dry'];
const QUERY_ALLOWS = Object.assign(Object.create(null), Object.fromEntries(Object.entries({
  wine: ALCOHOL_WORDS, prosecco: ALCOHOL_WORDS, champagne: ALCOHOL_WORDS,
  // Beef only for steak and brisket: "Pork Brisket Sparerib Strip" won Hanukkah brisket and "Pork Shoulder
  // Steak" Valentine's steak (the state x holiday audit), a different animal at a different price.
  steak: BEEF_CUT, ribeye: BEEF_CUT, brisket: BEEF_CUT, rib: ANIMALS, chop: ANIMALS, roast: [...ANIMALS, 'stuffed'], tenderloin: ANIMALS,
  sirloin: ANIMALS, wing: ANIMALS, dog: [...ANIMALS, 'frank'], frank: ANIMALS, brat: [...ANIMALS, 'beer'], sausage: ANIMALS,
  turkey: ['frozen'], ham: ['honey', 'spiral', 'smoked', 'pork', 'glazed', 'cooked'],
  bun: ['hot', 'dog', 'hamburger', 'seed', 'sesame'], croissant: ['butter', 'mini'], flower: ['bouquet', 'cut', 'mixed'],
  pumpkin: ['pie', 'carving'], stuffing: ['mix', 'turkey', 'chicken', 'cornbread', 'herb', 'seasoned', 'broth', 'flavor', 'flavored'],
  candy: ['snack', 'halloween', 'chocolate', 'assortment'], wrapper: ['wrap', 'round', 'frozen', 'noodle'], chip: ['potato', 'tortilla', 'kettle'],
  tortilla: ['taco', 'soft'], tortillas: ['taco', 'soft'], chocolate: ['bar', 'dark'], pea: ['dry', 'dried'], peas: ['dry', 'dried'], filling: ['mix'],
  // Black-eyed peas are beans, and come seasoned and frozen: Stater Bros' "Blackeye Peas Beans" (15 oz, 99c) and
  // Bravo's "Iberia Black Eyed Beans" (16 oz, 79c) were refused on 'bean', Publix's Luck's "Seasoned with Pork"
  // (87c) on 'seasoned' (the New Year's list, 29 Dec 2026).
  eyed: ['bean', 'seasoned', 'frozen'],
  // Rice and dried noodles are noodles: Grocery Outlet's "Pad Thai Rice Noodle" scored 0.47 for "noodles" where
  // spaghetti scored 0.87 (the Lunar New Year run, 29 Dec 2026).
  noodle: ['rice', 'dry', 'dried'],
  // Neufchatel answers "cream cheese", not "cheese" (HEAD_TRAPS).
  cream: ['neufchatel'], neufchatel: ['cheese', 'cream'],
  // A cheese searched for by its variety is named with the word: "cheddar" refused "Kraft Sharp Cheddar Cheese"
  // (0.40), and so did mozzarella, parmesan, feta and the rest (29 Dec 2026). Smoked gouda is a gouda.
  ...Object.fromEntries([...CHEESE_VARIETIES, 'queso'].map((w) => [w, ['cheese', 'smoked']])),
  cheese: ['smoked'], string: ['snack'],
  // Fish and mozzarella sticks are breaded and frozen: "Great Value Breaded Fish Sticks, Frozen" scored 0.31.
  stick: ['breaded', 'battered', 'frozen'],
  watermelon: ['mini', 'seedless', 'personal'], bar: ['oat', 'honey'], bacon: ['smoked', 'hardwood', 'pork'],
  // The Thanksgiving food styles run: chitterlings and andouille are pork (andouille is a sausage),
  // tamales come pork, chicken or cheese, tres leches is a cake, flan is caramel custard, a boxed
  // mac and cheese is a "Dinner", and japchae's glass noodles are made from sweet potato starch.
  chitterling: ['pork', 'frozen', 'cleaned'], andouille: ['sausage', 'pork', 'chicken', 'smoked', 'cajun'],
  // Lumpia wrappers, tamales and pie crusts are sold frozen: Seafood City's "Pamana Frozen Lumpia
  // Wrapper" was refused in Houston.
  tamale: ['pork', 'chicken', 'beef', 'cheese', 'bean', 'sweet', 'red', 'green', 'frozen'], crust: ['frozen', 'pastry', 'graham', 'cracker', 'butter', 'buttery'], lech: ['cake'], flan: ['caramel'],
  macaroni: ['dinner'], glass: ['sweet', 'potato', 'starch'],
  // Turkey gravy is gravy, a condensed soup is the soup (Campbell's Cream of Mushroom is sold condensed;
  // 'condensed' is a plant-base word for milk) and a pie crust is pastry. The Thanksgiving core list.
  gravy: ['turkey', 'chicken', 'beef', 'pork', 'flavor', 'flavored'], soup: ['condensed'],
  // The cheapest row is the store brand, and its label describes it: ALDI's "Real Chicken Broth
  // Stuffing Mix" (78c, hidden in all 27 ALDI answers; ALDI wins stuffing mix in 16 of them),
  // Kroger's "Chicken Flavored Stuffing Mix", "Beef Flavored" gravy at Food Lion and Walmart, a
  // "Graham Cracker" or "All Butter" pie crust, Costco's "All Butter Dinner Rolls".
  roll: ['butter', 'buttery'],
  // Nabisco's and Kellogg's catalogue names end in "Lunch Snacks" ("Premium Original Saltine Crackers,
  // Lunch Snacks 16 oz" 0.22, "Ritz Original Crackers, Snacks For Kids And Adults" 0.05), and a cracker
  // can be a butter, seed or crisp one (the New Year's run, 29 Dec 2026).
  cracker: ['snack', 'kids', 'kid', 'butter', 'crisp', 'seed', 'oat'],
}).map(([k, v]) => [k, new Set(v)])));
// Products that normally come in flavours, where a flavour word is the variety, not a different food.
// A holiday roast is named for its flavour: Whole Foods' "Hazelnut Cranberry Plant Based Roast"; so are
// flan and tres leches ("Goya Coconut Flan", "Strawberry Tres Leches Cake").
const FLAVOR_OK_HEADS = new Set(['roast', 'flan', 'lech', 'bar', 'chip', 'cereal', 'candy', 'soda', 'bread', 'ham', 'meat', 'cracker', 'cookie', 'sauce', 'bean', 'granola', 'applesauce']);

// Compound names that are a different product from the query word inside them. HEAD: the query
// word is the modifier ("peanut butter cups" are candy, "celery salt" a seasoning); fires when the
// query has a word of the phrase but not its last. MODIFIER: the query word is the head but the
// modifier changes it ("baking soda" is not soda); fires when the query has the last word but not
// the first. Both from the holiday matrix.
const HEAD_COMPOUNDS = ['peanut butter cup', 'bacon bit', 'corn flake', 'corn tortilla', 'flour tortilla', 'celery salt', 'celery seed',
  'onion salt', 'garlic salt', 'yogurt raisin', 'yogurt covered', 'yogurt pretzel', 'wine glass', 'glass set', 'champagne flute',
  'sugar free', 'charcoal toothpaste', 'chocolate milk',
  // BJ's "Wellsley Farms 12 Inch Pumpkin Pie" answered "pumpkin" (the Halloween run). "Pie Pumpkin" is a pumpkin.
  'pumpkin pie',
  // Celery root (celeriac) is another vegetable: Food Bazaar's "Celery Root (Knob)" answered "celery" (Thanksgiving, NYC).
  'celery root',
  // A cheese dip answered "salsa" at ALDI (the Big Game list, 29 Dec 2026).
  'salsa con queso',
  // King oyster mushrooms are mushrooms: 99 Ranch's answered "oysters" in Houston (the Thanksgiving food styles run).
  'oyster mushroom',
  // Snack sticks: "Archer Beef Sticks with Prime Rib" (Meat Jerky) answered "prime rib" in Atlanta.
  'beef stick', 'meat stick',

  // Brown Turkey is a fig: Key Food's "Organic Heirloom Brown Turkey Fig Tree", 8 oz of figs, answered
  // Newark's "fresh turkey" (the Thanksgiving core list rerun).
  'turkey fig',
  // Found by probing the Thanksgiving list against names with no aisle (15 Nov 2026): "Onion Rings"
  // answered "onions", Dr. Brown's "Cel-Ray Celery Soda" "celery", and "Marshmallow Fluff" and Peeps
  // "Marshmallow Chicks" "marshmallows". A store that gives no aisle (ALDI, Trader Joe's) has only the name.
  'onion ring', 'celery soda', 'marshmallow fluff', 'marshmallow creme', 'marshmallow cream', 'marshmallow chick', 'marshmallow bunny',
  // Turkey is a hard red wheat: Costco's "Lehi Roller Mills Turkey Flour, 25 lbs" (Bread Flour) answered
  // "turkey" in Salt Lake City at $0.64/lb, under every bird (the Thanksgiving core list, 18 Nov 2026).
  'turkey flour',
  // Celery cabbage is napa cabbage: Safeway's (aisle Napa Cabbage) was Wilmington's runner-up for
  // "celery", named in the claim (every cached answer re-scored, 19 Nov 2026).
  'celery cabbage', 'celery flake',
  // Amish roll butter is butter: with 'butter' allowed on a roll (QUERY_ALLOWS) "Minerva Dairy Amish
  // Roll Butter" answered "rolls" (the review of this change, 19 Nov 2026).
  'roll butter'];
const MODIFIER_COMPOUNDS = ['baking soda', 'cooking wine', 'creme egg', 'cadbury egg', 'chocolate egg', 'plastic egg', 'mini egg',
  'candy corn', 'corned beef brisket', 'cottage cheese', 'salisbury steak',
  // Scallions are not onions: ShopRite's "Green Onions (Scallions)" answered "onions" (Thanksgiving, NYC).
  'green onion', 'spring onion',
  // ...nor are knob onions (spring onions with a bulb): Pete's "Medium Knob Onions", one bunch at 9¢,
  // was Chicago's cheapest "onions" (the Thanksgiving core list, 13 Nov 2026).
  'knob onion',
  // Filled milk is evaporated milk with vegetable fat for the butterfat: "Always Save FILLED MILK" and
  // "Evaporated Filled Milk" were the runner-up "evaporated milk" in New Orleans and Phoenix (same run).
  'filled milk',
  // Chinese celery is a leaf vegetable of its own: Woodman's answered Milwaukee's "celery" with it.
  'chinese celery',
  // Fruit and nut butters, and margarine that says so: apple butter is not butter.
  'apple butter', 'pumpkin butter', 'shea butter', 'cocoa butter', 'not butter',
  // Nut and seed butters. A plant base is no longer a penalty for a vegan search, so "vegan butter"
  // needs these said outright (the Thanksgiving food styles run).
  'almond butter', 'cashew butter', 'coconut butter', 'sunflower butter', 'seed butter', 'cookie butter', 'fig butter',
  // A chuck cross rib roast is shoulder, not the rib: Albertsons' "Boneless Choice Beef Chuck Cross Rib
  // Roast" was El Paso's prime rib (the Thanksgiving food styles run).
  'cross rib'];
// Sauces named for another base, when the search is for cranberry sauce: Stonewall Kitchen's
// "Horseradish Sauce, Cranberry" (7 stores in 16 ZIPs), Bell-View's "Cranberry Horseradish Sauce",
// B.Bob's "Cranberry Chipotle Sauce", Mott's "Apple Sauce, Cranberry Raspberry" and Ocean Spray's
// "Cranberry Orange Fruit Dipping Sauce" all scored as "cranberry sauce" (every cached answer
// re-scored, 20 Nov 2026). Only then: under any sauce search they refused Trader Joe's "Habanero Hot
// Sauce" for "habanero sauce" and every dipping sauce for its own flavour (the review of this change).
const CRANBERRY_SAUCE_OTHER_BASES = ['horseradish sauce', 'chipotle sauce', 'dipping sauce', 'apple sauce', 'barbecue sauce', 'bbq sauce', 'hot sauce'];
// Tokenised with the matcher's own tokens() ("tortillas" stays "tortillas"), on first use: tokens()
// depends on constants declared further down this file.
let compounds = null;
const SOUR_CREAM_ONION_RE = /\bsour cream (?:and |& ?|n )?onions?\b/;
const compoundTokens = () => (compounds ||= { head: HEAD_COMPOUNDS.map((p) => tokens(p)), modifier: MODIFIER_COMPOUNDS.map((p) => tokens(p)), cranberrySauce: CRANBERRY_SAUCE_OTHER_BASES.map((p) => tokens(p)) });
// Plural-blind: singular() keeps "tortillas" and "peas" (their -as ending), so compare stems.
// endsWith/slice, not replace(/s$/): tokens hold no newline, so the two agree, and this runs for
// every compound phrase against every product (a third of relevance()'s time with the regex).
const stemS = (w) => (w.endsWith('s') ? w.slice(0, -1) : w);
function hasPhrase(words, phrase) {
  const n = phrase.length;
  if (!n) return true;
  if (n > words.length) return false;
  const first = stemS(phrase[0]);
  outer: for (let i = 0; i + n <= words.length; i++) {
    if (stemS(words[i]) !== first) continue;
    for (let j = 1; j < n; j++) if (stemS(words[i + j]) !== stemS(phrase[j])) continue outer;
    return true;
  }
  return false;
}

// Canned and dried forms of vegetables and meats are different products from the fresh ones:
// "Del Monte Asparagus Spears Canned", "Libby's Corned Beef Canned". Frozen is not in this list:
// frozen green beans answer "green beans" (the Thanksgiving run), frozen wings answer "wings".
// Cuts of a bird or animal. A search naming one cut is not answered by another, whatever the aisle:
// Walmart files "Great Value Chicken Drumsticks" under Chicken Wings, and that category made it
// Birmingham's best chicken wings (the state x holiday audit).
const CUTS = new Set(['wing', 'drumstick', 'thigh', 'breast', 'leg', 'tenderloin', 'tender', 'gizzard', 'liver', 'neck', 'quarter', 'drumette']);
// Heads of fresh-produce searches (fruit is FRESH_FRUIT_RE), and the produce words that make a mix. Not
// words that also name a variety of something else: cherry/grape/pear tomatoes, orange/banana peppers.
const PRODUCE_HEAD_RE = /^(?:asparagus|carrot|celery|onion|cabbage|potato|cilantro|parsley|basil|choy|broccoli|spinach|kale|lettuce|mushroom|pepper|cucumber|zucchini|garlic|ginger|scallion|avocado)$/;
// "Prepared Potatoes" held H Mart's "HAITAI Baked Sweet Potato" 5 ct (the Newark rerun); prepared produce
// (cut celery, diced onions) is still the produce.
const PREPARED_AISLE_RE = /\b(?:meals?|entrees?|dinners?|desserts?|bakery|pastr(?:y|ies)|dumplings?|snacks?|soups?|sides|prepared (?!produce|vegetables?|veggies|fruits?))\b/;
// An aisle that names cheese itself ("Snack Cheese", "Cheese & Crackers") holds cheese; "Cheese Crisps" and
// "Boxed Macaroni and Cheese" do not.
const CHEESE_AISLE_RE = /(?<!\bmacaroni and )(?<!\bmac and )\bcheeses?\b(?! (?:crisps?|flavou?red|puffs?|crackers?|popcorn)\b)/;
const CHEESE_DISH_AISLE_RE = /\b(?:snacks?|chips?|crisps?|crackers?|croutons?|biscuits?|popcorn|puffs?|breads?|toast|bakery|bagels?|pizzas?|macaroni|noodles?|soups?|sandwich(?:es)?|sausages?|meals?|entrees?|dinners?|mozzarella sticks)\b/;
const cheeseDishAisle = (cat) => CHEESE_DISH_AISLE_RE.test(cat) && !CHEESE_AISLE_RE.test(cat);
// Shallots: Albertsons' and Vons' "Onions Shallots" answered Las Vegas's onions (the Thanksgiving core list).
const PRODUCE_WORD_RE = /^(?:shallot|leek|onion|tomato|tomatoe|jalapeno|pepper|garlic|carrot|celery|potato|lime|lemon|apple|banana|strawberry|blueberry|mango|pineapple|cucumber|spinach|kale|cilantro|parsley|basil|mushroom|corn|pea|bean|avocado)$/;
// A pizza is named for its toppings and its crust, and is a frozen meal: "Red Baron Four Cheese Pizza" and
// "Jack's Original Thin Crust Sausage Pizza" scored 0.35 to 0.40 and Erewhon's cheapest, "Against The Grain ... Nut
// Free", 0.33 (the Big Game list, 29 Dec 2026). Only where the pizza is what is searched for (a "pizza crust" is not
// a cheese pizza), and only where the store files the product as one: "Pizza Cheese" (Shredded Cheese) and a
// "Sausage Pizza Topping" are not pizzas. With no aisle named, not where the word comes straight after "pizza".
const PIZZA_WORDS = ['cheese', 'sausage', 'beef', 'chicken', 'bacon', 'ham', 'taco', 'stuffed', 'smoked', 'bread', 'meal', 'dinner', 'entree',
  'sauce', 'pesto', 'cracker', 'pork', 'potato', 'honey', 'mini', 'grain', 'ricotta', 'goat', 'spread', 'seasoned', 'nut', 'vodka'];
const PIZZA_FOR_RE = new RegExp(`\\bpizzas? (?:${PIZZA_WORDS.join('|')})\\b`, 'i');
const filedAsPizza = (p) => (p.category ? /\bpizzas?\b/.test(normalize(p.category)) : !PIZZA_FOR_RE.test(p.name || ''));
// What is made with or like a pizza and is not one: Cermak's "Tiseo's Frozen Pizza Dough" was Chicago's best frozen
// pizza and Annie's Pizza Poppers PCC's (the Big Game list, 29 Dec 2026). Not a crust by its name: DiGiorno's catalogue
// name is "Pepperoni Pizza - Crispy Pan Pizza Crust". The aisle says it for crusts.
const NOT_A_PIZZA_RE = /\bpizzas? (?:dough|sauce|rolls?|bites?|bagels?|puffs?|poppers?|snacks?|logs?|pockets?|sticks?|cupcakes?|kits?|toppings?|seasoning|flavou?r(?:ed)?)\b|\b(?:hot pockets?|lunchables?|calzones?|stromboli|empanad(?:a|illa)s?|bagel bites|mini bagels?)\b/;
const NOT_A_PIZZA_AISLE_RE = /\b(?:doughs?|crusts?|flours?|snacks?|snack packs|pockets|sandwiches|sauces?|chips|garlic bread|breadsticks|rolls)\b/;
// A cola or a "Fruit Flavored Soda" is a soda whether or not its name says so (ALDI's "Summit Cola", Pepsi, Publix
// Cola), where the store files it as one. Not baking soda or club soda, and not "Sodas & Mixers", which mixes them.
const SODA_WORDS = ['cream', 'drop', 'twist', 'drink']; // "Virgil's Cream Soda", "Big K Soda, Citrus Drop", "Sprite Soda Soft Drink"
const SODA_AISLE_RE = /(?<!\b(?:baking|club) )\b(?:colas?|sodas?)$/;
// Fermented or pickled cabbage is not a cabbage: Whole Foods' "Organic Red Beet & Cabbage Kraut", 18 oz, was its
// only cabbage in Dallas, and a store that names an aisle files it under Sauerkraut, Kimchi or Pickled Vegetables
// (the New Year's list, 29 Dec 2026).
const FERMENTED_RE = /\b(?:kraut|sauerkraut|kimchi|pickled)\b/;
// ...and the searches that ask for the jar: "cocktail onions" had one store left of five, "sushi ginger" none (the last review).
const FERMENTED_SEARCH_RE = /\b(?:kraut|sauerkraut|kimchi|pickled|preserved|sour|cocktail|sushi|gari)\b/;
const FRESH_VEG_MEAT_RE = /^(?:asparagus|carrot|celery|onion|cabbage|potato|cilantro|choy|broccoli|spinach|kale|lettuce|mushroom|pepper|cucumber|zucchini|beef|brisket|ham|chicken|pork|lamb|turkey|steak)$/;
const SHELF_FORM_RE = /\b(?:canned|dehydrated|freeze[- ]?dried)\b/;

// Qualifiers that are just variants (never penalized).
const SOFT = new Set(['organic', 'lactose', 'free', 'ultra', 'filtered', 'reduced', 'fat', 'low', 'whole', 'skim', 'natural', 'grass', 'fed', 'pasture', 'raised', 'cage', 'large', 'medium', 'small', 'extra', 'jumbo', 'grade', 'fresh', 'boneless', 'skinless', 'lean', 'ground', 'bonein', 'skinon']);

// normalize() and tokens() are pure and called with the same few strings over and over: relevance()
// normalises the query about forty times per product, and a comparison scores every product of
// every store twice (bestPerStore, then excludedCheaper), again each time a store's answer streams
// in. Memoised, bounded: cleared whole when full, so memory stays flat on a long-lived server.
const MEMO_MAX = 50000;
const normMemo = new Map();
const tokMemo = new Map();

export function normalize(s) {
  const key = String(s || '');
  let out = normMemo.get(key);
  if (out === undefined) {
    if (normMemo.size >= MEMO_MAX) normMemo.clear();
    out = normalizeUncached(key);
    normMemo.set(key, out);
  }
  return out;
}

function normalizeUncached(s) {
  return s
    .toLowerCase()
    .normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .replace(/[\u00ae\u2122\u00a9]/g, ' ')
    .replace(/&/g, ' and ')
    .replace(/(\d)\s*%/g, '$1%')
    .replace(/[^a-z0-9%.\s-]/g, ' ')
    .replace(/(?<![a-z0-9])-|-(?![a-z0-9])/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Nouns that already end in -ie, so their plural -ies is just an added s.
 *
 * English cannot decide this from the letters: "anchovies" -> "anchovy" but "brownies" ->
 * "brownie", and the two words rhyme. The -ies -> -y rule was turning "cookies" into "cooky", a
 * token that appears in neither TRAPS nor FLAVOR, so every cookie product in the catalog escaped
 * the penalty its singular form receives. That is how a 13 oz box of "Benton's Pecan Shortbread
 * Cookies" became ALDI's cheapest pecans at $2.77/lb in all four ZIPs, against real chopped pecans
 * at $7.18/lb in the same response, and how "Oatmeal Cranberry Cookies" became the cheapest fresh
 * cranberries. Only food words are listed: the point is to make TRAPS and FLAVOR fire, and a
 * mis-stemmed word that is in neither set costs nothing.
 */
const IE_PLURALS = new Set(['cookies', 'brownies', 'smoothies', 'veggies', 'hoagies']);
// An -as ending stays (below), but the aisle every store files a pizza under is "Frozen Pizzas": kept whole, it
// said nothing for "pizza", so a pizza whose own name leaves out "frozen" scored 0.44 for "frozen pizza" and ALDI,
// Costco and Stew Leonard's had none (the Big Game list, 29 Dec 2026). Only pizzas: "tortillas" and "peas" have
// entries of their own in the lists here, and "Sodas & Mixers" (Trader Joe's) holds lemonade and coconut water.
const AS_PLURALS = new Set(['pizzas']);

export function singular(w) {
  if (w.length <= 3 || /\d/.test(w)) return w;
  if (AS_PLURALS.has(w)) return w.slice(0, -1);
  if (/(ss|us|is|as)$/.test(w)) return w;
  if (IE_PLURALS.has(w)) return w.slice(0, -1);
  if (w.endsWith('ies') && w.length > 4) return w.slice(0, -3) + 'y';
  if (/(oes)$/.test(w)) return w.slice(0, -2);
  if (/(ches|shes|xes|zes|sses)$/.test(w)) return w.slice(0, -2);
  // "preserves" became "preserf" and missed the trap: Trader Joe's jam was its strawberries in all six metros.
  if (w.endsWith('ves') && w.length > 5 && w !== 'preserves') return w.slice(0, -3) + 'f';
  if (w.endsWith('s')) return w.slice(0, -1);
  return w;
}

export function tokens(s) {
  const key = String(s || '');
  let out = tokMemo.get(key);
  if (out === undefined) {
    if (tokMemo.size >= MEMO_MAX) tokMemo.clear();
    out = tokensUncached(key);
    tokMemo.set(key, out);
  }
  // A copy: callers extend the array they get (productTokens adds implied words).
  return out.slice();
}

function tokensUncached(s) {
  const out = [];
  const text = PHRASES.reduce((t, [re, to]) => t.replace(re, to), normalize(s));
  for (const raw of text.split(' ')) {
    if (!raw) continue;
    if (SYNONYMS[raw]) { out.push(...SYNONYMS[raw]); continue; }
    for (const part of raw.split('-')) if (part) out.push(singular(part.replace(/\.$/, '')));
  }
  return out;
}

// Product words that imply another word ("ground chuck" is ground beef).
const IMPLIES = { __proto__: null, champagne: ['sparkling', 'wine'], prosecco: ['sparkling', 'wine'], cava: ['sparkling', 'wine'], frank: 'dog', chuck: 'beef', sirloin: 'beef', brisket: 'beef', ribeye: ['beef', 'rib'], kcup: 'coffee', 'k-cup': 'coffee', espresso: 'coffee', cage: 'egg', clementine: 'mandarin', cutie: 'mandarin', tp: 'toilet',
  // Satsumas and tangerines are mandarins, and the trade counts them together: a bare "Satsuma" scored 0.00 for
  // "mandarins" (the Lunar New Year run, 29 Dec 2026).
  satsuma: 'mandarin', tangerine: 'mandarin',
  // Stuffing is sold as a mix whether or not the bag says so (Pepperidge Farm's "Herb Seasoned Classic
  // Stuffing"), and a pie shell is a pie crust (Marie Callender's "Deep Dish Pie Shells", and the Thanksgiving
  // food styles run's "Wholly Gluten Free Pie Shells"). Thanksgiving.
  stuffing: 'mix', shell: 'crust' };

function productTokens(s) {
  const t = tokens(s);
  for (const w of [...t]) if (IMPLIES[w]) t.push(...[].concat(IMPLIES[w]));
  return t;
}

// Plurals as typed: singular() keeps an -as word, and names say "Salsa", "Cola", "Tea". On the search's side only: on
// the product's, "Sodas & Mixers" (Trader Joe's) is a mixed aisle.
const AS_PLURAL_QUERIES = new Set(['sodas', 'colas', 'salsas', 'teas', 'pastas', 'granolas', 'lasagnas']);
export function queryTokens(q) {
  const all = tokens(q).map((w) => (AS_PLURAL_QUERIES.has(w) ? w.slice(0, -1) : w));
  const t = all.filter((w) => !STOP.has(w));
  return t.length ? t : all;
}

/**
 * Score how well a product matches a query, 0..1.
 * product: { name, brand, category, rank, total }
 * opts: { include:[], exclude:[] }
 */
// Imitation markers: a product that says it merely tastes like the thing is not the thing.
// Flavoured waters named after the drink they taste of. Whole Foods' "Spiced Cider Sparkling Water"
// was Chicago's best price for sparkling cider in the Christmas run, "63% less" than real cider.
// Whole-name, because 'water' alone is not a trap: Carr's Table Water Crackers are crackers.
// Baby FOOD, found by what it is rather than by the word 'baby'. 'baby' was a trap, so Baby Spinach,
// Baby Carrots, Baby Gold Potatoes and Baby Swiss all scored 0.37 against their own names and were
// hidden (the St. Patrick's run: a bag of baby carrots never answered "carrots").
const BABY_PRODUCT_RE = /\bbaby (?:foods?|formula|wipes?|puree|cereal|shampoo|lotion|wash|oil|powder|snacks?|puffs|teethers?|yogurt melts)\b|\bgerber\b|\bbeech-?nut\b|\bstage [1-4]\b|\bfor babies\b/i;
const WANTS_BABY_RE = /\bbaby (?:food|formula|cereal|wipes?)\b|\bformula\b|\bgerber\b|\bbeech-?nut\b|\binfant\b|\btoddler\b/i;

// Fresh fruit bought loose, for the processed-category rule in relevance(). Not vegetables: frozen
// green beans are a fair answer to "green beans" (the Thanksgiving run), frozen banana slices are not.
const FRESH_FRUIT_RE = /\b(?:mandarins?|clementines?|tangerines?|bananas?|plantains?|apples?|oranges?|lemons?|limes?|grapefruits?|avocados?|mangos?|mangoes|pears?|peach(?:es)?|nectarines?|plums?|kiwis?|grapes?|strawberr(?:y|ies)|blueberr(?:y|ies)|raspberr(?:y|ies)|blackberr(?:y|ies)|cherr(?:y|ies)|pineapples?|melons?|watermelons?|cantaloupes?|tomato(?:es)?)\b/;
// "Whole tomatoes" and "ground tomatoes" are cans, though SOFT holds both words.
const bareFruit = (qt) => qt.filter((w) => FRESH_FRUIT_RE.test(w)).length === 1 && qt.every((w) => FRESH_FRUIT_RE.test(w) || (SOFT.has(w) && w !== 'whole' && w !== 'ground'));
const BERRY_RE = /^(?:straw|blue|rasp|black)berry$/;
// A pound the store files with the fresh ones stays, whatever its name: Instacart's own address for that pound is "whole-strawberries-1-lb".
const frozenBerryName = (head, name, p) => {
  const big = p.dim === 'weight' && p.base >= 32;
  return BERRY_RE.test(head) && ((/\bwhole (?:unsweetened )?(?:[a-z]+ )?[a-z]+berries\b/.test(name) && (!p.category || big)) || (/\bsliced\b/.test(name) && !p.category && big));
};
const MIXED_FRUIT_AISLE_RE = /\bmixed fruits?\b/;
// ...and the foods that take a fruit's name in a store that names no aisle (Whole Foods' "Strawberry Soft Licorice").
const FRUIT_IN_JUICE_RE = /\blicorice\b|\bshortcake\b|\bkombucha\b|\bsodas?\b|\bin (?:[a-z0-9%]+ ){0,5}juice\b|\bbeverage\b/;
// What a can or jar is packed in, however long the label's phrase: "in 100% Pineapple Juice", "in Extra Virgin Olive Oil".
const PACKED_IN = new Set(['juice', 'syrup', 'water', 'oil', 'brine']);
// ...and what it is packed in is not the product: "Dole Pineapple Chunks in 100% Pineapple Juice" answered "pineapple
// juice", Hunt's tomatoes in tomato juice "tomato juice" and chipotle peppers in adobo sauce "adobo sauce" (0.92 each,
// 29 Dec 2026). "Made in Italy Tomato Sauce" is a sauce.
const PACKING_HEADS = new Set(['juice', 'sauce', 'syrup', 'gravy', 'broth', 'brine', 'marinade']);
const packedIn = (qNorm, name) => {
  const at = name.lastIndexOf(` ${qNorm}`);
  if (at < 0) return false;
  const m = /^(.*?\S) in(?: [a-z0-9%&]+){0,4}$/.exec(name.slice(0, at));
  return !!m && !/(?:^|\s)(?:made|crafted|grown|brewed|bottled|based|born)$/.test(m[1]);
};
// The forms a can holds, for a search that says "canned".
const CAN_FORM_RE = /^(?:in |canned|diced|crushed|stewed|puree)/;
// Supplements named after a food: Natural Grocers' "NaturesPlus Apple Pectin 500 mg Tablets",
// 180 count, was Dallas's best "apples" at an estimated $0.30/lb (the nationwide audit).
// A dose alone is not enough: "Lactaid Milk with Vitamin D 400 IU" and "Eggland's Best, 125 mg
// Omega-3" are groceries. The pill's own form word is.
const SUPPLEMENT_RE = /\b(?:tablets?|caplets?|softgels?|vegcaps?|veggie caps|lozenges?|chewables?)\b/i;
const WANTS_SUPPLEMENT_RE = /\b(?:tablets?|caplets?|capsules?|softgels?|supplements?|vitamins?|pectin|lozenges?|chewable|mg|mcg)\b/i;
const PROCESSED_FORM_RE = /\bin (?:light |heavy )?(?:syrup|juice)\b|\b(?:canned|diced|crushed|stewed|sun[- ]?dried|freeze[- ]?dried|dried|dehydrated|pureed?|frozen)\b/;
const LUNCH_NAME_RE = /\b(?:deli|sliced|lunchmeat|lunch meat|cold cuts?)\b/;
const LUNCH_CAT_RE = /\b(?:deli|lunch ?meats?|lunchmeat|cold cuts?)\b/;
const NON_FOOD_CATEGORY_RE = /\b(?:supplements?|vitamins?|cough|cold and flu|pain relief|first aid|toothpicks?|party (?:supplies|decorations)|decorations?|decor|gift bags?|crafts?|disposable|cutlery|utensils?|tableware|paper (?:goods|products)|napkins?|herbal tea|pet (?:food|treats|supplies)|dog|cat|cooking bags?|oven bags?)\b/;
// "pumpkin" on its own is a pumpkin to carve. Mini and ornamental pumpkins are table decorations at
// a dollar or two, and priced per pumpkin they beat every carving pumpkin: Trader Joe's "Lil' Tiger
// Stripe Pumpkin" was the best pumpkin in four states, Rouses' "Licensed LSU Tigers Pumpkin" (8 ct)
// in New Orleans (the Halloween run). Asking for them finds them. The rerun (21 Oct) added Fresh
// Thyme's "Tiger Striped Pumpkin", the same one without the "Lil'". These ARE produce, filed under
// Pumpkin, so the whole-pumpkin rule below cannot tell them apart: this one is about size.
const DECORATIVE_PUMPKIN_RE = /\b(?:mini|miniature|ornamental|decorative|decor|jack be little|wee b(?:ee)? little|tigers?|licensed)\b/;
// ...and it is a pumpkin, not a thing shaped like one. Each round added the last round's impostors
// to a blocklist (pails, buckets, Walmart's "Poppin Pumpkin Snaps"), and the third (24 Oct) found a
// new set: ALDI's "Kirkton House Pumpkins Vinyl Tablecloth" was Phoenix's cheapest pumpkin, Fry's
// "Klein International Glow Fun Pumpkin Eye Mask" and ALDI's "The Halloween Collection Pumpkin Ice
// Mold" were the best pumpkin in Phoenix and Minneapolis. So a pumpkin search asks for evidence of a
// whole pumpkin: sold by the pound, filed in a produce aisle, weighing pounds, or named as one.
//
// Named as one does not mean "ends in Pumpkin". The first version of this rule read word order, and
// the live rerun on it (26 Oct) found ALDI's "Kirkton House Fall Napkins, Pumpkin" as the best
// pumpkin in nine states and Martin's "BGL Pumpkin RSN" (a pumpkin raisin bagel) in Baltimore, while
// Vallarta's "Pumpkin, Casper" failed. A whole-pumpkin name is made only of pumpkin words (sizes,
// colours, counts, "pie", "sugar", "carving", a variety), or carries a mark that only a whole pumpkin
// has: "Jack-O-Lantern", "Heirloom", "Carving", a variety name ("Rent's Due Ranch Local Organic
// |Jack-O-Lantern Pumpkins"). An aisle that is party goods, paper goods or a bakery is evidence
// against, whatever the name says.
const PRODUCE_CATEGORY_RE = /\b(?:produce|vegetables?|veggies|fruits?|pumpkins?|squash|gourds?)\b/;
const NOT_PRODUCE_CATEGORY_RE = /\b(?:party|paper|napkins?|tableware|disposables?|bakery|breads?|baked|pastr(?:y|ies)|bagels?|donuts?|muffins?|decor|decorations?|crafts?|candy|snacks?|beer|wine|spirits|coffee|beverages?|home|kitchen|frozen|canned)\b/;
const PRODUCE_AISLE_RE = /\b(?:produce|vegetables?|veggies)\b/;
const PUMPKIN_VARIETIES = ['casper', 'sparkler', 'cinderella', 'fairytale', 'jarrahdale', 'howden', 'lumina', 'knucklehead', 'lolita', 'connecticut', 'galeux', 'eysines', 'porcelain', 'warty', 'goblin', 'kabocha', 'cushaw', 'rouge', 'vif', 'etampes', 'musque', 'provence', 'valenciano', 'peanut'];
const PUMPKIN_MARKS = new Set(['lantern', 'heirloom', 'carving', ...PUMPKIN_VARIETIES]);
const PUMPKIN_WORDS = new Set(['pumpkin', 'pie', 'sugar', 'jack', 'o', 'each', 'ea', 'ct', 'count', 'lb', 'pound', 'oz', 'size', 'assorted', 'color', 'colour', 'variety', 'large', 'medium', 'small', 'jumbo', 'extra', 'giant', 'big', 'max', 'field', 'orange', 'white', 'green', 'red', 'blue', 'gray', 'grey', 'tan', 'bin', 'weight', 'between', 'approx', 'approximately', 'avg', 'average', 'organic', 'fresh', 'local', 'locally', 'grown', 'regular', 'whole', 'halloween', 'fall', 'autumn', 'harvest', 'per', 'x', 'to', 'and', 'or',
  // Small and ornamental pumpkins are still pumpkins; DECORATIVE_PUMPKIN_RE keeps them out of a bare search.
  'mini', 'miniature', 'wee', 'b', 'bee', 'little', 'lil', 'ornamental', 'baby', 'boo', 'tiger', 'stripe', 'striped', ...PUMPKIN_MARKS]);
const WHOLE_PUMPKIN_MIN_OZ = 32;
function wholePumpkinName(words) {
  if (!words.includes('pumpkin')) return false;
  if (words.some((w) => PUMPKIN_MARKS.has(w))) return true;
  return words.every((w) => PUMPKIN_WORDS.has(w) || /^\d+(?:\.\d+)?(?:lb|oz|ct)?$/.test(w));
}
function wholePumpkin(product, words) {
  const cat = normalize(product.category || '');
  if (NOT_PRODUCE_CATEGORY_RE.test(cat) && !PRODUCE_AISLE_RE.test(cat)) return false;
  if (product.soldBy === 'lb') return true;
  if (PRODUCE_CATEGORY_RE.test(cat)) return true;
  if (product.dim === 'weight' && product.base >= WHOLE_PUMPKIN_MIN_OZ) return true;
  return wholePumpkinName(words);
}
// A whole pumpkin weighs pounds. A pumpkin sold by the piece with a net weight under 2 lb is a can or
// a pouch: Walmart's "Great Value Pumpkin", 15 oz, was Philadelphia's best pumpkin (the rerun), and
// nothing in its name says it is puree.
const CANNED_PUMPKIN_MAX_OZ = 32;
// The form words of a pumpkin search that asks for the can: "canned pumpkin", "pumpkin puree" (puree
// reads as 'pure'). Neither is a pumpkin to carve, so the whole-pumpkin rules above stay out of it,
// and a can answers both whatever its label says: Libby's "100% Pure Pumpkin" scored 0.06 against
// "canned pumpkin", every can did, and Walmart's "Great Value Pumpkin" (15 oz) missed "pumpkin
// puree" (the Thanksgiving core list, 3 Nov).
const PUMPKIN_CAN_WORDS = ['canned', 'pure'];
// The kinds of bean a name can put before "bean", and the names that are the same bean as a kind.
const BEAN_KINDS = new Set(['green', 'lima', 'mung', 'black', 'kidney', 'pinto', 'fava', 'navy', 'garbanzo', 'cannellini', 'butter',
  'baked', 'refried', 'jelly', 'coffee', 'vanilla', 'wax', 'soy', 'adzuki', 'azuki', 'red', 'white', 'northern', 'pink', 'mayocoba',
  'cranberry', 'broad', 'string', 'snap', 'romano', 'runner', 'yellow', 'chili']);
const SAME_BEAN = { green: new Set(['string', 'snap', 'romano', 'runner']) };
// What a vegetable blend is made of. Not "vegetable" (catalogue names end "..., Canned Vegetables"),
// nor onion, shallot or mushroom, which season a side ("Southern Style Green Beans with Garlic, Onion").
// The tokens keep "peas" as it is (the -as rule), so both spellings.
const BLEND_VEGETABLE_RE = /^(?:carrot|corn|peas?|potato|parsnip|cauliflower|broccoli|squash|zucchini|tomato|tomatoe)$/;
// "cranberry sauce", "whole berry cranberry sauce", "jellied cranberry sauce".
const cranberrySauceQuery = (qt) => qt[qt.length - 1] === 'sauce' && qt.some((q) => /^cranberr/.test(q));
// ...but a small pumpkin-something that is another food is not the can: Zachary's "Mello Creme
// Pumpkins" (Gummy Candies) was Weis's canned pumpkin in two ZIPs, a Table Talk "Pie, Pumpkin" C-Town's
// and Save-A-Lot's, Jinga and Ottogi "Pumpkin Porridge" and "99 Pumpkin Energy Sticks" H Mart's and 99
// Ranch's, and pumpkin paint, baby puree, yoghurt, kernels and cheesecake scored the same way (every
// cached answer re-scored, 20 Nov 2026). The name says so, or the aisle; an aisle may say "Pie
// Filling" (where the cans are), not "Pumpkin Pie" (where the pies are). A pie pumpkin is the variety,
// and Festal's "Golden Pie Pumpkin" in Pie Fillings is a can of it; a bakery's "Pie, Pumpkin" has the
// comma, and its aisle is the pies'.
const PIE_WORD_RE = /\bpies?\b/;
const PIE_PUMPKIN_CAN_RE = /\bpie pumpkin\b/i;
const CAN_AISLE_RE = /\b(?:fillings?|canned|cans?|baking)\b/;
const NOT_A_PUMPKIN_CAN_NAME_RE = /\b(?:candy|candies|gumm(?:y|ies)|creme|porridge|croquettes?|dumplings?|mochi|rice cakes?|noodles?|jams?|spreads?|honey|sauces?|lentils?|oats?|oatmeal|yog(?:h)?urts?|cheesecakes?|seeds?|kernels?|paint|acrylic|crafters?|sticks?|snacks?|bites?|breads?|muffins?|spice|latte|coffee|butter|ravioli|pasta|bars?|cookies?|granola|cereal|puffs?|chips?|crackers?|treats?|dogs?|cats?|baby|toddler|pouch(?:es)?|smoothies?|kefir|ice cream|soup|bisque|cakes?|donuts?|pancakes?|waffles?|beer|ale)\b/;
const NOT_A_PUMPKIN_CAN_AISLE_RE = /\b(?:candy|candies|gumm(?:y|ies)|oats?|oatmeal|cereal|paint|crafts?|snacks?|bites?|yog(?:h)?urts?|cheesecakes?|bakery|desserts?|pies?(?! filling)|baby|seeds?|nuts?|spices?|coffee|beverages?)\b/;
function cannedPumpkin(product, nameTok, catTok) {
  if (product.soldBy === 'lb') return false;
  const nameN = normalize(product.name || '');
  const aisleN = normalize(product.category || '');
  if (NOT_A_PUMPKIN_CAN_NAME_RE.test(nameN) || NOT_A_PUMPKIN_CAN_AISLE_RE.test(aisleN)) return false;
  if (PIE_WORD_RE.test(nameN) && !(PIE_PUMPKIN_CAN_RE.test(product.name || '') && CAN_AISLE_RE.test(aisleN))) return false;
  if (['canned', 'can', 'pure'].some((w) => nameTok.has(w)) || catTok.has('canned')) return true;
  return product.dim === 'weight' && product.base > 0 && product.base < CANNED_PUMPKIN_MAX_OZ;
}
// A turkey search names the part it wants, and "turkey" with none named is the bird. Ground turkey,
// a wing, deli slices, bacon and a pack of necks are other purchases at other prices per pound, and
// in Newark they answered "turkey" (Walmart's ground turkey, Food Bazaar's "TURKEY WING CUT UP"),
// "frozen turkey" (ALDI's "Kirkwood Ground Turkey") and "fresh turkey" (Food Bazaar's "Turkey
// Neck"), and deli turkey answered "turkey breast" (ACME's "Herb Roasted Turkey Breast" in Deli
// Turkey), as did 6 oz packs of "Organic Oven Roasted Turkey Breast" in Charlotte (Trader Joe's,
// Whole Foods), and Whole Foods' deli by the pound, which has no aisle: "No Salt Turkey" ($13.99/lb)
// was Salt Lake City's only "turkey", "Peppered Turkey" and "In House Herb Turkey Breast" answered in
// Portland. The Thanksgiving core list, 3 Nov. Read before any "with ..." tail, so a bird "with Neck
// and Giblets" is still a bird; a deli aisle counts as the word.
const TURKEY_PART_RE = /\b(?:ground|breasts?|tenderloins?|cutlets?|deli|sliced|lunch ?meat|lunchmeat|bacon|sausages?|kielbasa|burgers?|patt(?:y|ies)|meatballs?|legs?|drumsticks?|wings?|thighs?|necks?|gizzards?|giblets?|franks?|hot ?dogs?|pastrami|salami|pepperoni|ham|bologna|jerky|sticks?|strips?|chili|tails?|backs?|links?|pot pies?|shaved|(?:ultra )?thin|oven roasted|peppered|no salt|in house|herb|mesquite|cajun)\b/g;
const turkeyPartStem = (w) => w.replace(/ /g, '').replace(/(?:ies|s)$/, (m) => (m === 'ies' ? 'y' : ''));
function otherTurkeyPart(query, nameNorm, category) {
  const want = new Set((normalize(query).match(TURKEY_PART_RE) || []).map(turkeyPartStem));
  const parts = (nameNorm.replace(/\bwith\b.*$/, '').match(TURKEY_PART_RE) || []).map(turkeyPartStem);
  if (LUNCH_CAT_RE.test(normalize(category || ''))) parts.push('deli');
  // The aisle names the part when the name does not: Piggly Wiggly's "Butterball Natural Roast Gold
  // Turkey", $6.49/lb in Turkey Breast, answered "fresh turkey" in Milwaukee. Not an aisle that also
  // holds whole birds ("Whole Turkeys & Breasts").
  if (!/\bwhole\b/.test(normalize(category || ''))) parts.push(...(normalize(category || '').match(TURKEY_PART_RE) || []).map(turkeyPartStem));
  // Deli turkey is mostly sliced breast: "turkey lunch meat" is answered by "Turkey Breast Lunch Meat".
  const deli = ['deli', 'sliced', 'lunchmeat', 'shaved', 'thin', 'ultrathin', 'ovenroasted', 'peppered', 'nosalt', 'inhouse', 'herb', 'mesquite', 'cajun'];
  const deliOk = deli.some((d) => want.has(d)) ? new Set([...deli, 'breast']) : new Set();
  return parts.some((w) => !want.has(w) && !deliOk.has(w));
}
// A cut is not the bird. Costco's "Fresh Hen Turkey" (Foster Farms, a whole bird at $1.23/lb), which
// Instacart files under Turkey Breast, scored 0.88 for "turkey breast" in Phoenix because the aisle
// supplied the word the name lacks (the Thanksgiving core list, 13 Nov 2026); a whole chicken filed
// under Chicken Breast did the same for "chicken breast". When the shopper names a cut, a name that
// says it is the whole bird and never names a cut is another purchase, whatever its aisle.
const POULTRY_CUT_RE = /\b(?:breasts?|tenderloins?|tenders?|cutlets?|thighs?|wings?|drumsticks?|drummies|legs?|necks?|quarters?)\b/;
const WHOLE_BIRD_RE = /\b(?:whole|hens?|toms?|young turkey|fryers?|roasters?|broilers?|rotisserie|birds?)\b/;
function wholeBirdForCut(query, nameNorm) {
  const q = normalize(query);
  return /\b(?:turkey|chicken)\b/.test(q) && POULTRY_CUT_RE.test(q) && WHOLE_BIRD_RE.test(nameNorm) && !POULTRY_CUT_RE.test(nameNorm);
}
const BIRD_SOLD_RE = /\b(?:frozen|fresh|grade a|young|hens?|toms?|\d+ ?(?:to \d+ ?)?(?:lbs?|pounds?)(?: (?:and|&) (?:up|over))?|(?:under|over|less than) \d+ ?(?:lbs?|pounds?))\b/;
function wholeBirdImplied(nameNorm) {
  return /\bturkeys?\b/.test(nameNorm) && BIRD_SOLD_RE.test(nameNorm) && !(nameNorm.match(TURKEY_PART_RE) || []).length && !LUNCH_NAME_RE.test(nameNorm);
}
// "fresh" is a stop word ("fresh milk" is milk), but "fresh turkey" is not a frozen one: Walmart's
// "Shady Brook Farms Frozen Whole Turkey", $0.84/lb, was Newark's best fresh turkey, where a fresh bird
// costs $2-3 (the Thanksgiving core list, 3 Nov).
const FROZEN_RE = /\bfrozen\b/;
// Kroger's "Tender & Juicy" is its frozen bird, whatever the aisle says: "Kroger® Tender & Juicy Premium
// Young Turkey (20-24 lbs)" is filed under Frozen Whole Turkey at Dillons, King Soopers, QFC and Ralphs
// and under plain Whole Turkey at Fred Meyer, where at $0.99/lb, the price of its frozen birds, it was
// the best "fresh turkey" in Seattle, Boise and Portland (Fred Meyer's fresh birds are $1.59/lb; the
// Thanksgiving core list, 22 Nov 2026). Kroger's own line only: Butterball prints the same words on
// fresh birds.
const KROGER_FROZEN_BIRD_RE = /\bkroger\b.*\btender (?:and |n )?juicy\b.*\bturkeys?\b/;
const TURKEY_DISH_AISLE_RE = /\b(?:prepared|sandwich(?:es)?|wraps?|meals?|entrees?|dinners?|salads?|seasonings?|spices?|herbs?)\b/;
// ...nor turnover and empanada discs: Price Rite's "Kikuet Plantillas Turnover Shells" (Frozen Pie
// Crusts) was Providence's best pie crust and the runner-up behind Hartford's "50% less" claim.
const PASTRY_CUP_RE = /\b(?:phyllo|filo|fillo|tart(?:let)?s?|mini|turnovers?|empanadas?|plantillas?|discos?|croustades?|dessert shells?)\b/;
// "Candies" too: Bashas' "Durham-Ellis Pecan Co. Orange Slices" (Gummy Candies) was Phoenix's best
// "pecans" at 0.72, the nut word from the maker's name (the Thanksgiving core list, 13 Nov 2026).
const NUT_DISH_AISLE_RE = /\b(?:cakes?|fruit ?cakes?|bakery|desserts?|pastr(?:y|ies)|pies?|cookies?|biscotti|cand(?:y|ies)|confection(?:s|ery)?|gumm(?:y|ies)|trail mix(?:es)?|granolas?|fish|seafood)\b/;
const IN_SHELL_RE = /\bin[- ]?(?:the )?shells?\b/;
const NUT_HEAD_RE = /^(?:pecan|walnut|almond|cashew|peanut|pistachio|hazelnut|macadamia|nut)$/;
// A baked good or another food made with the nut, by its name when the aisle does not say: Bravo's
// "Lady Linda Pecan Twirls" (6 oz, 99¢) was Queens' best "pecans" and Whole Foods' "Organic Raisin
// Pecan Sliced" (bread) Seattle's (the Thanksgiving core list, 14 Nov 2026).
const NUT_FORM_RE = /\b(?:twirls?|danish|breads?|loaf|loaves|rolls?|buns?|muffins?|scones?|cookies?|sandies|bars?|clusters?|turtles?|brittle|pralines?|pies?|tarts?|cakes?|raisins?|pastr(?:y|ies)|coffee ?cake|granola|crostatas?|divinity|(?:pecan|walnut|almond|cashew|peanut|pistachio|hazelnut|macadamia|nut) delights?|biscotti|fruit ?cakes?|crusted|encrusted|cand(?:y|ies)|nougat)\b/;
const SNACK_NUT_RE = /\b(?:candied|glazed|sweet|spicy|honey|cinnamon|praline|chocolate|maple|caramel|seasoned|toffee|sugared|frosted)\b/;
const PIES_AISLE_RE = /^(?!.*\b(?:crusts?|dough|shells?)\b).*\bpies\b/;
const BAKERY_PIE_NAME_RE = /\bpie,\s*pumpkin\b|\b\d+(?:\.\d+)?\s*(?:in\b|inch(?:es)?\b|")/i;
// A dish named as a flavour. "Pumpkin pie spice" is kept out of "pumpkin pie" by the 'spice' trap;
// the same is true of a caramel apple: Walmart's "Tootsie Pops Assorted Caramel Apple Pops Variety
// Pack", 13.64 oz, was the best caramel apples in Anchorage and Honolulu (the live rerun, 26 Oct).
// When the query is one of these dishes, a name that is a confection, a drink, a scent or a
// cosmetic in its flavour is not the dish. Asking for the form ("caramel apple pops") finds it.
const FLAVOUR_DISH_RE = /\b(?:caramel|candy|candied) apples?\b|\b(?:pumpkin|apple|pecan|sweet potato) pies?\b/;
const FLAVOUR_FORM_RE = /\b(?:pops?|lollipops?|suckers?|hard candy|candies|taffy|chews?|gum|jelly beans?|gumm(?:y|ies)|scented|scents?|fragrance|coffee|creamer|k-?cups?|pods|lip balm|balm|lotion|soap|syrup|soda|latte|tea bags?|flavou?r(?:ed|s)?|variety pack)\b/;
const WATER_DRINK_RE = /\b(?:sparkling|mineral|spring|flavou?red|still|infused) water\b|\bseltzer\b|\bla croix\b/i;
const WANTS_WATER_RE = /\bwater\b|\bseltzer\b|\bla croix\b/i;

// Juice-flavoured drinks. Costco's "Sunny D Citrus Punch" is filed under Orange Juice, and that
// category alone scored it 0.87: it was Minneapolis's best orange juice (the nationwide audit), and
// ALDI names the same bottle "Sunnyd Tangy Original Orange Juice". A punch or a "juice drink" is
// not juice. "From concentrate" IS juice (BENIGN_AFTER); a can of frozen concentrate is not.
const JUICE_IMPOSTOR_RE = /\bpunch\b|\b(?:orange|lemon|lime|cherry|grape|power|gator)ade\b|\bjuice (?:drink|beverage|cocktail blend)s?\b|\bsunny ?d\b|\bhi[- ]?c\b|\bkool[- ]?aid\b|\bcapri ?sun\b|\btampico\b|\bdrink mix\b/i;
const WANTS_JUICE_DRINK_RE = /\bpunch\b|\bdrinks?\b|\bbeverage\b|\bsunny ?d\b|\bhi[- ]?c\b|\bkool[- ]?aid\b|\bcapri ?sun\b|\btampico\b/i;

const IMITATION_RE = /\btastes?\s+like\b|\bimitation\b|\b(?:butter|cheese|milk|meat|crab)[- ]style\b|\balternative to\b|\bsubstitute\b/i;
// ...unless the shopper is looking for the imitation category itself, in which case a name like
// "Tastes Like Butter Margarine" is exactly what they asked for.
const IMITATION_CATEGORY_RE = /\bmargarine|spreads?|substitutes?|alternatives?|non-?dairy|plant[- ]?based|vegan\b/i;

// Dietary claims, as tokens() spells them (see PHRASES). A shopper's diet word is a requirement: the
// Thanksgiving food styles run found "vegan butter" unanswerable because the labels say "Plant
// Butter", "Plant-Based" or "Dairy Free" instead. Each claim is met by the stricter ones: a vegan
// product is vegetarian, a plant-based one is vegan. Dairy-free meets "vegan" only for a dairy food:
// a dairy-free gravy can still be made with turkey stock.
const DIET_MEETS = {
  __proto__: null,
  vegan: ['vegan', 'plant'], plant: ['plant', 'vegan'], dairyfree: ['dairyfree', 'vegan', 'plant'],
  vegetarian: ['vegetarian', 'vegan', 'plant', 'meatless', 'veggie'], meatless: ['meatless', 'vegan', 'plant', 'vegetarian', 'veggie'],
};
// What a vegan roast or butter comes with, said on its label: "Plant Butter with Olive Oil",
// "Plant-Based Roast & Gravy". Forgiven only for a diet search; "Chicken with Rice Soup" is still soup.
const DIET_COMPANIONS = new Set(['oil', 'gravy', 'stuffing']);
const DAIRY_HEADS = new Set(['butter', 'cheese', 'milk', 'cream', 'creamer', 'yogurt', 'topping', 'whip']);
// Vegan makers whose names may not say so: Tofurky's roast is filed under Turkey. MorningStar Farms,
// Boca and Quorn are vegetarian, not always vegan.
const VEGAN_BRAND_RE = /\b(?:tofurky|gardein|beyond meat|impossible foods|field roast|lightlife|daring|miyoko s|violife|daiya|earth balance|follow your heart|so delicious|oatly)\b/;
const VEGETARIAN_BRAND_RE = /\b(?:morningstar farms|boca|quorn)\b/;
const DIET_NAME_RE = /\b(?:vegan|plant|meatless|vegetarian|dairyfree|tofu|seitan|tempeh|veggie (?:burger|roast|sausage|crumbles?))\b/;
// Foods with an animal at their heart. A plain "turkey" or "butter" is not answered by its vegan
// analogue: "Field Roast Celebration Roast Vegan", filed under Turkey, scored 0.88 for "turkey".
const ANIMAL_HEADS = new Set([...DAIRY_HEADS, 'egg', 'turkey', 'ham', 'chicken', 'beef', 'pork', 'sausage', 'bacon', 'roast', 'meat', 'burger', 'steak', 'mayonnaise', 'mayo', 'wing', 'breast', 'nugget', 'frank', 'dog', 'jerky', 'shrimp', 'fish', 'salmon', 'tuna']);
// A canned food says so in its liquid, not always in the word: "Princella Cut Yams in Light Syrup".
// Wild rice is the grain itself (manoomin), not a blend with it: "Great Value Ready-to-Heat 90-Second
// Long Grain & Wild Rice" was the best wild rice in five of seven ZIPs. Asking for the blend finds it.
const WILD_RICE_BLEND_RE = /\b(?:long grain|brown|white|jasmine|basmati|grain)(?: rice)? and wild rice\b|\bwild rice (?:blend|medley|mix|pilaf|soup)\b|\bwild (?:and|blend)\b|\bwith wild rice\b|\bblend\b|\bmedley\b/;
// Hot Tamales are cinnamon candy: Kroger's "HOT TAMALES 4.25OZ TROPICAL HEAT BOX" (Chewy Candy) was
// Atlanta's tamales. Rouses' Delta-style "Old Style Hot Tamales" are tamales, and in a tamale aisle.
const CANDY_AISLE_RE = /\b(?:cand(?:y|ies)|confection(?:s|ery)?|gumm(?:y|ies)|chewy)\b/;
const CANNED_NAME_RE = /\bin (?:light |heavy |extra light )?syrup\b|\bcanned\b/;

// A shrimp cocktail is cooked shrimp with cocktail sauce, and the label says so in words this scorer
// read as another product: 'sauce' and 'ring' names never reached the cut (ALDI's "Cooked Shrimp Ring
// with Cocktail Sauce" scored 0.02, Kroger's "Shrimp Cocktail with Cocktail Sauce" 0.36), so the
// cheapest shrimp cocktail was hidden in five of six metros (the New Year's run, 29 Dec 2026). For
// that search only, the sauce it comes with is dropped from the name, and a ring, or cooked shrimp
// that comes with sauce, is called what it is. Not a jar of sauce, nor a mix with other seafood.
const COMES_WITH_SAUCE_RE = /,?\s*(?:\bwith\b|\band\b|&|\bw\/)\s*(cocktail\s+)?sauce\b.*$/i;
const NOT_A_SHRIMP_COCKTAIL_RE = /\b(?:surimi|krab|crab|lobster|octopus|ceviche|calamari|raw|uncooked|fried|breaded)\b/i;
const shrimpCocktailQuery = (qt) => qt.includes('shrimp') && qt.includes('cocktail') && !qt.includes('sauce');
function shrimpCocktailName(name) {
  const s = String(name || '');
  if (NOT_A_SHRIMP_COCKTAIL_RE.test(s)) return s;
  const m = COMES_WITH_SAUCE_RE.exec(s);
  const own = m ? s.slice(0, m.index) : s;
  if (!/\bshrimps?\b/i.test(own)) return s;
  const served = /\brings?\b/i.test(own) || (!!m && (!!m[1] || /\bcocktail\b/i.test(s) || /\bcooked\b/i.test(own)));
  return served && !/\bcocktail\b/i.test(own) ? `${own} cocktail` : own;
}
// The tomato-and-shrimp drink (Camaronazo) says "Shrimp Cocktail" and is sold by the bottle: it was Los
// Angeles's best "shrimp cocktail", by the gallon, and put every real one out of the comparison.
const SEAFOOD_WORDS = new Set(['shrimp', 'prawn', 'crab', 'lobster', 'oyster', 'clam', 'scallop', 'seafood']);
const DRINK_AISLE_RE = /\b(?:juices?|mixers?|drinks?|beverages?|sodas?)\b/;
// A wine aisle says what its bottles are: "House Wine Rose Bubbles" (Sparkling Rose) and "Scandi Brut"
// (Champagne) name neither word of "sparkling wine". The whole aisle only: not Champagne Glasses.
const SPARKLING_AISLE_RE = /^(?:champagnes?|proseccos?|cavas?|sparkling ros(?:e|es))$/;
// Champagne in the name of something that is not the wine: Mainstays' "Champagne Flute" was Walmart's
// "sparkling wine" in Queens, Tropi-Cola's "Cola Champagne Soda" scored as one at Cermak.
const NOT_CHAMPAGNE_RE = /\bchampagne (?:flutes?|glass(?:es)?(?! (?:wine )?bottles?)|coupes?|soda|cola|vinegar|vinaigrette|truffles?|gumm(?:y|ies))\b|\bcola champagne\b/;
// Wine coolers, bellinis and mimosas are mixed drinks: Matua's kiwi "Cooler" (Wine-Based Cocktails) won
// Seattle's sparkling wine, BJ's "Verdi Raspberry Sparkletini" Queens'.
const WINE_COCKTAIL_RE = /\b(?:bellinis?|mimosas?|sangrias?|spritz(?:er)?s?|coolers?|sparkletinis?|wine based cocktails?)\b/;
// A cheese named only by its variety is still cheese: Whole Foods' "Sharp Cheddar", Fiesta's "SHARP CHEDDAR
// 2LB" and Key Food's "Shredded Mozzarella" scored 0.00 for "cheese", so Fiesta's cheese was Velveeta (the New
// Year's run, 29 Dec 2026). For a cheese search only, when the variety ends the name (after its size) and the
// aisle, if the store names one, is cheese.
const CHEESE_FORM_WORDS = new Set(['shredded', 'shred', 'sliced', 'slice', 'block', 'grated', 'crumbled', 'crumble', 'sharp', 'mild', 'aged', 'white', 'yellow', 'medium', 'smoked']);
/** Cheese and nothing else: "cheese", "sharp cheddar", "shredded pepper jack cheese". */
const cheeseSearch = (qt) => qt.some((w) => w === 'cheese' || CHEESE_VARIETIES.has(w)) && qt.every((w) => w === 'cheese' || CHEESE_VARIETIES.has(w) || SOFT.has(w) || CHEESE_FORM_WORDS.has(w) || (w === 'pepper' && qt.includes('jack')));
const CHEESE_VARIETY_END_RE = /\b(?:cheddar|mozzarella|parmesan|parmigiano(?: reggiano)?|gouda|provolone|muenster|colby(?:[ -]jack)?|swiss|(?:monterey|pepper)[ -]jack|havarti|brie|feta|gruyere|asiago|fontina|manchego|romano|jarlsberg|cotija)(?: (?:fresh|natural|reserve))?(?: (?:fine|regular|thick|thin|cracker) cuts?)?(?: (?:slices?|shreds?|shredded|blocks?|balls?|wheels?|wedges?|crumbles?|sticks?|singles|bars?|logs?|pearls?))?(?: \d+(?:\.\d+)?(?:[ -]?(?:oz|lbs?|ct|count|pk|pack|g|kg))?)*$/;
const CHEESE_AISLE_NAME_RE = /\b(?:cheeses?|cheddar|mozzarella|parmesan|gouda|provolone|muenster|colby|swiss|jack|havarti|brie|feta|gruyere|asiago|romano|dairy|deli)\b/;
const NOT_A_CHEESE_RE = /\b(?:goldfish|booty|smartfood|cheez|puffs?|popcorn|chips?|crackers?(?! (?:cuts?|barrel)\b)|crisps?|curls?|pretzels?|flavou?r(?:ed)?|sauce|dip|soup|bread|bagels?|sausages?|jerky|nuts?|almonds?|cashews?|chard|steaks?|cocoa|chocolate|mushrooms?|salad|pasta|macaroni|shells?|ravioli|pizza|burgers?|sandwich(?:es)?|kits?|mix)\b/;
function cheeseVarietyName(product) {
  const n = normalize(product.name || '');
  if (/\bcheeses?\b/.test(n) || !CHEESE_VARIETY_END_RE.test(n) || NOT_A_CHEESE_RE.test(n)) return product.name;
  const cat = normalize(product.category || '');
  return cat && (!CHEESE_AISLE_NAME_RE.test(cat) || cheeseDishAisle(cat)) ? product.name : `${product.name} cheese`; // Annie's "Shells & White Cheddar" is macaroni
}
const CRACKER_CHEESE_RE = /\bcracker (?:cuts?|barrel)\b/;
const CRACKER_JACK_RE = /\bcracker ?jacks?\b/;
// Fresh mozzarella says so, or says its shape: ALDI's "Happy Farms Mozzarella Cheese Block" and Costco's Galbani answered
// "fresh mozzarella". Two stores have the word in their own name (Fresh Thyme Market, The Fresh Market).
const FRESH_MOZZARELLA_RE = /\b(?:fresh(?! (?:thyme|market)\b)|(?<!\bcheese )balls?|pearls?|perlin[ei]|ciliegin[ei]|bocconcin[io]|ovolin[ei]|burrata|bufala|buffalo|logs?|knots?|braids?|braided|hand ?(?:wrapped|made))\b/;
const DRY_MOZZARELLA_RE = /\b(?:shred(?:s|ded)?|string|low[ -]moist(?:ure)?)\b/;
// Several cheeses in one bag or on one tray: Costco's "Cheddar Jack" and Sam's Club's "3 Cheese Blend" were the best
// "cheddar", and the blend the best "provolone cheese" (the review).
const CHEESE_BLEND_AISLE_RE = /\b(?:cheese blend|party trays?)\b/;
// A search for chocolate itself, plain or by kind. Not "hot", "baking" or "mexican" chocolate, nor any longer search.
const CHOCOLATE_KINDS = new Set(['chocolate', 'dark', 'milk', 'white', 'assorted', 'belgian', 'swiss', 'valentine', 'holiday', 'christmas']);
const chocolateSearch = (qt) => qt[qt.length - 1] === 'chocolate' && qt.every((w) => CHOCOLATE_KINDS.has(w) || SOFT.has(w));
// Chocolate is a flavour in every other aisle: Costco's "Dolce Mia Chocolate Dream Italian Dessert Collection" (Other
// Bakery Desserts), Trader Joe's "Chocolate Brooklyn Babka" (Sweet Stuff) and "Chocolate Mascarpone" (Cream and Creamy
// Cheeses) won five of six metros. A store that names an aisle files chocolate under chocolate or candy.
const CHOCOLATE_AISLE_RE = /\bchocolates?\b(?! (?:chips?|milks?|syrups?|sauces?|spreads?|cakes?|cookies?|puddings?|drinks?|pies?|wines?|pretzels?|crackers?|covered (?:pretzels?|crackers?|cookies?)|ice)\b)|\bcand(?:y|ies)\b|\bconfection(?:s|ery)?\b|\bgifts?\b|\bunclassifiable\b/;
// ...and the names that say it is another food, or for baking, for the stores that name none (Whole Foods) or mix them.
const NOT_CHOCOLATE_NAME_RE = /\b(?:babkas?|brioches?|roscas?|conchas?|mascarpone|halva|tiramisu|mousse|tortes?|gelato|hot chocolate(?! bar)|drinking chocolate|baking|chunks|grahams?)\b/;
const WINE_HEADS = new Set(['wine', 'champagne', 'prosecco', 'cava']);
// A grape's or a colour's aisle holds wine whether or not the label says so: Costco's "Kirkland Signature
// Cabernet Sauvignon, 3 L" and ALDI's "Franzia Crisp White" scored 0.00 for "wine". The whole aisle only. In an aisle shared
// with beer and spirits (Trader Joe's "Wine, Beer & Liquor") the name must give the grape: "Charles Shaw Merlot" 0.38.
const WINE_AISLE_RE = /^(?:cabernet (?:sauvignon|franc)|merlot|pinot noir|pinot gri(?:gio|s)(?: pinot gri(?:gio|s))?|chardonnay|sauvignon blanc|riesling|malbec|(?:white )?zinfandel|(?:pink |muscat )?moscato|(?:red|white|rhone|bordeaux) blend|rose|sangiovese|gamay|tempranillo|chenin blanc|garganega|vinho verde|montepulciano|syrah(?: shiraz)?|shiraz|grenache(?: rose)?|nebbiolo|port|champagne|prosecco|cava|sparkling rose)$/;
const MIXED_WINE_AISLE_RE = /^(?=.*\bwines?\b)(?=.*\b(?:beers?|spirits|liquors?)\b)/;
const GRAPE_RE = /\b(?:cabernet|merlot|pinot|chardonnay|sauvignon blanc|riesling|moscato|zinfandel|malbec|syrah|shiraz|sangiovese|chianti|rioja|tempranillo|viognier|grenache|nebbiolo|barolo|bordeaux|montepulciano|vinho verde|rose|(?:red|white) blend)\b/;
const wineAisle = (cat, name) => WINE_AISLE_RE.test(cat) || (MIXED_WINE_AISLE_RE.test(cat) && GRAPE_RE.test(name));
// Wine to cook with, or a dish made with it, by a name the 'cooking wine' compound does not see ("Wine Cooking Red").
const WINE_FOOD_RE = /\b(?:cooking|jus|braised)\b/;
// White zinfandel and white merlot are pink: Zinful's was BJ's best "white wine" once its aisle counted as wine.
const PINK_WHITE_RE = /\bwhite (?:zinfandel|merlot)\b/;
// Household goods named after a food or drink: Revlon's "Wine With Everything", "Bluey Magic Asparagus Wand".
const GOODS_AISLE_RE = /\b(?:corkscrews?|lipsticks?|lip (?:liners?|gloss(?:es)?)|nail polish|kitchen (?:towels?|gadgets?)|books?|dolls?|toothpastes?|body sprays?|food clips?)\b/;
// A steak search is for beef: a fish cut across the bone is another animal, as pork is (QUERY_ALLOWS), and 'salmon',
// 'tuna' and 'fish' are traps already. Fiesta's catfish and 99 Ranch's "Buffalo Steak" (aisle Buffalo, the fish; bison has its
// own aisle) were Dallas's second and third.
const FISH_STEAK_RE = /\b(?:catfish|carp|shark|cod|swordfish|halibut|(?:sea ?)?bass|grouper|turbot|kingfish|escolar|swai|mahi|marlin|sturgeon|tilapia|trout|snapper|seafood|fish)\b/;
const STEAK_WORDS = new Set(['steak', 'beef', 'ribeye', 'rib', 'eye', 'sirloin', 'flank', 'skirt', 'strip', 'new', 'york', 'ny', 't', 'bone', 'porterhouse', 'filet', 'mignon', 'tenderloin', 'round', 'chuck', 'top', 'bottom', 'flat', 'iron', 'tip', 'hanger', 'tomahawk', 'prime', 'choice', 'angus', 'wagyu']);
const steakSearch = (qt) => qt[qt.length - 1] === 'steak' && qt.every((w) => STEAK_WORDS.has(w) || SOFT.has(w));
const STEAK_DISH_AISLE_RE = /\b(?:meals?|entrees?|dinners?|jerky|meat substitutes?|vegetarian)\b/;
const sparklingQuery = (qt) => WINE_HEADS.has(qt[qt.length - 1]) && (qt[qt.length - 1] !== 'wine' || qt.includes('sparkling') || qt.includes('champagne'));

// Dumpling wrappers are sold as "wrappers", "wraps" and "skins", "won ton" and "pot sticker" in two words or one, and
// gyoza and potsticker wrappers are the same round wrapper: Seattle's "dumpling wrappers" had no answer in 13 stores
// with Town & Country's "Shirakiku Gyoza Wraps" in the results (the Lunar New Year run, 29 Dec 2026). The label only,
// never the aisle: "Frozen Dumpling and Wonton Wraps" also holds empanada discs, lumpia and egg roll wrappers.
const WRAPPER_HINT_RE = /\b(?:won[ -]ton|woton|pot[ -]sticker)|\b(?:skins?|wraps?|wrappers?)\b/i;
const WRAPPER_PHRASE_RE = /\b(wontons?|gyozas?|potstickers?|dumplings?|egg ?rolls?|spring ?rolls?|lumpias?)\s+(?:skins?|wraps?|wrappers?)\b/gi;
const wrapperWords = (s) => { const t = String(s || ''); return WRAPPER_HINT_RE.test(t) ? t.replace(/\bwon[ -]ton/gi, 'wonton').replace(/\bwoton/gi, 'wonton').replace(/\bpot[ -]sticker/gi, 'potsticker').replace(WRAPPER_PHRASE_RE, '$1 wrapper') : t; };
const WRAPPER_NAME_RE = /\b(?:wonton|gyoza|potsticker|dumpling|roll|lumpia) wrapper\b/;
const DUMPLING_WRAPPER_RE = /\b(?:gyoza|potsticker)s? (?:(?:gyoza|potsticker|dumpling)s? )*wrapper\b/;
// A pasta shape is not "noodles" because its aisle is Egg Noodles: Woodman's "Creamette Mezze Penne" won Chicago.
const PASTA_SHAPE_RE = /\b(?:spaghetti|penne|rigatoni|rotini|ziti|elbows?|macaroni(?! product)|shells?|farfalle|cavatappi|cellentani|fusilli|linguin[ei]|fettuccin[ei]|angel hair|capellini|lasagn[ae]|orzo|mostaccioli|gemelli|campanelle|bucatini|pappardelle|tagliatelle)\b/;

const NOT_FOOD_RES = [NON_FOOD_CATEGORY_RE, NON_FOOD_RE, NON_GROCERY_RE, GOODS_AISLE_RE];

/**
 * Is the search this product's own full name? That is what its Watch button saves, and 2,765 of 63,101 captured products were
 * refused under it (29 Dec 2026): a deli "Smoked Turkey Breast" is no "turkey breast", so its watch said "No matching products
 * found". The website keeps the first 100 characters of a name. Three words at least, for a shorter name can be a food of its
 * own ("Sweet Potatoes", canned), and not from an aisle of things that are not food: a candle is called "Pumpkin Spice Latte".
 */
function ownFullName(query, product) {
  const q = normalize(query);
  if (q.split(' ').length < 3) return false;
  const names = [product.name || '', `${product.brand || ''} ${product.name || ''}`].map(normalize);
  if (!names.some((n) => n === q || (query.length > 98 && n.startsWith(q)))) return false;
  const aisle = normalize(product.category || '');
  return !NOT_FOOD_RES.some((re) => re.test(aisle) && !re.test(q));
}

export function relevance(query, product, opts = {}) {
  const itself = ownFullName(query, product);
  query = wrapperWords(query);
  const wrapName = wrapperWords(product.name);
  if (product.name && wrapName !== product.name) product = { ...product, name: wrapName };
  const qt = queryTokens(query);
  if (!qt.length) return 0.5;
  if (shrimpCocktailQuery(qt)) product = { ...product, name: shrimpCocktailName(product.name) };
  if (qt[qt.length - 1] === 'cheese' && cheeseSearch(qt)) product = { ...product, name: cheeseVarietyName(product) };
  const nameNorm = normalize(`${product.brand || ''} ${product.name || ''}`);
  const nameTok = new Set(productTokens(`${product.brand || ''} ${product.name || ''}`));
  // Shoppers say "lunch meat"; labels say "Deli Fresh", "Sliced", "Lunchmeat", and aisles "Deli Meat". Omaha's
  // "turkey lunch meat" found nothing in the state x holiday audit.
  if (LUNCH_NAME_RE.test(normalize(product.name || '')) || LUNCH_CAT_RE.test(normalize(product.category || ''))) { nameTok.add('lunch'); nameTok.add('meat'); }
  if (qt.includes('dumpling') && qt.includes('wrapper') && DUMPLING_WRAPPER_RE.test(nameNorm)) nameTok.add('dumpling');
  // A turkey that names no part but is sold as a bird is a whole one: Mariano's ad says "Jennie-O
  // Turkey, Frozen, Grade A" and "Butterball Turkey, Frozen, Grade A, 10 lb and up" (58¢ and 88¢/lb,
  // 13 Nov 2026), and scored 0.275 for "whole turkey" for want of the word (wholeBirdImplied).
  if (qt.includes('whole') && wholeBirdImplied(nameNorm)) nameTok.add('whole');
  // The product's own words, after the brand when the name repeats it: in "Field Roast Plant-Based
  // Slices" (brand Field Roast) the 'roast' is the maker's (the Thanksgiving food styles run).
  const brandNorm = normalize(product.brand || '');
  const ownName = brandNorm && normalize(product.name || '').startsWith(`${brandNorm} `) ? normalize(product.name).slice(brandNorm.length + 1) : product.name || '';
  const selfTok = new Set(productTokens(ownName));
  const brandTok = new Set(productTokens(product.brand || ''));
  const catTok = new Set(tokens(product.category || ''));
  if (qt.includes('sparkling') && qt.includes('wine') && SPARKLING_AISLE_RE.test(normalize(product.category || ''))) { catTok.add('sparkling'); catTok.add('wine'); }
  if (qt[qt.length - 1] === 'wine' && wineAisle(normalize(product.category || '').replace(/-/g, ' '), nameNorm)) nameTok.add('wine');
  if (CANNED_NAME_RE.test(nameNorm) || catTok.has('canned')) nameTok.add('canned');
  if (qt.includes('soda') && SODA_AISLE_RE.test(normalize(product.category || ''))) nameTok.add('soda');
  // The diet a product claims, from its name or its maker, read in the matcher's own spelling.
  const dietText = tokens(`${product.brand || ''} ${product.name || ''}`).join(' ');
  const veganBrand = VEGAN_BRAND_RE.test(nameNorm);
  const vegetarianBrand = veganBrand || VEGETARIAN_BRAND_RE.test(nameNorm);
  const dietProduct = vegetarianBrand || DIET_NAME_RE.test(dietText);
  const qDiet = qt.filter((t) => DIET_MEETS[t]);
  const qDietNorm = normalize(query);
  const wantsDiet = qDiet.length > 0 || VEGAN_BRAND_RE.test(qDietNorm) || VEGETARIAN_BRAND_RE.test(qDietNorm);
  for (const t of qDiet) {
    const byBrand = t === 'vegetarian' || t === 'meatless' ? vegetarianBrand : veganBrand;
    const dairyFreeVegan = t === 'vegan' && DAIRY_HEADS.has(qt[qt.length - 1]) && nameTok.has('dairyfree');
    if (byBrand || dairyFreeVegan || DIET_MEETS[t].some((w) => nameTok.has(w))) nameTok.add(t);
  }
  const wantsPumpkinCan = qt.includes('pumpkin') && qt.some((w) => PUMPKIN_CAN_WORDS.includes(w));
  if (wantsPumpkinCan && nameTok.has('pumpkin') && cannedPumpkin(product, nameTok, catTok)) for (const w of PUMPKIN_CAN_WORDS) nameTok.add(w);

  // A word that appears ONLY in the brand counts as a match when it identifies the product
  // ("Kerrygold" for a kerrygold search) but NOT when it is a generic grocery qualifier, because
  // then it is almost always part of the retailer's own trading name rather than a description.
  // "365 By Whole Foods Market" supplied the word "whole" to every one of its products, so a
  // search for "whole turkey" in Milwaukee headlined $5.99/lb ground turkey while Woodman's real
  // $1.69/lb birds scored below the cut. The same leak skews "whole milk", "whole wheat" and
  // "fresh" toward whichever chain has the word in its name.
  const fromBrandOnly = (t) => !selfTok.has(t) && brandTok.has(t);
  const generic = (t) => SOFT.has(t) || MILD.has(t) || STOP.has(t);

  for (const ex of opts.exclude || []) {
    const et = tokens(ex);
    if (et.length && et.every((t) => nameTok.has(t))) return 0;
  }
  for (const inc of opts.include || []) {
    const it = tokens(inc);
    if (it.length && !it.every((t) => nameTok.has(t) || catTok.has(t))) return 0;
  }
  if (itself) return product.rank != null && product.total > 1 ? 1 - 0.15 * (product.rank / product.total) : 1;

  // A product the retailer itself filed under the exact phrase the shopper typed is the strongest
  // evidence in the record — stronger than the product name, which is a marketing string. Scoring
  // a category hit at 0.6 of a name hit meant "Jennie-O Less Than 14 Pounds Turkey", category
  // "Whole Turkey", reached only 0.52 against a 0.55 cut: 1.6/2 coverage plus the 0.08 head-noun
  // bonus. Every category-only whole bird in Kenosha and Milwaukee was therefore hidden, and a
  // $2.99/lb online listing answered a question Woodman's was answering at $1.89/lb on the shelf.
  //
  // A category that ALSO names a different food does not count, or the aisle sign starts matching
  // instead of the product: Trader Joe's files apricot preserves under "Nut Butters & Fruit
  // Spreads", which contains "butter", and chicken thighs under "Chicken & Turkey".
  // A category that names a processed FORM covers only a shopper who asked for that form: "Dried
  // Bananas" filed Key Food's freeze-dried banana snack, and "Frozen Bananas" Kroger's frozen
  // slices, as each store's price for "bananas" (the capture sweep). Only when the query's head is a
  // fresh fruit (not "apple juice" or "tomato sauce"):
  // frozen raw chicken breasts are chicken breasts, frozen green beans are green beans.
  const processedCat = FRESH_FRUIT_RE.test(qt[qt.length - 1] || '') && [...catTok].some((w) => ['dried', 'dehydrated', 'freeze', 'canned', 'frozen'].includes(w) && !qt.includes(w));
  const catCoversQuery =
    catTok.size > 0 && qt.every((t) => catTok.has(t)) && !processedCat && ![...catTok].some((w) => TRAPS.has(w) && !new Set(qt).has(w));

  // The same words are invisible to the prefix fallback below, or "Whole Foods Market" would hand
  // the query word back through `n.startsWith(t)` at 0.7 instead of 1.
  const hitTok = [...nameTok].filter((n) => !(fromBrandOnly(n) && generic(n)));

  // A search for a whole brand ("tofurky", "kerrygold") is answered by what that brand makes; a word
  // of a brand is not ("Milk-Bone" dog treats are not "milk").
  const wholeBrand = brandTok.size > 0 && qt.every((t) => brandTok.has(t) && !generic(t)) && [...brandTok].every((t) => qt.includes(t));
  let hits = 0;
  for (const t of qt) {
    // The head noun from the brand alone is not the product: "Field Roast" makes slices and
    // frankfurters, and both answered "plant based roast" (the Thanksgiving food styles run).
    if (t === qt[qt.length - 1] && qt.length > 1 && !wholeBrand && fromBrandOnly(t) && !catTok.has(t)) continue;
    if (nameTok.has(t) && !(fromBrandOnly(t) && generic(t))) hits += 1;
    else if (catTok.has(t)) hits += catCoversQuery ? 1 : 0.6;
    else if (t.length >= 5 && hitTok.some((n) => n.startsWith(t) || (n.length >= 5 && t.startsWith(n)))) hits += 0.7;
  }
  const coverage = hits / qt.length;
  let score = coverage >= 1 ? 0.8 : coverage * 0.55;

  const qNorm = normalize(query);
  if (qNorm && nameNorm.includes(qNorm)) score += 0.12;

  if (catTok.size && catTok.has(qt[qt.length - 1]) && !processedCat) score += 0.08;

  // Position-aware penalties around the head noun (the last query word).
  const head = qt[qt.length - 1];
  const words = tokens(product.name || '');
  const qset = new Set(qt);
  const headIdx = words.lastIndexOf(head);
  let mult = 1;
  // "Greek Yogurt made with Whole Milk", "Pasta with Eggs": the searched noun is only an ingredient
  if (headIdx > 0) {
    const before = words.slice(Math.max(0, headIdx - 3), headIdx);
    if (before.some((w) => w === 'with' || w === 'made' || w === 'from' || w === 'in') && words.slice(0, headIdx).some((w) => TRAPS.has(w) && !qset.has(w))) mult *= 0.3;
    // ...and when the searched noun follows "with" directly, the product is what comes before it: Sam's
    // Club's "Sweet Corn With Butter" was its butter in about ten ZIPs; Brussels sprouts with bacon,
    // butter or pecans, broccoli with cheese and hot cocoa with marshmallows answered the same way (every
    // cached answer re-scored, 20 Nov 2026: 11 refusals over every cached item, all right). Only the
    // query's own words between: "Brown with Onions Gravy" is gravy.
    else {
      const wi = words.lastIndexOf('with', headIdx);
      if (wi > 0 && words.slice(wi + 1, headIdx).every((w) => qset.has(w)) && words.slice(0, wi).some((w) => !qset.has(w) && !SOFT.has(w) && !STOP.has(w) && !fromBrandOnly(w) && !/^\d/.test(w))) mult *= 0.3;
    }
  }
  const allowed = new Set(qt.flatMap((q) => [...(QUERY_ALLOWS[q] || [])]));
  if (head === 'pizza' && filedAsPizza(product)) for (const w of PIZZA_WORDS) allowed.add(w);
  if (head === 'soda' && !qset.has('baking') && !/\bice cream\b/.test(nameNorm)) for (const w of SODA_WORDS) allowed.add(w);
  // What a chocolate bar's own label calls it: "Hershey's Milk Chocolate XL, Candy Bar" and "Dove PROMISES Milk
  // Chocolate Candy" scored 0.40 on 'candy', "Hershey's ... Snack Size, Candy Bag" 0.08.
  if (chocolateSearch(qt)) for (const w of ['candy', 'snack', 'mini', 'bar', 'nugget']) allowed.add(w);
  if (head === 'wine' && wineAisle(normalize(product.category || '').replace(/-/g, ' '), nameNorm)) allowed.add('crisp'); // "Franzia Crisp White"
  if (shrimpCocktailQuery(qt)) for (const w of ['cooked', 'frozen', 'seasoned', 'fish']) allowed.add(w); // 'fish': ALDI's "Fremont Fish Market"
  // Snack-size cheese is cheese where the store files it as one: "Tillamook Medium Cheddar Cheese Snack Portions" (Cheddar).
  if (cheeseSearch(qt) && CHEESE_AISLE_NAME_RE.test(normalize(product.category || '')) && !cheeseDishAisle(normalize(product.category || ''))) allowed.add('snack');
  // A word of the maker's name describes the maker, when the store has filed the product under
  // exactly what was searched: every "Stew Leonard's ..." product scored 0.40 on 'stew', so the
  // chain had no ranked turkey, butter or heavy cream; "Hotel Bar" and "Danish Creamery" butter,
  // "Wonder Bread" dinner rolls, "Turkey Hill" and "Fry's" milk, "Le Sauce & Co." gravy and "Happy
  // Tot" baby food the same way (every cached answer re-scored, and the review of this change, 19
  // Nov 2026). Only with the aisle's word for it: a maker's name often says what it makes ("Twrl
  // Milk Tea", "Kellogg's Rice Krispies Treats"), and then the word is the product. Not when the
  // aisle names a form that was not asked for ("Badia Spices Minced Onion" in Dried Onion), and
  // never a base: "Meyenberg Goat Milk" is goat milk.
  const plainAisle = catCoversQuery && ![...catTok].some((c) => MILD.has(c) && !STORAGE_STATE.has(c) && !qset.has(c));
  const makersWord = (w) => plainAisle && fromBrandOnly(w) && !ALT_BASE.has(w);
  // ...whatever the product's own words: Tofurky's "Plant-Based Roast & Gravy" scored 0.08 for "tofurky".
  const brandQuery = wholeBrand || (VEGAN_BRAND_RE.test(qDietNorm) && VEGAN_BRAND_RE.test(nameNorm));
  if (brandQuery) { /* the name describes the brand's product */ } else if (headIdx >= 0) {
    let strong = 0;
    // Look on BOTH sides of the head noun. A trap word before it is just as disqualifying as one
    // after: "peanut butter" is not butter and "cream cheese" is not cheese, but scoring only the
    // words after the head let both through as genuine matches.
    for (let i = 0; i < words.length; i++) {
      if (i === headIdx) continue;
      const w = words[i];
      if (qset.has(w) || SOFT.has(w) || allowed.has(w)) continue;
      if (makersWord(w)) continue;
      if (wantsDiet && (ALT_BASE.has(w) || DIET_MEETS[w] || DIET_COMPANIONS.has(w))) continue; // "Plant Butter" is the vegan butter
      if (words[i - 1] === 'in' || words[i - 1] === 'with' || words[i - 2] === 'in') continue; // "tuna in oil", "with sauce"
      if (PACKED_IN.has(w) && words.slice(Math.max(0, i - 5), i).includes('in')) continue; // "Pineapple Chunks in 100% Pineapple Juice"
      if (BENIGN_AFTER[w]?.has(words[i - 1])) continue; // "sweet cream butter" is plain butter
      if (BENIGN_BEFORE[w]?.has(words[i + 1])) continue; // "oyster mushrooms" are mushrooms
      if (TRAPS.has(w) || HEAD_TRAPS[head]?.has(w)) strong += 1;
      // A base right before a dairy noun names another product: "Rouses Coconut Milk" (a 13.5 oz
      // can) and "Carnation Evaporated Milk" scored 0.51 for "milk", under the 0.55 cut for results
      // but over the weekly-ad strip's 0.4, so they were shown as milk deals (QA, 9 Nov 2026).
      else if (ALT_BASE.has(w) && i === beforeLabel(words, headIdx) && DAIRY_HEADS.has(head)) strong += 1;
    }
    let alt = 0;
    let mild = 0;
    let flavor = 0;
    // A sauce comes in flavours (FLAVOR_OK_HEADS), but a cranberry sauce with a second flavour is another
    // variety: Bravo's "Sa Strawberry Cranberry Sauce" at $0.79/lb headlined "cranberry sauce" in Queens
    // over its plain can at $1.09 (every cached answer re-scored, 20 Nov 2026), and Ocean Spray's "Cran
    // Raspberry" scored with it. Only for cranberry sauce, and "flavored" is no second flavour: a mocha
    // chocolate sauce is a chocolate sauce, a mango habanero hot sauce a hot sauce (the review).
    const sauceFlavor = cranberrySauceQuery(qt);
    for (let i = 0; i < words.length; i++) {
      const w = words[i];
      if (qset.has(w) || allowed.has(w) || (wantsDiet && ALT_BASE.has(w)) || makersWord(w)) continue;
      // Position-independent: "Frozen Orange Juice" and "Orange Juice Frozen" are the same
      // product and must score the same. Anchoring these to the head noun meant word order alone
      // changed the score by a factor of two.
      if (ALT_BASE.has(w)) alt += 1;
      else if (FLAVOR.has(w) && !qt.some((q) => INHERENT_FLAVOR[q]?.has(w)) && (!FLAVOR_OK_HEADS.has(head) || (sauceFlavor && w !== 'flavor' && w !== 'flavored'))) flavor += 1;
      // When the retailer filed the product under exactly what was searched, a storage word in the
      // name describes a variant OF that category rather than a different product. "Jennie-O Whole
      // Frozen Turkey" in category "Frozen Whole Turkey" scored 0.510 against a 0.55 cut purely
      // because of 'frozen', so every frozen bird in Chicago, Milwaukee and Kenosha was hidden and
      // the Thanksgiving centrepiece was answered with ground turkey at 3.5x the price.
      else if (MILD.has(w)) { if (!(catCoversQuery && STORAGE_STATE.has(w))) mild += 1; }
    }
    mult *= Math.pow(0.4, Math.min(strong, 3)) * Math.pow(0.55, Math.min(alt, 2)) * Math.pow(0.58, Math.min(mild, 3)) * (flavor ? 0.5 : 1);
  } else {
    let traps = 0;
    // The neighbours count here too: No Yolks' "Enriched Macaroni Product" (Egg Noodles) are noodles.
    for (const w of new Set(words.filter((x, i) => !BENIGN_AFTER[x]?.has(words[i - 1]) && !BENIGN_BEFORE[x]?.has(words[i + 1])))) if (TRAPS.has(w) && !qset.has(w) && !allowed.has(w)) traps += 1;
    mult *= Math.pow(0.6, Math.min(traps, 3));
  }
  // A vegan analogue of an animal food answers a search for it only when the shopper asked for one.
  // A plant base in the query ("oat milk", "almond milk") asks for the analogue too: Oatly is on the vegan-brand
  // list, so "Oatly Oat Milk" scored 0.28 for "oat milk" (QA, 9 Nov 2026).
  if (dietProduct && !wantsDiet && !qt.some((t) => ALT_BASE.has(t)) && ANIMAL_HEADS.has(head)) mult *= 0.3;
  // "Tastes Like Butter" is margarine. Only penalize when the shopper did not ask for it.
  const wantsImitation = IMITATION_RE.test(normalize(query)) || IMITATION_CATEGORY_RE.test(normalize(query));
  if (IMITATION_RE.test(nameNorm) && !wantsImitation) mult *= 0.3;
  if (WATER_DRINK_RE.test(nameNorm) && !WANTS_WATER_RE.test(normalize(query))) mult *= 0.3;
  // "Chicken a la King" is a frozen dinner and "Coffee a la Jaggery" (Kimbala, 10.2 oz, Dallas's
  // best coffee in the audit) a sweetened mix: "<the thing> a la <style>" names a prepared dish.
  // Not "a la carte" (sold separately) or "a la mode".
  { const q = normalize(query); if (!/\ba la\b/.test(q) && new RegExp(`(?:^|\\s)${q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')} a la (?!carte\\b|mode\\b)`).test(nameNorm)) mult *= 0.3; }
  // A processed form of fresh fruit is not the fruit: "Diced Canned Tomatoes" at $0.83/lb was Salt
  // Lake City's best "tomatoes" (the nationwide audit). Asking for the form finds it.
  if (FRESH_FRUIT_RE.test(qt[qt.length - 1] || '')) {
    const q = normalize(query).replace(/-/g, ' ');
    const forms = nameNorm.match(new RegExp(PROCESSED_FORM_RE.source, 'g')) || [];
    // ...and "canned" asks for what a can holds: "canned peaches" refused Del Monte's in heavy syrup, "canned
    // tomatoes" Hunt's Diced (0.26 each, 29 Dec 2026).
    const canned = /\bcann?(?:ed|s)?\b/.test(q) && forms.every((f) => CAN_FORM_RE.test(f));
    if (forms.length && !canned && !forms.some((f) => q.includes(f.replace(/-/g, ' ')))) mult *= 0.3;
  }
  // ...nor is a can whose name does not say so: Albertsons' "Geisha Mandarin Oranges", 15 oz (Canned Oranges), was its
  // "mandarins", and seven other stores answered with a can too. Only when the fruit alone is asked for: "crushed
  // tomatoes" are a can, and "mandarin oranges" may be (the Lunar New Year run, 29 Dec 2026).
  // ...nor is a frozen or dried one, which the aisle says when the name does not: Walmart's "Great Value Whole
  // Strawberries", 64 oz (Frozen Strawberries), was Los Angeles's best. Without such an aisle, a berry sold "whole", or
  // "sliced" by the two pounds, is the frozen bag (Whole Foods' Wyman's, 48 oz): fresh berries are not called whole.
  // ...nor is anything else the store files away from its fresh produce: "Fanta Strawberry Soda", "Apple Turnover", an
  // apple-red "Apple AirTag" and the avocado sponges all named the fruit and no other food.
  if (bareFruit(qt) && ((product.category && !/^unclassifiable$/i.test(product.category) && !freshProduceAisle(product.category)) || FRUIT_IN_JUICE_RE.test(nameNorm) || frozenBerryName(head, nameNorm, product))) mult *= 0.3;
  // ...nor is a bowl of several fruits: Tom Thumb's "Strawberry, Tangerine & Grape Bowl" (Mixed Fruits) was next once its frozen bags went.
  if (bareFruit(qt) && MIXED_FRUIT_AISLE_RE.test(normalize(product.category || '')) && words.some((w) => FRESH_FRUIT_RE.test(w) && !qset.has(w))) mult *= 0.3;
  {
    const qstems = new Set(qt.map((w) => w.replace(/s$/, '')));
    const inQ = (w) => qstems.has(w.replace(/s$/, ''));
    for (const p of compoundTokens().head) if (hasPhrase(words, p) && p.slice(0, -1).some(inQ) && !inQ(p[p.length - 1])) { mult *= 0.2; break; }
    for (const p of compoundTokens().modifier) if (hasPhrase(words, p) && inQ(p[p.length - 1]) && !inQ(p[0])) { mult *= 0.2; break; }
    if (cranberrySauceQuery(qt)) for (const p of compoundTokens().cranberrySauce) if (hasPhrase(words, p) && !inQ(p[0])) { mult *= 0.2; break; }
  }
  // Snacks flavoured with sour cream and onion answered "sour cream" at Trader Joe's and Seafood City (the Big
  // Game list, 29 Dec 2026). Only when cream is the thing searched for: "sour cream chips" still finds them.
  if (head === 'cream' && !qset.has('onion') && SOUR_CREAM_ONION_RE.test(nameNorm)) mult *= 0.2;
  // Another kind of bean is another bean: Goya's "Green Lima Beans", Asian Taste's "Green Mung Bean"
  // and "Nature's Black Bean Inside Green" answered "green beans" at H Mart and 99 Ranch (every cached
  // answer re-scored, 20 Nov 2026). Green beans only, where "green" also describes other beans: for any
  // other kind the query's own word already says which bean, and a rule for them refused "Refried Pinto
  // Beans" for "refried beans" and "Red Kidney Beans" for "red beans" (the review of this change).
  if (head === 'bean' && qt.length === 2 && qt[0] === 'green') {
    if (words.some((w, i) => w === head && i > 0 && BEAN_KINDS.has(words[i - 1]) && !qset.has(words[i - 1]) && !SAME_BEAN.green.has(words[i - 1]))) mult *= 0.2;
  }
  {
    const qCut = qt.find((w) => CUTS.has(w));
    if (qCut && words.some((w) => CUTS.has(w) && w !== qCut && !qset.has(w)) && !words.includes(qCut)) mult *= 0.2;
  }
  // "Marzetti Glaze for Strawberries" is something to use WITH strawberries; it was Little Rock's best
  // "strawberries" (the state x holiday audit). Same for a dip for apples, a rub for ribs.
  if (head && !qset.has('for') && new RegExp(`\\bfor (?:[a-z]+ ){0,2}${head.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}`).test(words.join(' '))) mult *= 0.2;
  if (qt.some((w) => SEAFOOD_WORDS.has(w)) && !qset.has('tomato') && !qt.some((w) => SEAFOOD_WORDS.has(w) && catTok.has(w)) && DRINK_AISLE_RE.test(normalize(product.category || '')) && !DRINK_AISLE_RE.test(normalize(query))) mult *= 0.2;
  if (PACKING_HEADS.has(head) && packedIn(qNorm, normalize(ownName))) mult *= 0.3;
  // One fruit's juice is not another's: Bashas' files Ocean Spray's "Cranberry Cider" under Apple Juice and Cider.
  if (head === 'juice' && FRESH_FRUIT_RE.test(qt[0]) && !words.includes(qt[0]) && words.some((w) => w === 'cranberry' || FRESH_FRUIT_RE.test(w))) mult *= 0.3;
  if (WINE_HEADS.has(head) && NOT_CHAMPAGNE_RE.test(nameNorm) && !NOT_CHAMPAGNE_RE.test(normalize(query))) mult *= 0.2;
  if (sparklingQuery(qt) && WINE_COCKTAIL_RE.test(`${nameNorm} ${normalize(product.category || '').replace(/-/g, ' ')}`) && !WINE_COCKTAIL_RE.test(normalize(query))) mult *= 0.3;
  {
    const aisle = normalize(product.category || '');
    if (WINE_HEADS.has(head) && !qset.has('rice') && WINE_FOOD_RE.test(nameNorm) && !WINE_FOOD_RE.test(normalize(query))) mult *= 0.2; // rice wine is bought to cook with
    if (head === 'wine' && qset.has('white') && PINK_WHITE_RE.test(nameNorm) && !PINK_WHITE_RE.test(normalize(query))) mult *= 0.3;
    if ((WINE_HEADS.has(head) || FRESH_FRUIT_RE.test(head) || PRODUCE_HEAD_RE.test(head) || chocolateSearch(qt)) && GOODS_AISLE_RE.test(aisle)) mult *= 0.15;
    const whiteBar = qset.has('white') && /\bbaking bars?\b/.test(`${aisle} ${nameNorm}`); // Ghirardelli's and Baker's white chocolate is sold to bake with
    if (chocolateSearch(qt) && !whiteBar && ((aisle && !CHOCOLATE_AISLE_RE.test(aisle)) || NOT_CHOCOLATE_NAME_RE.test(nameNorm))) mult *= 0.3;
    if (steakSearch(qt)) {
      if (FISH_STEAK_RE.test(nameNorm) || (FISH_STEAK_RE.test(aisle) && !/\b(?:beef|meats?)\b/.test(aisle)) || aisle === 'buffalo') mult *= 0.2;
      if (STEAK_DISH_AISLE_RE.test(aisle)) mult *= 0.3;
      // A whole loin and stew cubes are filed with the steaks: Costco's "Beef Loin Top Loin Whole (New York)".
      if (!words.includes('steak') && /\b(?:whole|roast(?:ed)?|cubes)\b/.test(nameNorm)) mult *= 0.3;
    }
  }
  // Cheese sliced for crackers, and Cracker Barrel's, are cheese, not crackers. Only when crackers are the
  // thing searched for: "cracker barrel cheese" and "crackers and cheese" still find them.
  if (head === 'cracker' && CRACKER_CHEESE_RE.test(nameNorm) && !CRACKER_CHEESE_RE.test(normalize(query))) mult *= 0.2;
  // Cracker Jack is the popcorn: "Colby Jack Cheese Cracker Cuts" and "Cheez-It Cheddar Jack" have both words.
  if (CRACKER_JACK_RE.test(normalize(query)) && !CRACKER_JACK_RE.test(nameNorm)) mult *= 0.2;
  // A wrapper is not the food made with it: "Wei-Chuan Dumpling Wrapper" scored 0.88 for "dumplings", a wonton
  // wrapper for "wontons", an egg roll wrapper for "egg rolls" (the Lunar New Year run, 29 Dec 2026).
  if (!qset.has('wrapper') && WRAPPER_NAME_RE.test(words.join(' '))) mult *= 0.2;
  // Champagne grapes are grapes, not the champagne IMPLIES reads into the name.
  if (/\bchampagne grapes?\b/.test(nameNorm) && !/\bgrape/.test(normalize(query))) mult *= 0.2;
  // Fresh produce searches: a product naming a DIFFERENT produce item is a mix ("Chopped Cilantro & White
  // Onions", "Diced Tomatoes with Jalapeno And Cilantro" won "cilantro"), and a juice aisle is juice
  // ("Cold Pressed Celery", Pressed Juices, won "celery"). The state x holiday audit.
  // Green beans in a blend are a blend: Sam's Club's "Mixed Vegetables A Blend Of Carrots Corn Green
  // Beans And Peas" was its green beans in about ten ZIPs (every cached answer re-scored, 20 Nov 2026).
  // The blend's vegetables, not a side's seasonings: "Sea Salt & Cracked Pepper", "with Garlic" and
  // "Lemon Herb" green beans are still green beans.
  if (hasPhrase(qt, ['green', 'bean']) && words.some((w) => !qset.has(w) && BLEND_VEGETABLE_RE.test(w))) mult *= 0.3;
  if (FRESH_FRUIT_RE.test(head || '') || PRODUCE_HEAD_RE.test(head || '')) {
    const others = words.filter((w) => !qset.has(w) && PRODUCE_WORD_RE.test(w) && !qt.some((q) => q.startsWith(w) || w.startsWith(q)));
    if (others.length) mult *= 0.3;
    if (catTok.has('juice') || catTok.has('juices') || catTok.has('pressed')) { if (!qset.has('juice')) mult *= 0.3; }
  }
  // ...and a meal or dessert aisle is a dish: Pulmuone's "Sweet Potato Bungeo Pang", a frozen filled
  // pastry in Frozen Asian Meals, was among Newark's best sweet potatoes at 99 Ranch and H Mart, and
  // Trader Joe's "Garlic Shiitake Green Beans" (Entrées & Sides) answered Charlotte's green beans
  // (the Thanksgiving core list).
  if ((FRESH_FRUIT_RE.test(head || '') || PRODUCE_HEAD_RE.test(head || '') || hasPhrase(qt, ['green', 'bean']))
    && PREPARED_AISLE_RE.test(normalize(product.category || '')) && !PREPARED_AISLE_RE.test(normalize(query))) mult *= 0.3;
  // ...and so is a cheese search's: Seafood City's "Leslie's I Heart Cheese" (Other Snacks), 99 Ranch's "Pulmuone
  // Mozzarella Cheese Topokki" (Frozen Asian Meals).
  // The same for a variety: "Reese's Premium Cheddar Cheese Croutons" for "cheddar".
  if (cheeseSearch(qt) && cheeseDishAisle(normalize(product.category || ''))) mult *= 0.3;
  if (cheeseSearch(qt) && qt.some((w) => w !== 'jack' && CHEESE_VARIETIES.has(w) || w === 'pepper') && CHEESE_BLEND_AISLE_RE.test(normalize(product.category || ''))
    && words.some((w) => w !== 'monterey' && CHEESE_VARIETIES.has(w) && !qset.has(w))) mult *= 0.3;
  // Trader Joe's "Shredded Parmesan Cheese Alternative" is made of oil and starch, and costs the same by the ounce.
  if (cheeseSearch(qt) && !wantsDiet && /\balternatives?\b/.test(nameNorm)) mult *= 0.3;
  // Fresh mozzarella is the ball in water, not the block, the bag of shreds or the string cheese.
  if (/\bfresh mozzarella\b/.test(normalize(query)) && !(FRESH_MOZZARELLA_RE.test(normalize(ownName)) && !DRY_MOZZARELLA_RE.test(normalize(ownName)))) mult *= 0.3;
  // A frozen vegetable is not the fresh one (frozen green beans are a fair "green beans"; frozen onions
  // are not "onions"): Walmart's "Great Value Pearl Onions", 12 ct in Frozen Onions, was Honolulu's
  // best onions at an estimated $0.33/lb, its weight guessed as twelve full-size onions.
  if (PRODUCE_HEAD_RE.test(head || '') && !FROZEN_RE.test(normalize(query)) && (FROZEN_RE.test(nameNorm) || FROZEN_RE.test(normalize(product.category || '')))) mult *= 0.3;
  if (head === 'pizza' && (NOT_A_PIZZA_RE.test(nameNorm) || NOT_A_PIZZA_AISLE_RE.test(normalize(product.category || '')))
    && !NOT_A_PIZZA_RE.test(normalize(query))) mult *= 0.2;
  if (PRODUCE_HEAD_RE.test(head || '') && !FERMENTED_SEARCH_RE.test(normalize(query)) && (FERMENTED_RE.test(nameNorm) || FERMENTED_RE.test(normalize(product.category || '')))) mult *= 0.3;
  // "Garden Sweet Russet Potato" answered "sweet potatoes": another potato entirely.
  const wholePumpkinQuery = head === 'pumpkin' && !wantsPumpkinCan;
  if (wholePumpkinQuery && DECORATIVE_PUMPKIN_RE.test(nameNorm) && !DECORATIVE_PUMPKIN_RE.test(normalize(query))) mult *= 0.2;
  if (wholePumpkinQuery && !wholePumpkin(product, words)) mult *= 0.2;
  if (FLAVOUR_DISH_RE.test(normalize(query)) && FLAVOUR_FORM_RE.test(nameNorm) && !FLAVOUR_FORM_RE.test(normalize(query))) mult *= 0.2;
  if (wholePumpkinQuery && product.soldBy !== 'lb' && product.dim === 'weight' && product.base > 0 && product.base < CANNED_PUMPKIN_MAX_OZ) mult *= 0.2;
  // A pie pumpkin is the produce, not the pie: Jewel's "Pumpkin Pie", sold per lb, was Chicago's best
  // "pumpkin pie" (Halloween QA, 24 Oct), and a "Pie Pumpkin" scored 0.80 against it.
  // ...unless the bakery wrote its catalogue name backwards: "Publix Bakery Pie, Pumpkin" in the
  // Pumpkin Pie aisle scored 0.18, so Publix had no pumpkin pie in Atlanta (19 Nov 2026). The comma
  // or the pie's width says so, with the aisle; the aisle alone does not, because stores file the
  // squash there too ("PIE PUMPKIN" at Cermak, "Organic Pie Pumpkin" at Woodman's) and a can of
  // "Golden Pie Pumpkin" under Pie Fillings.
  const bakeryPie = catTok.has('pie') && !catTok.has('filling') && BAKERY_PIE_NAME_RE.test(product.name || '');
  if (hasPhrase(qt, ['pumpkin', 'pie']) && (product.soldBy === 'lb' || (hasPhrase(words, ['pie', 'pumpkin']) && !hasPhrase(words, ['pumpkin', 'pie']) && !bakeryPie))) mult *= 0.2;
  if (qt.includes('turkey') && otherTurkeyPart(query, nameNorm, product.category)) mult *= 0.2;
  if (wholeBirdForCut(query, nameNorm)) mult *= 0.2;
  // ...nor a dish made of it: The Fresh Market's "The Turkey Trot (Half Panini)" and Sprouts' "Turkey
  // Carnitas" (Prepared Turkey) were Greenville's only "fresh turkey", and BJ's "Infinite Herbs Turkey
  // Blend" (3 oz, Other Seasoning Mixes) answered it in Virginia Beach (the Thanksgiving core list).
  if (qt.includes('turkey') && TURKEY_DISH_AISLE_RE.test(normalize(product.category || '')) && !TURKEY_DISH_AISLE_RE.test(normalize(query))) mult *= 0.2;
  // A pie that boasts of its crust is a pie: "Mrs. Smith's Original Flaky Crust Dutch Apple Pie", 37 oz
  // in Frozen Pies, was the best "pie crust" at Stop & Shop, Weis, ACME and Kings (Newark, the
  // Thanksgiving core list).
  // ...nor are phyllo cups and tart shells: Albertsons' and Vons' "Signature SELECT Pastry Shells, Mini
  // Phyllo", 15 ct in Frozen Pie Crusts, was Las Vegas's best pie crust at $0.40 a shell.
  if (head === 'crust' && PASTRY_CUP_RE.test(nameNorm) && !PASTRY_CUP_RE.test(normalize(query))) mult *= 0.2;
  if (head === 'crust' && (words.lastIndexOf('pie') > Math.max(...['crust', 'shell', 'dough'].map((w) => words.lastIndexOf(w))) || PIES_AISLE_RE.test(normalize(product.category || '')))) mult *= 0.2;
  // Cream is sold by fat: BJ's "Wellsley Farms Light Cream" and Stew Leonard's "Byrne Dairy Ultra
  // Pasteurized Light Cream", both filed under Heavy Creams, were Newark's two best "heavy cream".
  // ...and table cream (media crema) is lighter still: Albertsons' "Lucerne Cream, Table" was
  // Cheyenne's best heavy cream, filed under Heavy Creams (19 Nov 2026).
  { const grade = (s) => (/\bheavy\b/.test(s) ? 'heavy' : /\b(?:light|table|media)\b/.test(s) ? 'light' : null);
    const want = grade(normalize(query));
    if (head === 'cream' && want && grade(nameNorm) && grade(nameNorm) !== want) mult *= 0.2; }
  // Snack nuts are not baking nuts: Trader Joe's "Sweet & Spicy Pecans" and "Candied Pecans", 5 oz at
  // $15.97/lb, answered "pecans" in Salt Lake City and Dallas (the Thanksgiving core list).
  if (NUT_HEAD_RE.test(head || '') && SNACK_NUT_RE.test(nameNorm) && !SNACK_NUT_RE.test(normalize(query))) mult *= 0.3;
  if (NUT_HEAD_RE.test(head || '') && NUT_FORM_RE.test(nameNorm) && !NUT_FORM_RE.test(normalize(query))) mult *= 0.2;
  // ...and nuts in the shell are weighed with it, about half of what a pound of shelled nuts holds:
  // Food Lion's "Diamond In Shell Pecans", 16 oz at $8.29, ranked against chopped pecans (Greenville).
  // ...and a cake made with them is a cake: El Super's "Pecan Brazo Gitano" (Other Cakes), Las Vegas.
  if (NUT_HEAD_RE.test(head || '') && NUT_DISH_AISLE_RE.test(normalize(product.category || '')) && !NUT_DISH_AISLE_RE.test(normalize(query))) mult *= 0.2;
  if (NUT_HEAD_RE.test(head || '') && IN_SHELL_RE.test(nameNorm) && !IN_SHELL_RE.test(normalize(query))) mult *= 0.3;
  // Whipped cream is not heavy cream: Trader Joe's "Sweetened Whipped Heavy Cream", a 13 oz can, answered
  // Dallas's heavy cream. Heavy WHIPPING cream is heavy cream.
  if (head === 'cream' && /\bwhipped\b/.test(nameNorm) && !/\bwhipped\b/.test(normalize(query))) mult *= 0.2;
  if (/\bfresh\b/.test(normalize(query)) && !FROZEN_RE.test(normalize(query)) && (FROZEN_RE.test(nameNorm) || FROZEN_RE.test(normalize(product.category || '')) || KROGER_FROZEN_BIRD_RE.test(nameNorm))) mult *= 0.3;
  if (/\bsweet potato/.test(normalize(query)) && /\b(?:russet|yukon|red potato|gold potato|white potato)/.test(nameNorm)) mult *= 0.2;
  // Cane, raw and turbinado sugar, piloncillo and jaggery are filed under Brown Sugars and are not
  // brown sugar: "Zulka Sugar, Pure Cane" was Miami's runner-up, named in the claim (19 Nov 2026).
  if (hasPhrase(qt, ['brown', 'sugar']) && !words.includes('brown') && /\b(?:cane|raw|turbinado|demerara|piloncillo|panela|jaggery)\b/.test(nameNorm)) mult *= 0.3;
  if (FRESH_VEG_MEAT_RE.test(head || '')) {
    const m = SHELF_FORM_RE.exec(nameNorm);
    if (m && !normalize(query).includes(m[0])) mult *= 0.3;
    // The aisle says it when the name does not: ALDI's "Brookdale Corned Beef", 12 oz, is canned
    // corned beef, and it was Phoenix's best "corned beef" for St. Patrick's Day.
    else if (!m && catTok.has('canned') && !qset.has('canned')) mult *= 0.3;
  }
  if (/\bjuice\b/.test(normalize(query)) && JUICE_IMPOSTOR_RE.test(nameNorm) && !WANTS_JUICE_DRINK_RE.test(normalize(query))) mult *= 0.3;
  if (BABY_PRODUCT_RE.test(nameNorm) && !WANTS_BABY_RE.test(normalize(query))) mult *= 0.2;
  if (head === 'tamale' && (CANDY_AISLE_RE.test(normalize(product.category || '')) || /\b(?:candy|candies|box)\b/.test(nameNorm)) && !CANDY_AISLE_RE.test(normalize(query))) mult *= 0.2;
  // Bok choy's aisle also holds napa cabbage, on choy (water spinach) and saan choy: Fairway's "Napa Cabbage" ($1.10/lb)
  // was Queens' best "bok choy", 45% under the cheapest real one (the Lunar New Year run, 29 Dec 2026).
  if (hasPhrase(qt, ['bok', 'choy']) && !hasPhrase(words, ['bok', 'choy'])) mult *= 0.3;
  if (qt.length === 1 && head === 'noodle' && !words.includes('noodle') && PASTA_SHAPE_RE.test(nameNorm)) mult *= 0.3;
  // Crockery: Sam's "Over & Back Noodle Bowls with Chopsticks" (Bowls) answered "noodles".
  // ...and Walmart's "Mainstays Cachet Stemless Glass" (Wine Glasses), 17 fl oz, was Queens' best "wine".
  if (/^(?:bowls|plates|mugs|(?:(?:wine|champagne|beer|cocktail) )?glasses|bakeware|dinnerware)$/.test(normalize(product.category || '')) && !/\b(?:bowl|plate|mug|glass|dish|pan|flute|goblet|coupe|stemware|tumbler|decanter|carafe)/.test(normalize(query))) mult *= 0.15;
  // ...and the two words together: H Mart's "Nature's Wild Sweet Rice" is glutinous rice (Brooklyn).
  if (/\bwild rice\b/.test(normalize(query)) && !/\bwild rice\b/.test(nameNorm) && !/\b(?:blend|medley|mix|long grain)\b/.test(normalize(query))) mult *= 0.3;
  if (/\bwild rice\b/.test(normalize(query)) && WILD_RICE_BLEND_RE.test(nameNorm) && !WILD_RICE_BLEND_RE.test(normalize(query)) && !/\b(?:blend|medley|mix|long grain)\b/.test(normalize(query))) mult *= 0.3;
  // Books, cookware and apparel that happen to name a food. Applied to the whole name because the
  // position rules deliberately look past "in"/"with" phrases, which is where the giveaway sits.
  if (NON_GROCERY_RE.test(nameNorm)) mult *= 0.15;
  else if (NON_FOOD_RE.test(nameNorm) && !NON_FOOD_RE.test(normalize(query))) mult *= 0.15;
  // The retailer's own aisle says it is not food: "Solaray Passion Flower" (Herbal Supplements) and "Hello Hobby
  // Satin Flowers" (Party Decorations) answered "flowers", Luden's watermelon drops (Cough Suppressants)
  // "watermelon", "Apple Sticks" (Toothpicks) "apples" (the state x holiday audit).
  if (NON_FOOD_CATEGORY_RE.test(normalize(product.category || '')) && !NON_FOOD_CATEGORY_RE.test(normalize(query))) mult *= 0.15;
  if (SUPPLEMENT_RE.test(nameNorm) && !WANTS_SUPPLEMENT_RE.test(normalize(query))) mult *= 0.15;

  score *= mult;

  // The store's own ranking is a useful tiebreaker.
  if (product.rank != null && product.total > 1) score *= 1 - 0.15 * (product.rank / product.total);

  return Math.max(0, Math.min(1, score));
}

export const RELEVANT = 0.55;

// Words that make useless refine chips (packaging, marketing, and things with their own filter)
const CHIP_NOISE = new Set(['carton', 'bottle', 'jug', 'container', 'package', 'bag', 'box', 'can', 'jar', 'each', 'value', 'family', 'size', 'select', 'original', 'classic', 'premium', 'organic', 'brand', 'pack', 'count', 'ounce', 'gallon', 'gal', 'quart', 'half', 'pint', 'fl', 'lb', 'lbs', 'oz', 'ct', 'with', 'made', 'great', 'best', 'store', 'kroger', 'signature', 'good', 'gather', 'market', 'pantry', 'farm', 'farms', 'simple', 'truth', 'nature', 'kirkland', '365', 'everyday', 'item', 'items']);

/**
 * Suggest refinement chips from the words that appear in relevant results
 * (e.g. "whole", "2%", "organic", "lactose free" for "milk").
 */
export function refineChips(query, products, max = 10) {
  const qt = new Set(queryTokens(query));
  const counts = new Map();
  const brands = new Set(products.flatMap((p) => normalize(p.brand || '').split(' ')).filter((w) => w.length > 2).map(singular));
  for (const p of products) {
    const seen = new Set();
    const words = normalize(p.name || '').split(' ');
    for (let i = 0; i < words.length; i++) {
      const w = singular(words[i]);
      if (!w || qt.has(w) || STOP.has(w) || CHIP_NOISE.has(w) || (w.length < 3 && !/%$/.test(w))) continue;
      if (/^\d+(\.\d+)?$/.test(w) || /^\d+(oz|lb|ct|gal|fl)$/.test(w)) continue;
      if (brands.has(w)) continue;
      let chip = words[i];
      if (w === 'lactose' && words[i + 1] === 'free') chip = 'lactose free';
      if (w === 'cage' && words[i + 1] === 'free') chip = 'cage free';
      if (w === 'grass' && /^fed/.test(words[i + 1] || '')) chip = 'grass fed';
      if (w === 'free' && ['lactose', 'cage', 'gluten', 'sugar'].includes(words[i - 1])) continue;
      if (w === 'fed' && words[i - 1] === 'grass') continue;
      if (seen.has(chip)) continue;
      seen.add(chip);
      counts.set(chip, (counts.get(chip) || 0) + 1);
    }
  }
  const n = products.length || 1;
  return [...counts.entries()]
    .filter(([, c]) => c >= 2 && c <= n * 0.85)
    .sort((a, b) => b[1] - a[1])
    .slice(0, max)
    .map(([chip, count]) => ({ chip, count }));
}

/** Stable key for a product at a store (for history). */
export function productKey(storeId, id) {
  return `${storeId}:${id}`;
}
