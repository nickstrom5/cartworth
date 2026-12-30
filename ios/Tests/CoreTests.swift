import XCTest
@testable import Cartworth

final class UnitsTests: XCTestCase {
    func size(_ s: String) -> ParsedSize? { Units.parseSize(s) }

    func testSimpleSizes() {
        XCTAssertEqual(size("1 gal")?.base, 128)
        XCTAssertEqual(size("0.5 gal")?.base, 64)
        XCTAssertEqual(size("1/2 gal")?.base, 64)
        XCTAssertEqual(size("64 fl oz")?.dim, .volume)
        XCTAssertEqual(size("59 FZ")?.base, 59)
        XCTAssertEqual(size("1 GL")?.base, 128)
        XCTAssertEqual(size("16 oz")?.dim, .weight)
        XCTAssertEqual(size("2.25 lb")?.base, 36)
        XCTAssertEqual(size("500 g")?.base ?? 0, 17.637, accuracy: 0.01)
        XCTAssertEqual(size("12 ct")?.dim, .count)
        XCTAssertEqual(size("1 dozen")?.base, 12)
        XCTAssertEqual(size("1 Each")?.base, 1)
        XCTAssertEqual(size("750 ml")?.base ?? 0, 25.36, accuracy: 0.01)
    }

    func testPerWeightAndMultipacks() {
        XCTAssertEqual(size("per lb")?.perWeight, true)
        XCTAssertEqual(size("per pound")?.perWeight, true)
        let m = size("12 x 12 fl oz")
        XCTAssertEqual(m?.base, 144)
        XCTAssertEqual(m?.count, 12)
        XCTAssertEqual(size("12 pk / 12 fl oz")?.base, 144)
        // UPDATED with the units.js fixes: a dash-joined pair of numbers followed by a unit is now
        // always a range, so shared/units.js reads "24 - 16.9 fl oz" as a single 24 fl oz package,
        // not 24 × 16.9. Verified by running the JS. This test used to assert 405.6, which is no
        // longer what the website computes.
        XCTAssertEqual(size("24 - 16.9 fl oz")?.base ?? 0, 24, accuracy: 0.01)
        XCTAssertEqual(size("24 - 16.9 fl oz")?.count, 1)
    }

    func testRangesAreNotMultipacks() {
        let r = size("10-15 oz.")
        XCTAssertEqual(r?.base, 10)
        XCTAssertEqual(r?.range, true)
        XCTAssertEqual(size("12 Double Rolls")?.base, 12)
    }

    func testLiquidCoercion() {
        let beer = Units.coerceLiquid(size("12 pk., 12 oz. Bottles or Cans"), name: "Beer 12 pk., 12 oz. Bottles or Cans")
        XCTAssertEqual(beer?.dim, .volume)
        let yogurt = Units.coerceLiquid(size("5.3 Oz"), name: "Plain Whole Milk Greek Yogurt")
        XCTAssertEqual(yogurt?.dim, .weight)
        let beef = Units.coerceLiquid(size("16 oz"), name: "Ground Beef")
        XCTAssertEqual(beef?.dim, .weight)
        // The Christmas run: a 64 oz carton of eggnog was compared per pound, not per gallon.
        XCTAssertEqual(Units.coerceLiquid(size("64 oz"), name: "Southern Comfort Traditional Eggnog")?.dim, .volume)
        XCTAssertEqual(Units.coerceLiquid(size("32 oz"), name: "Borden Egg Nog")?.dim, .volume)
        XCTAssertEqual(Units.coerceLiquid(size("32 oz"), name: "Dean's Cultured Lowfat Buttermilk")?.dim, .volume)
        XCTAssertEqual(Units.coerceLiquid(size("7 oz"), name: "Eggnog Cookies")?.dim, .weight)
    }

    func testSizeFromName() {
        XCTAssertEqual(Units.sizeFromName("Milk 2 %, 64 FZ")?.base, 64)
        XCTAssertEqual(Units.sizeFromName("Organic Lowfat 1% Milk, 1 GL")?.base, 128)
        XCTAssertNil(Units.sizeFromName("Friendly Farms Whole Milk"))
    }

    func testMoneyFormatting() {
        XCTAssertEqual(Money.unit(2.49 / 128, .gal), "$2.49")
        XCTAssertEqual(Money.short(0.23), "23¢")
        XCTAssertEqual(Money.full(3), "$3.00")
    }
}

final class MatchTests: XCTestCase {
    func r(_ q: String, _ name: String) -> Double { Match.relevance(query: q, name: name) }

    func testMilk() {
        XCTAssertGreaterThan(r("milk", "Friendly Farms Whole Milk"), Match.relevant)
        XCTAssertGreaterThan(r("milk", "Lactose Free 2% Reduced Fat Milk"), Match.relevant)
        XCTAssertLessThan(r("milk", "Milk Chocolate Bar"), Match.relevant)
        XCTAssertLessThan(r("milk", "Almond Milk Unsweetened"), Match.relevant)
        XCTAssertLessThan(r("milk", "Chocolate Milk, 64 FZ"), Match.relevant)
        XCTAssertLessThan(r("milk", "Whole Milk Ricotta Cheese"), Match.relevant)
        XCTAssertLessThan(r("whole milk", "Greek Yogurt Honey Made with Whole Milk"), Match.relevant)
    }

    /// The milk card named Trader Joe's "Raw Milk Cave Aged Le Gruyère" at $19.99/lb ("Sold by the
    /// lb, so not ranked per gal", the 3 Nov review recording). Same cases as qa-match-relevance.
    func testNamedCheeseIsNotDairy() {
        XCTAssertLessThan(Match.relevance(query: "milk", name: "Raw Milk Cave Aged Le Gruyère", brand: "Trader Joe’s", category: "Wedges, Wheels, Loaves, Logs"), 0.4)
        XCTAssertLessThan(r("milk", "Whole Milk Mozzarella"), Match.relevant)
        XCTAssertLessThan(r("cream", "Cream Havarti"), Match.relevant)
        XCTAssertLessThan(r("butter", "Butter Gouda Wedge"), Match.relevant)
        XCTAssertGreaterThan(Match.relevance(query: "milk", name: "Organic Milk A2/A2", brand: "Trader Joe’s", category: "Milk & Cream"), Match.relevant)
        XCTAssertGreaterThan(r("cheese", "Sharp Cheddar Cheese"), Match.relevant)
        XCTAssertGreaterThan(r("gruyere", "Raw Milk Cave Aged Le Gruyère"), Match.relevant)
        XCTAssertGreaterThan(r("popcorn", "White Cheddar Popcorn"), Match.relevant)
    }

    func testEggsBananasChicken() {
        XCTAssertGreaterThan(r("eggs", "Eggland's Best Classic Large White Eggs, 12 count"), Match.relevant)
        XCTAssertLessThan(r("eggs", "Egg Noodles"), Match.relevant)
        XCTAssertGreaterThan(r("bananas", "Organic Bananas"), Match.relevant)
        XCTAssertLessThan(r("bananas", "Banana Bread Mix"), Match.relevant)
        XCTAssertGreaterThan(r("chicken breast", "Perdue Fresh Boneless Skinless Chicken Breasts"), Match.relevant)
        XCTAssertLessThan(r("chicken breast", "Chicken Broth"), Match.relevant)
        XCTAssertGreaterThan(r("ground beef", "Ibp Trusted Excellence GROUND CHUCK 80%"), Match.relevant)
        XCTAssertGreaterThan(r("tuna", "StarKist Chunk Light Tuna in Water"), Match.relevant)
    }

    func testIncludeExclude() {
        XCTAssertEqual(Match.relevance(query: "milk", name: "Friendly Farms 2% Milk", include: ["whole"]), 0)
        XCTAssertEqual(Match.relevance(query: "milk", name: "Organic Whole Milk", exclude: ["organic"]), 0)
    }

    func testRefineChips() {
        let names: [(name: String, brand: String?)] = [
            ("Kemps Whole Milk", "Kemps"), ("Prairie Farms Whole Milk", "Prairie Farms"), ("Lactose Free Whole Milk", nil),
            ("2% Reduced Fat Milk", nil), ("Lactose Free 2% Milk", nil),
        ]
        let chips = Match.refineChips(query: "milk", names: names).map(\.chip)
        XCTAssertTrue(chips.contains("whole"))
        XCTAssertTrue(chips.contains("lactose free"))
        XCTAssertFalse(chips.contains("kemps"))
    }
}

final class DealTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(DealParser.parse("2/$5")?.kind, .multi)
        XCTAssertEqual(DealParser.parse("2/$5")?.each, 2.5)
        XCTAssertEqual(DealParser.parse("Buy 5 for $5")?.each, 1)
        XCTAssertEqual(DealParser.parse("BUY 1 GET 1 FREE")?.kind, .bogo)
        XCTAssertEqual(DealParser.parse("Buy 2, get 1 free")?.kind, .bxgy)
        XCTAssertEqual(DealParser.parse("25% off")?.pct, 25)
        XCTAssertEqual(DealParser.parse("for U")?.needsCoupon, true)
        XCTAssertEqual(DealParser.parse("LIMIT 2 MUST BUY 2")?.mustBuy, 2)
        XCTAssertNil(DealParser.parse("Fresh and tasty"))
    }

    func testCategories() {
        XCTAssertEqual(GroceryCategory.classify(name: "Honeycrisp Apples"), .produce)
        XCTAssertEqual(GroceryCategory.classify(name: "Boneless Skinless Chicken Breast"), .meat)
        XCTAssertEqual(GroceryCategory.classify(name: "Leinenkugel's 12 pk"), .alcohol)
        XCTAssertEqual(GroceryCategory.classify(name: "Tide Pods"), .household)
    }

    func testFlippCouponIsNotAPrice() {
        let item = FlippSource.FlyerItem(id: 1, flyerId: 2, name: "(1) Snicker's, Milky Way, Twix", brand: "", price: "0.75", discount: 50, image: nil, validFrom: nil, validTo: nil)
        let det = FlippSource.Detail(description: nil, pre: nil, priceText: nil, post: nil, story: "75¢ OFF (1)", original: nil, current: 0.75, disclaimer: nil, dollarsOff: 0.75, percentOff: 50, externalCategory: nil)
        let d = FlippSource.deal(item: item, detail: det, retailerId: "woodmans", merchant: "Woodman's")
        XCTAssertNil(d.price)
        XCTAssertTrue(d.coupon)
        XCTAssertEqual(d.priceText, "75¢ off")
        XCTAssertEqual(d.name, "Snicker's, Milky Way, Twix")
    }

    func testFlippMultiBuy() {
        let item = FlippSource.FlyerItem(id: 1, flyerId: 2, name: "Dutch Farms Stuffed Chicken Breasts", brand: "", price: "3.0", discount: nil, image: nil, validFrom: nil, validTo: nil)
        let det = FlippSource.Detail(description: "5 oz., Frozen", pre: "2/", priceText: nil, post: nil, story: nil, original: nil, current: 3, disclaimer: nil, dollarsOff: nil, percentOff: nil, externalCategory: nil)
        let d = FlippSource.deal(item: item, detail: det, retailerId: "jewel", merchant: "Jewel-Osco")
        XCTAssertEqual(d.priceText, "2 for $3.00")
        XCTAssertEqual(d.each, 1.5)
    }
}

final class ProductTests: XCTestCase {
    func testUnitPricesAndProduce() {
        let banana = ProductFactory.make(ProductInput(storeId: "tj", id: "1", name: "Bananas", sizeText: "1 Each", price: 0.23))!
        XCTAssertEqual(banana.unitPrice(.count)?.perBase ?? 0, 0.23, accuracy: 0.0001)
        XCTAssertEqual(banana.unitPrice(.weight)?.est, true)
        let perLb = ProductFactory.make(ProductInput(storeId: "wfm", id: "2", name: "Banana", sizeText: "per lb", price: 0.69, soldBy: .lb))!
        XCTAssertEqual((perLb.unitPrice(.weight)?.perBase ?? 0) * 16, 0.69, accuracy: 0.0001)
    }

    /// An egg carton listed by weight is priced by weight, exactly as src/normalize.js does it.
    /// This test used to demand a per-egg price read out of the product NAME, which the web never
    /// computes; that made the app compare "cheapest eggs" in a different dimension from the site.
    func testEggCartonIsPricedTheWayTheWebPricesIt() {
        let eggs = ProductFactory.make(ProductInput(storeId: "aldi", id: "3", name: "Goldhen Free Range Large Grade A Brown Eggs - 12 Count", sizeText: "24 oz", price: 3.49))!
        XCTAssertEqual(eggs.dim, .weight)
        XCTAssertEqual(eggs.unitPrice(.weight)?.perBase ?? 0, 3.49 / 24, accuracy: 1e-9)
        XCTAssertNil(eggs.unitPrice(.count))
        let dutch = ProductFactory.make(ProductInput(storeId: "wood", id: "4", name: "Dutch Farms 18 Grade A Large Eggs", sizeText: "36 oz", price: 1.99))!
        XCTAssertEqual(dutch.dim, .weight)
        XCTAssertEqual(dutch.unitPrice(.weight)?.perBase ?? 0, 1.99 / 36, accuracy: 1e-9)
        XCTAssertNil(dutch.unitPrice(.count))
        // A carton that really does say its size in count still gets a count price, from the SIZE.
        let bySize = ProductFactory.make(ProductInput(storeId: "a", id: "5", name: "Large Grade A Eggs", sizeText: "12 ct", price: 3.49))!
        XCTAssertEqual(bySize.dim, .count)
        XCTAssertEqual(bySize.unitPrice(.count)?.perBase ?? 0, 3.49 / 12, accuracy: 1e-9)
    }

    func testSaleAndMember() {
        let p = ProductFactory.make(ProductInput(storeId: "wfm", id: "5", name: "Yogurt, 24 OZ", sizeText: "24 OZ", price: 5.32, regularPrice: 6.79, memberPrice: 4.79, memberLabel: "Prime"))!
        XCTAssertTrue(p.onSale)
        XCTAssertEqual(p.pctOff, 22)
        XCTAssertEqual(Compare.effectivePrice(p, PricePrefs(prime: true)), 4.79)
        XCTAssertEqual(Compare.effectivePrice(p, PricePrefs(prime: false)), 5.32)
    }

    func testSearchText() {
        XCTAssertEqual(Compare.searchText("milk 1 gal"), "milk")
        XCTAssertEqual(Compare.searchText("chicken breast 3 lb"), "chicken breast")
    }
}

// MARK: - Bundled nationwide stats
//
// The stats file is decoded with `try?`, so a model/data mismatch shows up as "no facts ever
// appear on the loading screen" rather than a crash or a build error. These tests make that
// failure loud. If one breaks, the sampler's output shape changed: fix NationalStatsFile to match
// scripts/sampler/aggregate.js rather than deleting the test.
final class NationalStatsTests: XCTestCase {
    private func loadFile() throws -> NationalStatsFile {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "stats", withExtension: "json")
            ?? Bundle.main.url(forResource: "stats", withExtension: "json"),
            "stats.json is not in the app bundle — check project.yml resources")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(NationalStatsFile.self, from: data)
    }

    func testBundledStatsDecode() throws {
        let file = try loadFile()
        XCTAssertFalse(file.items.isEmpty, "stats.json decoded but carries no items")
        XCTAssertFalse(file.facts.isEmpty, "stats.json decoded but carries no facts, so loading screens show only generic tips")
    }

    func testEveryFactIsTraceable() throws {
        let file = try loadFile()
        for fact in file.facts {
            XCTAssertFalse(fact.text.trimmingCharacters(in: .whitespaces).isEmpty, "fact \(fact.id) has no text")
            // A price claim with no as-of date can outlive its data and become a false statement.
            XCTAssertNotNil(fact.asOf, "fact \(fact.id) has no asOf date")
        }
    }

    func testPriceInvariantsHold() throws {
        let file = try loadFile()
        for item in file.items {
            if let n = item.national, let lo = n.min, let mid = n.median, let hi = n.max {
                XCTAssertLessThanOrEqual(lo, mid, "\(item.id): national min above median")
                XCTAssertLessThanOrEqual(mid, hi, "\(item.id): national median above max")
            }
            for (state, s) in item.states ?? [:] {
                guard let lo = s.min, let mid = s.median, let hi = s.max else { continue }
                XCTAssertLessThanOrEqual(lo, mid, "\(item.id)/\(state): min above median — a 'cheapest' higher than the typical price is indefensible")
                XCTAssertLessThanOrEqual(mid, hi, "\(item.id)/\(state): median above max")
            }
        }
    }

    func testFactsAreNotShownAsMoreCertainThanTheyAre() throws {
        let file = try loadFile()
        for fact in file.facts where fact.confidence == "low" {
            // A low-confidence figure must not be phrased as a nationwide superlative.
            let t = fact.text.lowercased()
            let claimsNationwide = t.contains("in the country") || t.contains("nationwide") || t.contains("in america")
            XCTAssertFalse(claimsNationwide, "low-confidence fact \(fact.id) claims nationwide truth: \(fact.text)")
        }
    }
}

// ============================================================================
// Web-parity suite (added by QA).
//
// The product's claim is that the number is trustworthy, so the same query must
// give the same answer on cartworth.com and in the app. These tests assert the
// WEB behaviour, taken from /shared/units.js, match.js, deals.js and
// /src/normalize.js by RUNNING that JS — not by reading it.
//
// Every failure here is a live divergence between the two implementations.
// They go green when the Swift port is brought back in line with the web.
//
// REFERENCE IMPLEMENTATION: basket/shared/units.js, basket/shared/match.js,
// basket/shared/deals.js, plus basket/src/normalize.js and
// basket/src/adapters/flipp.js. When the two sides disagree, the JS wins and
// the Swift is changed to match. The only exception is a JS behaviour that is
// plainly a bug: then fix BOTH sides in the same change and keep
// `BASKET_DATA_DIR=/tmp/cw-port node --test 'test/*.test.js'` green. Never
// change one side alone to make a test pass.
// ============================================================================

final class WebParityTests: XCTestCase {

    // MARK: Match.normalize — apostrophes

    /// web normalize() maps `'` to a SPACE (it is simply not in the `[^a-z0-9%.\s-]` keep-set).
    /// Match.normalize deletes it instead, welding the halves into one token, which then gets
    /// mangled further by singular() ("joes" -> "jo", because it ends in "oes").
    func testApostropheNormalizationMatchesWeb() {
        XCTAssertEqual(Match.normalize("Trader Joe's Whole Milk"), "trader joe s whole milk")
        XCTAssertEqual(Match.tokens("Trader Joe's Whole Milk"), ["trader", "joe", "s", "whole", "milk"])
        XCTAssertEqual(Match.tokens("Land O'Lakes Salted Butter"), ["land", "o", "lake", "salted", "butter"])
        XCTAssertEqual(Match.normalize("Land O\u{2019}Lakes"), "land o lakes")
    }

    /// The token damage moves real products from "relevant" to "filtered out". Only products
    /// scoring >= Match.relevant feed the "cheapest per store" summary, so on the web these two
    /// win the comparison and in the app they are dropped from it entirely.
    func testApostropheBrandsStayRelevantLikeWeb() {
        let tj = Match.relevance(query: "trader joe milk", name: "Trader Joe's Whole Milk")
        XCTAssertEqual(tj, 0.8, accuracy: 0.0005, "web scores 0.80; app scores \(tj)")

        let lol = Match.relevance(query: "land o lakes butter", name: "Land O'Lakes Salted Butter")
        XCTAssertEqual(lol, 0.8, accuracy: 0.0005, "web scores 0.80; app scores \(lol)")
    }

    // MARK: ProductFactory — invented egg count

    /// ProductFactory.explicitCount has no counterpart anywhere in the web code (grep across
    /// src/ and shared/ finds nothing). It invents a per-egg unit price the website never
    /// computes, so "cheapest eggs" is decided on a different dimension in each client.
    func testEggCartonUnitPricesMatchWeb() {
        let eggs = ProductFactory.make(ProductInput(
            storeId: "aldi", id: "3",
            name: "Goldhen Free Range Large Grade A Brown Eggs - 12 Count",
            sizeText: "24 oz", price: 3.49))!
        // web: { dim: 'weight', unit: { weight: { perBase: 0.1454166…, est: false } } }
        XCTAssertEqual(eggs.dim, .weight)
        XCTAssertEqual(eggs.unitPrice(.weight)?.perBase ?? 0, 3.49 / 24, accuracy: 1e-9)
        XCTAssertNil(eggs.unitPrice(.count), "web computes no count unit price for this product")
    }

    /// With no sizeText the web produces a product with NO unit prices and dim == null.
    /// The app produces a count unit price and dim == .count, so the two clients disagree about
    /// which dimension the whole result set is compared in.
    func testEggCartonWithoutSizeTextMatchesWeb() {
        let dutch = ProductFactory.make(ProductInput(
            storeId: "wood", id: "4",
            name: "Dutch Farms 18 Grade A Large Eggs", price: 1.99))!
        // web: { dim: null, unit: {}, base: null }
        XCTAssertNil(dutch.dim, "web leaves dim null here")
        XCTAssertTrue(dutch.unit.isEmpty, "web produces no unit prices here; app has \(dutch.unit)")
    }

    // MARK: DealParser — branch order

    /// web tests /save \$N/ BEFORE /buy N,? save \$M/, so "Buy 3, Save $5" is a plain per-unit
    /// saving with no qty — which also makes `each` fall out as max(0, base - save).
    /// The app tests buy-save first, gets qty = 3, and leaves `each` nil.
    func testBuyNSaveMatchesWebBranchOrder() {
        let d = DealParser.parse("Buy 3, Save $5", basePrice: 4)!
        // web, after the "never claim an item is free" fix: { kind:'save', save:5 } with NO each,
        // because 4 - 5 is not a positive price. This assertion used to demand each == 0.
        XCTAssertEqual(d.kind, .save)
        XCTAssertNil(d.qty, "web leaves qty undefined here; app has \(String(describing: d.qty))")
        XCTAssertNil(d.each, "web publishes no sale price when the save exceeds the price")
        XCTAssertEqual(d.label, "Save $5")
    }

    /// web's multi-buy branch is an `else if` whose BODY is guarded by 1 < qty <= 20, so a match
    /// with an out-of-range qty consumes the if/else chain and the result is null. The app folds
    /// the range check into the pattern guard, so it falls through to the % and save branches and
    /// reports a discount the website does not.
    func testMultiBuyOutOfRangeMatchesWeb() {
        XCTAssertNil(DealParser.parse("1 for $3, 25% off"),
                     "web returns null; app returns \(String(describing: DealParser.parse("1 for $3, 25% off")?.kind))")
        XCTAssertNil(DealParser.parse("50 for $100 - 30% off"),
                     "web returns null; app returns \(String(describing: DealParser.parse("50 for $100 - 30% off")?.kind))")
    }

    /// web's dealLabel interpolates d.pct verbatim; DealTerms.label rounds it to an Int.
    func testFractionalPercentLabelMatchesWeb() {
        let d = DealParser.parse("12.5% off")!
        XCTAssertEqual(d.pct, 12.5)
        XCTAssertEqual(d.label, "12.5% off", "app renders \(d.label)")
    }

    // MARK: category keywords dropped in the port

    func testCategoryRulesMatchWeb() {
        // web RULES['Deli & Prepared'] contains `soup bar|hot bar`; the Swift port dropped it,
        // so this falls through to Pantry's `soup`.
        XCTAssertEqual(GroceryCategory.classify(name: "Hot Soup Bar"), .deli)
        // web RULES['Household'] contains `kingsford lighter`; the Swift port dropped it.
        XCTAssertEqual(GroceryCategory.classify(name: "Kingsford Lighter Fluid"), .household)
        // web RULES['Snacks & Candy'] contains `pirate's booty`; the Swift port dropped it.
        XCTAssertEqual(GroceryCategory.classify(name: "Pirate's Booty"), .snacks)
    }

    // MARK: tidyBrand

    /// web tidies brand per word-character run (/\w[\w']*/g) and keeps runs of <= 2 letters
    /// uppercase. The Swift port splits on spaces only and uses <= 3, so hyphenated and
    /// ampersand brands are lower-cased and three-letter brands are not.
    func testTidyBrandMatchesWeb() {
        XCTAssertEqual(ProductFactory.tidyBrand("H-E-B"), "H-E-B")
        XCTAssertEqual(ProductFactory.tidyBrand("IGA"), "Iga")
        XCTAssertEqual(ProductFactory.tidyBrand("A&W"), "A&W")
        // These two already agree, and pin the threshold that differs.
        XCTAssertEqual(ProductFactory.tidyBrand("ALDI"), "Aldi")
        XCTAssertEqual(ProductFactory.tidyBrand("TJ"), "TJ")
    }

    // MARK: refineChips numeric filter

    /// web skips a chip only when it matches /^\d+(\.\d+)?$/. The Swift port uses
    /// `Double(w) != nil`, which also swallows "nan", "inf", "infinity" and "1e3".
    /// NAN is a real infant-formula brand, so the app silently drops that refinement chip.
    func testRefineChipsNumericFilterMatchesWeb() {
        let names: [(name: String, brand: String?)] = [
            ("Nan Supreme Pro Infant Formula", nil),
            ("Nan Supreme Pro Powder Formula", nil),
            ("Enfamil Neuropro Formula", nil),
        ]
        let chips = Match.refineChips(query: "formula", names: names).map(\.chip)
        XCTAssertTrue(chips.contains("nan"), "web offers a \"nan\" chip; app chips are \(chips)")
        XCTAssertTrue(chips.contains("supreme"))
        // The mechanism, pinned so the cause is unambiguous:
        XCTAssertEqual(Double("nan")?.isNaN, true)
        XCTAssertNotNil(Double("infinity"))
    }
}

/// Free-tier metering.
final class UsageMeterTests: XCTestCase {
    private let dayKey = "usage.day"
    private let countKey = "usage.searches"
    private var savedDay: String?
    private var savedCount = 0

    override func setUp() {
        savedDay = UserDefaults.standard.string(forKey: dayKey)
        savedCount = UserDefaults.standard.integer(forKey: countKey)
    }

    override func tearDown() {
        if let savedDay { UserDefaults.standard.set(savedDay, forKey: dayKey) }
        else { UserDefaults.standard.removeObject(forKey: dayKey) }
        UserDefaults.standard.set(savedCount, forKey: countKey)
    }

    private var todayKey: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// rollover() used to zero the counter whenever the stored day string merely DIFFERED from
    /// today's, so moving the device clock in EITHER direction handed out a fresh allowance.
    ///
    /// The original version of this test could not tell the two directions apart: it simulated a
    /// clock change by writing a PAST day into the store, which is also exactly what a genuine
    /// midnight rollover looks like, so it demanded "no refill" for a case that must refill. Both
    /// directions are now asserted separately.
    @MainActor
    func testFreeSearchQuotaSurvivesDeviceDateChange() {
        let m = UsageMeter.shared
        UserDefaults.standard.set(todayKey, forKey: dayKey)
        UserDefaults.standard.set(UsageMeter.freeSearchesPerDay, forKey: countKey)
        XCTAssertEqual(m.remainingFreeSearches, 0, "precondition: today's quota is spent")
        XCTAssertFalse(m.canSearch())

        // Clock moved BACKWARDS (or the device crossed a date line westward): the stored day is
        // now in the future relative to "today". No refill, or the free tier is bypassable.
        UserDefaults.standard.set("2999-01-01", forKey: dayKey)
        XCTAssertEqual(m.remainingFreeSearches, 0,
                       "quota refilled after a backwards clock change — the free tier is bypassable")
        XCTAssertFalse(m.canSearch())
        XCTAssertEqual(UserDefaults.standard.string(forKey: dayKey), "2999-01-01",
                       "a future stored day must be left alone; rewriting it restores the bypass")
    }

    /// The other half: a real midnight must still refill, or a paying-nothing user is locked out
    /// permanently after their first three searches.
    @MainActor
    func testQuotaRefillsOnARealNewDay() {
        let m = UsageMeter.shared
        UserDefaults.standard.set("1999-01-01", forKey: dayKey)
        UserDefaults.standard.set(UsageMeter.freeSearchesPerDay, forKey: countKey)
        XCTAssertEqual(m.remainingFreeSearches, UsageMeter.freeSearchesPerDay,
                       "yesterday's spent quota was never refilled")
        XCTAssertTrue(m.canSearch())
        XCTAssertEqual(UserDefaults.standard.string(forKey: dayKey), todayKey)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: countKey), 0)
    }

    /// Same day, same allowance: rollover must not reset a partially used day.
    @MainActor
    func testSameDayIsNotReset() {
        let m = UsageMeter.shared
        UserDefaults.standard.set(todayKey, forKey: dayKey)
        UserDefaults.standard.set(1, forKey: countKey)
        XCTAssertEqual(m.remainingFreeSearches, UsageMeter.freeSearchesPerDay - 1)
        XCTAssertEqual(UserDefaults.standard.integer(forKey: countKey), 1)
    }
}

/// Multipack / fraction parsing. The web fixed these in shared/units.js (MULTI_RE now requires a
/// pack word, has a `(?<![\d.])` lookbehind, and excludes a bare "/" separator). The Swift port
/// still carries the pre-fix regexes, so it reads digits out of the middle of a decimal and
/// reads fractions as multipacks — both of which divide the unit price by an order of magnitude.
final class MultipackParityTests: XCTestCase {

    /// The exact case shared/units.js calls out in a comment: "without it '1.5-2 lb' parsed as
    /// five 2-lb packs and priced a chicken breast at 7 cents a pound."
    func testWeightRangeIsNotAMultipack() {
        let s = Units.parseSize("1.5-2 lb")
        // web: base 24 (1.5 lb), count 1
        XCTAssertEqual(s?.base, 24, "app read this as \(s?.count ?? 0) × \(s?.amount ?? 0) lb = \(s?.base ?? 0) oz")
        XCTAssertEqual(s?.count, 1)

        // A $10.49 package of chicken breast:
        let p = ProductFactory.make(ProductInput(storeId: "s", id: "1", name: "Boneless Skinless Chicken Breast", sizeText: "1.5-2 lb", price: 10.49))!
        let perLb = (p.unitPrice(.weight)?.perBase ?? 0) * 16
        XCTAssertEqual(perLb, 10.49 / 1.5, accuracy: 0.01, "app prices it at $\(perLb)/lb")
    }

    /// "3/4 lb" is a fraction, not three 4-lb packs.
    func testFractionIsNotAMultipack() {
        let s = Units.parseSize("3/4 lb")
        // web: base 12 (0.75 lb), count 1
        XCTAssertEqual(s?.base, 12, "app read this as \(s?.count ?? 0) × \(s?.amount ?? 0) lb = \(s?.base ?? 0) oz")
        XCTAssertEqual(s?.count, 1)
    }

    /// Mixed numbers.
    func testMixedNumberSize() {
        // web: base 24 (1.5 lb)
        XCTAssertEqual(Units.parseSize("1 1/2 lb")?.base, 24)
    }

    /// The count can follow the size: "12 fl oz, 12 Pack Cans".
    func testTrailingPackCount() {
        let s = Units.parseSize("12 fl oz, 12 Pack Cans")
        // web: base 144, count 12
        XCTAssertEqual(s?.base, 144, "app got \(s?.base ?? 0)")
        XCTAssertEqual(s?.count, 12)
    }
}

/// shared/deals.js now refuses to ever emit a computed price of $0 ("showing $0.00 would win every
/// comparison it appeared in"). DealParser still emits zero, and a zero unit price sorts first in
/// every "cheapest" view in the app.
final class ZeroPriceParityTests: XCTestCase {

    /// "Save $5" on a $4 item: web leaves `each` undefined, app computes max(0, 4 - 5) = $0.00.
    func testSaveBiggerThanPriceDoesNotBecomeFree() {
        let d = DealParser.parse("Save $5", basePrice: 4)!
        XCTAssertEqual(d.kind, .save)
        XCTAssertNil(d.each, "app computed each = \(String(describing: d.each)) — a free item")
    }

    /// "100% off" — web guards with `out.pct < 100`; the app multiplies straight through to $0.
    func testHundredPercentOffDoesNotBecomeFree() {
        let d = DealParser.parse("100% off", basePrice: 3.99)!
        XCTAssertNil(d.each, "app computed each = \(String(describing: d.each))")
    }

    /// "2/$0" — web nulls the whole multi deal when total isn't > 0.
    func testZeroTotalMultiBuyIsRejected() {
        let d = DealParser.parse("2/$0")
        XCTAssertNil(d, "app returned kind=\(String(describing: d?.kind)) each=\(String(describing: d?.each))")
    }

    /// shared/deals.js also reads "when you buy N" and "buy N or more" as a required quantity.
    /// Missing them means quoting a price the shopper cannot actually get.
    func testMustBuyAlternativePhrasings() {
        XCTAssertEqual(DealParser.parse("$2.99 when you buy 4")?.mustBuy, 4)
        XCTAssertEqual(DealParser.parse("$1.99 ea. buy 3 or more")?.mustBuy, 3)
    }
}

// ============================================================================
// Ported pricing-logic fixes (units, relevance, deal parsing, Flipp coupons).
//
// These mirror the JavaScript QA suites, case for case:
//   basket/test/qa-units-pricing.test.js     -> PortedUnitsTests
//   basket/test/qa-match-relevance.test.js   -> PortedMatchTests
//   basket/test/qa-deals-parsing.test.js     -> PortedDealsTests / PortedFlippCouponTests
//   basket/test/qa-compare-best-price.test.js-> PortedBestPriceTests
//
// REFERENCE IMPLEMENTATION: basket/shared/units.js, basket/shared/match.js,
// basket/shared/deals.js, plus basket/src/normalize.js and
// basket/src/adapters/flipp.js. The website runs those; the app runs the Swift
// ports in App/Core and App/Sources. The product's whole claim is that the
// price it shows is trustworthy, so the SAME product must give the SAME answer
// in both.
//
// When the two sides disagree the JS wins: change the Swift to match. The only
// exception is a JS behaviour that is plainly a bug, and then both sides change
// in the same commit and the JS suite
// (`BASKET_DATA_DIR=/tmp/cw-port node --test 'test/*.test.js'`) stays green.
// Never change one side alone to make a test pass.
//
// The "control" cases are as important as the defect cases. They are what prove
// a fix did not over-correct; the match controls in particular assert that real
// products are still accepted.
// ============================================================================

final class PortedUnitsTests: XCTestCase {
    private func size(_ s: String?) -> ParsedSize? { Units.parseSize(s) }
    private func perLb(_ p: Product) -> Double? { p.unitPrice(.weight).map { $0.perBase * 16 } }

    // MARK: FIX 1 + FIX 2 + FIX 4 — a weight RANGE is not a multi-pack

    /// FIX 2: the multi-pack count may not be digits lifted out of a decimal. Without the
    /// `(?<![\d.])` lookbehind "1.5-2 lb" parsed as five 2-lb packs.
    func testWeightRangeWithDecimalIsOnePackage() {
        let s = size("1.5-2 lb")
        XCTAssertEqual(s?.count, 1, "parsed as \(s?.count ?? 0) packs")
        XCTAssertEqual(s?.base, 24)
        XCTAssertLessThanOrEqual(s?.base ?? .infinity, 32, "2 lb is 32 oz; anything above is a blow-up")
    }

    func testDescendingLikeRangeIsNotNinetyThreePounds() {
        let s = Units.parseSize("0.75-1.25 lb")
        XCTAssertEqual(s?.base, 12)
        XCTAssertLessThanOrEqual(s?.base ?? .infinity, 20, "absurd for a 0.75-1.25 lb tray")
    }

    /// The user-visible damage: a 7-cents-a-pound chicken breast.
    func testRangeBlowupDoesNotFakeACheapChickenBreast() {
        let p = ProductFactory.make(ProductInput(
            storeId: "mariano", id: "m1",
            name: "Perdue Boneless Skinless Chicken Breast", sizeText: "0.75-1.25 lb", price: 6.49))!
        XCTAssertGreaterThan(perLb(p) ?? 0, 3, "chicken breast priced at $\(perLb(p) ?? 0)/lb, size shown as \"\(p.size)\"")
    }

    /// FIX 4: a dash-joined pair of numbers followed by a unit is ALWAYS a range, whichever side
    /// is larger. (control in the JS suite)
    func testRangesWithoutADecimalPoint() {
        for (text, maxOz) in [("12.2-14.4 oz", 14.4), ("10-15 oz", 15.0), ("1-2 lb", 32.0), ("2 to 3 lb", 48.0)] {
            let s = Units.parseSize(text)
            XCTAssertEqual(s?.count, 1, "\(text) -> count \(s?.count ?? -1)")
            XCTAssertLessThanOrEqual(s?.base ?? .infinity, maxOz, "\(text) -> \(s?.base ?? -1) oz")
            XCTAssertEqual(s?.range, true, "\(text) should be flagged as a range")
        }
    }

    // MARK: FIX 3 — a bare "/" is a fraction, not a multi-pack separator

    func testFractionIsNotAMultipack() {
        XCTAssertEqual(Units.parseSize("3/4 lb")?.base, 12)
        XCTAssertEqual(Units.parseSize("3/4 lb")?.count, 1)
    }

    func testFractionsWithNumeratorOneStillParse() {
        XCTAssertEqual(Units.parseSize("1/2 gal")?.base, 64)
        XCTAssertEqual(Units.parseSize("1/4 lb")?.base, 4)
    }

    /// Slash-separated multipacks still work through the pack-word branch.
    func testSlashSeparatedMultipackStillWorks() {
        XCTAssertEqual(Units.parseSize("12 pk / 12 fl oz")?.base, 144)
        XCTAssertEqual(Units.parseSize("12 pk / 12 fl oz")?.count, 12)
    }

    // MARK: FIX 1 (mixed numbers)

    func testMixedFractionIsNotTruncated() {
        XCTAssertEqual(Units.parseNumber("1 1/2"), 1.5, "parseNumber itself is correct")
        XCTAssertEqual(Units.parseSize("1 1/2 lb")?.base, 24, "a third of the package would be lost")
    }

    // MARK: FIX 5 — spelled-out fractions

    func testSpelledOutHalfGallon() {
        let s = Units.parseSize("half gallon")
        XCTAssertNotNil(s, "\"half gallon\" did not parse, so the item drops out of every comparison")
        XCTAssertEqual(s?.base, 64)
    }

    func testSpelledOutSizeInAProductName() {
        let p = ProductFactory.make(ProductInput(
            storeId: "a", id: "1", name: "Organic Valley Whole Milk, half gallon", price: 4.99))!
        XCTAssertNotNil(p.unitPrice(.volume), "no volume unit price; dim=\(String(describing: p.dim)) base=\(String(describing: p.base))")
    }

    func testOtherSpelledOutFractions() {
        XCTAssertEqual(Units.parseSize("quarter pound")?.base, 4)
        XCTAssertEqual(Units.parseSize("a dozen")?.base, 12)
        XCTAssertEqual(Units.parseSize("half-dozen")?.base, 6)
        XCTAssertEqual(Units.parseSize("half dozen")?.base, 6)
        // The three-quarter rule runs BEFORE the quarter rule, so the quarter rule cannot fire
        // inside "three-quarter" and turn it into "three-0.25 pound".
        XCTAssertEqual(Units.parseSize("three-quarter pound")?.base, 12)
        XCTAssertEqual(Units.parseSize("three quarter pound")?.base, 12)
        XCTAssertEqual(Units.parseSize("three-quarters pound")?.base, 12)
    }

    // MARK: FIX 6 + FIX 7 — the pack count may come AFTER the size, across comma segments

    func testTrailingPackCountKeepsTheVolume() {
        let s = Units.sizeFromName("Coca-Cola Soda Pop, 12 fl oz, 12 Pack Cans")
        XCTAssertEqual(s?.dim, .volume, "the 12 fl oz was discarded")
        XCTAssertEqual(s?.base, 144)
    }

    func testTrailingCountKeepsTheWeight() {
        let s = Units.sizeFromName("Chobani Greek Yogurt Cups, 5.3 oz, 12 Count")
        XCTAssertEqual(s?.dim, .weight)
        XCTAssertEqual(s?.base, 63.6)
    }

    /// Round-3 price check: nine Tillamook slices in an 8 oz pack took Chicago's cheddar headline
    /// read as nine packs. Mirrors DEFECT P21 in test/qa-pricing-round2.test.js.
    func testPieceCountAfterAWeightIsThePackage() {
        XCTAssertEqual(Units.sizeFromName("Tillamook Farmstyle Medium Cheddar Cheese Slices, 8oz, 9ct")?.base, 8)
        XCTAssertEqual(Units.sizeFromName("Ferrero Rocher, Milk Chocolate Hazelnut Candy, 21.2 oz, 48 Count")?.base, 21.2)
        XCTAssertEqual(Units.sizeFromName("Tillamook Medium Cheddar Cheese Snack Portions, 0.75oz, 10ct")?.base, 7.5)
        XCTAssertEqual(Units.sizeFromName("Kerrygold Pure Irish Butter, Salted, 8 oz, 4-count")?.base, 32)
    }

    /// The hyphenated leading form: "12-count 5.3 oz cups".
    func testHyphenatedLeadingCount() {
        let s = Units.parseSize("12-count 5.3 oz cups")
        XCTAssertEqual(s?.dim, .weight, "the 5.3 oz was discarded")
        XCTAssertEqual(s?.base, 63.6)
    }

    /// Two stores listing the same 12-pack two different ways must land in the same dimension,
    /// otherwise one of them is silently dropped from the comparison.
    func testIdenticalTwelvePacksShareADimension() {
        let a = ProductFactory.make(ProductInput(storeId: "a", id: "1", name: "Coca-Cola Soda Pop, 12 fl oz, 12 Pack Cans", price: 8.99))!
        let b = ProductFactory.make(ProductInput(storeId: "b", id: "2", name: "Coca-Cola Cans", sizeText: "12 pk, 12 fl oz", price: 8.49))!
        XCTAssertEqual(a.dim, b.dim, "store A dim=\(String(describing: a.dim)) vs store B dim=\(String(describing: b.dim)) — not comparable")
    }

    /// control: the unambiguous form was always right and must stay right.
    func testUnambiguousMultipackForm() {
        XCTAssertEqual(Units.parseSize("12 x 5.3 oz")?.base, 63.6)
        XCTAssertEqual(Units.parseSize("12 x 12 fl oz")?.base, 144)
        XCTAssertEqual(Units.parseSize("6 ct, 16.9 fl oz")?.base, 101.4)
        XCTAssertEqual(Units.parseSize("12pk 12oz")?.base, 144)
    }

    // MARK: FIX 10 — liquid coercion

    func testChocolateMilkCoercesLikePlainMilk() {
        let plain = Units.coerceLiquid(Units.parseSize("64 oz"), name: "Prairie Farms Whole Milk")
        let choc = Units.coerceLiquid(Units.parseSize("64 oz"), name: "TruMoo Chocolate Milk")
        XCTAssertEqual(plain?.dim, .volume, "sanity: plain milk coerces")
        XCTAssertEqual(choc?.dim, .volume, "chocolate milk stayed in \(String(describing: choc?.dim)) — flavour words must not veto")
    }

    func testPopTartsAreNotALiquid() {
        let s = Units.coerceLiquid(Units.parseSize("13.5 oz"), name: "Pop-Tarts Frosted Strawberry Toaster Pastries")
        XCTAssertEqual(s?.dim, .weight, "toaster pastries priced per fl oz")
    }

    func testCannedSolidsAreNetWeight() {
        for name in ["Del Monte Whole Kernel Corn Can", "Libby's 100% Pure Pumpkin Can"] {
            let s = Units.coerceLiquid(Units.parseSize("15 oz"), name: name)
            XCTAssertEqual(s?.dim, .weight, "\(name) — \"can\" alone must not trigger the liquid rule")
        }
        // Fish is sold by net weight even when the label says "in water".
        XCTAssertEqual(Units.coerceLiquid(Units.parseSize("5 oz"), name: "StarKist Chunk Light Tuna in Water")?.dim, .weight)
        XCTAssertEqual(Units.coerceLiquid(Units.parseSize("14.75 oz"), name: "Wild Alaskan Pink Salmon in Water Can")?.dim, .weight)
    }

    /// A container word only counts when a real drink word appears too.
    func testContainerWordAloneIsNotALiquid() {
        XCTAssertFalse(Units.looksLiquid("Sprite Cans"), "\"cans\" alone must not imply a liquid")
        XCTAssertTrue(Units.looksLiquid("Coca-Cola 12 pk Cans"))
        XCTAssertTrue(Units.looksLiquid("Prairie Farms Whole Milk"))
        XCTAssertFalse(Units.looksLiquid("Pop-Tarts Frosted Strawberry Toaster Pastries"))
    }

    /// control: beer in "12 oz cans" really is fluid ounces, and yogurt/beef are not.
    func testLiquidCoercionControls() {
        XCTAssertEqual(Units.coerceLiquid(Units.parseSize("12 pk., 12 oz. Bottles or Cans"), name: "Beer 12 pk., 12 oz. Bottles or Cans")?.dim, .volume)
        XCTAssertEqual(Units.coerceLiquid(Units.parseSize("5.3 Oz"), name: "Plain Whole Milk Greek Yogurt")?.dim, .weight)
        XCTAssertEqual(Units.coerceLiquid(Units.parseSize("16 oz"), name: "Ground Beef")?.dim, .weight)
    }

    // MARK: FIX 8 — a milligram figure is a dose, not a package

    func testMilligramDoseIsNotAPackageSize() {
        XCTAssertNil(Units.parseSize("1 mg"), "\"1 mg\" must not be read as a package size at all")
        XCTAssertNil(Units.parseSize("25 mg"))
        let p = ProductFactory.make(ProductInput(storeId: "x", id: "1", name: "Nature Made Vitamin D3", sizeText: "25 mg", price: 12.99))!
        XCTAssertNil(perLb(p), "priced per lb from a dose: $\(perLb(p) ?? 0)/lb")
        XCTAssertEqual(p.price, 12.99, "the item lost its price entirely")
        // The guard covers the multi-pack branch too: "2 x 500 mg" is two doses, not a package.
        XCTAssertNil(Units.parseSize("2 x 500 mg"))
        XCTAssertNil(Units.parseSize("2 pk 500 mg"))
        // and it must not swallow a real multi-pack of a real package
        XCTAssertEqual(Units.parseSize("12 x 5.3 oz")?.base, 63.6)
        XCTAssertEqual(Units.parseSize("2 x 5 g")?.base ?? 0, 0.3527, accuracy: 1e-6)
    }

    /// Real small packages must still parse: spice jars, yeast packets, loose saffron.
    func testSmallRealPackagesStillParse() {
        XCTAssertEqual(Units.parseSize("0.5 oz")?.base, 0.5)
        XCTAssertGreaterThan(Units.parseSize("7 g")?.base ?? 0, 0, "a 7 g yeast packet is a real package")
        XCTAssertGreaterThan(Units.parseSize("500 g")?.base ?? 0, 0)
        XCTAssertEqual(Units.parseSize("3 g")?.base ?? 0, 0.1058, accuracy: 1e-6, "3 g is the cut-off and must parse")
        XCTAssertNil(Units.parseSize("2.9 g"), "below 3 g is a dose")
    }

    // MARK: FIX 9 — rounding never collapses a small value to zero

    func testTinyValuesSurviveRounding() {
        let s = Units.parseSize("0.01 ml")
        XCTAssertEqual(s?.base ?? 0, 0.000338140227, accuracy: 1e-12, "rounding to 4 dp would make this 0 and drop the item")
        XCTAssertGreaterThan(s?.base ?? 0, 0)
    }

    // MARK: controls — numeric edge cases

    func testZeroAndJunkSizesNeverDivideByZero() {
        for bad in ["0 oz", "0.0 oz", "", "   ", "12", "family size", "sold by weight"] {
            XCTAssertNil(Units.parseSize(bad), "\"\(bad)\" should not parse")
        }
        XCTAssertNil(Units.parseSize(nil))
        let p = ProductFactory.make(ProductInput(storeId: "a", id: "1", name: "Mystery Item", sizeText: "0 oz", price: 4.99))!
        XCTAssertTrue(p.unit.isEmpty, "no unit prices for a zero size, got \(p.unit)")
    }

    func testUnitPricesAreNeverInfiniteOrNegative() {
        let inputs: [ProductInput] = [
            ProductInput(storeId: "a", id: "1", name: "Thing", sizeText: "16 oz", price: 0),
            ProductInput(storeId: "a", id: "2", name: "Thing", sizeText: nil, price: 4.99),
            ProductInput(storeId: "a", id: "3", name: "Thing", sizeText: "0 oz", price: 4.99),
            ProductInput(storeId: "a", id: "4", name: "Thing", sizeText: "1000000 oz", price: 4.99),
            ProductInput(storeId: "a", id: "5", name: "Thing", sizeText: "per lb", price: 4.99),
            ProductInput(storeId: "a", id: "6", name: "Thing", sizeText: "25 mg", price: 4.99),
        ]
        for input in inputs {
            guard let p = ProductFactory.make(input) else { continue }
            for (dim, u) in p.unit {
                XCTAssertTrue(u.perBase.isFinite, "\(dim).perBase = \(u.perBase) for \(input.sizeText ?? "nil")")
                XCTAssertGreaterThanOrEqual(u.perBase, 0, "\(dim).perBase negative")
            }
        }
    }

    func testOrangeJuiceAllComparesInFluidOunces() {
        for (name, sizeText, price, expected) in [
            ("Simply Orange Juice Pulp Free", "64 oz", 5.49, 0.0858),
            ("Tropicana Pure Premium Orange Juice", "59 fl oz", 4.99, 0.0846),
            ("Great Value Orange Juice", "1 gal", 7.98, 0.0623),
        ] {
            let p = ProductFactory.make(ProductInput(storeId: "a", id: name, name: name, sizeText: sizeText, price: price))!
            XCTAssertEqual(p.dim, .volume, "\(name) -> \(String(describing: p.dim))")
            XCTAssertEqual(p.unitPrice(.volume)?.perBase ?? 0, expected, accuracy: 0.001, name)
        }
    }

    func testMetricSizesConvert() {
        XCTAssertEqual(Units.parseSize("750 mL")?.base ?? 0, 25.36, accuracy: 0.01)
        XCTAssertEqual(Units.parseSize("1 L")?.base ?? 0, 33.814, accuracy: 0.001)
        XCTAssertEqual(Units.parseSize("500 g")?.base ?? 0, 17.637, accuracy: 0.001)
        XCTAssertEqual(Units.parseSize("1 kg")?.base ?? 0, 35.274, accuracy: 0.001)
    }

    func testEggsDozenAndCount() {
        XCTAssertEqual(Units.parseSize("1 dozen")?.base, 12)
        XCTAssertEqual(Units.parseSize("2 dozen")?.base, 24)
        XCTAssertEqual(Units.parseSize("18 ct")?.base, 18)
        XCTAssertEqual(Units.sizeFromName("Eggs Large 12ct")?.base, 12)
    }

    func testPerPoundAndEachAreDistinguished() {
        XCTAssertEqual(Units.parseSize("per lb")?.perWeight, true)
        XCTAssertEqual(Units.parseSize("/lb")?.perWeight, true)
        XCTAssertEqual(Units.parseSize("each")?.base, 1)
        XCTAssertEqual(Units.parseSize("each")?.dim, .count)
    }

    // MARK: warehouse-club case pricing — mirrors the "live:" cases in test/qa-units-pricing.test.js
    //
    // Warehouse clubs state the size of ONE unit and charge for a CASE. Costco lists
    // "…, Half Gallon, 3-count" with sizeText "64 fl oz" at $14.92. Taking the stated size at face
    // value priced that milk at $29.84/gal instead of $9.95, and a single outlier that large also
    // flattens the per-store bar chart so every honest price renders as an identical stub.
    // Found in live Costco results, not by inspection.

    func testCasePriceIsDividedByTheCaseNotByOneUnit() {
        let p = ProductFactory.make(ProductInput(
            storeId: "costco", id: "c1",
            name: "Kirkland Signature Ultra Filtered 2% Lactose Free Milk, Half Gallon, 3-count",
            sizeText: "64 fl oz", price: 14.92))!
        let perGal = (p.unitPrice(.volume)?.perBase ?? 0) * 128
        XCTAssertGreaterThan(perGal, 9, "$\(perGal)/gal — the case price was divided by one bottle")
        XCTAssertLessThan(perGal, 11, "$\(perGal)/gal — the case price was divided by one bottle")
        XCTAssertEqual(p.size, "3 × 0.5 gal")
    }

    func testSizeTextOfEachMustNotBeatARealSizeInTheName() {
        let p = ProductFactory.make(ProductInput(
            storeId: "costco", id: "c2", name: "Kirkland Signature Whole Milk, 1 gal",
            sizeText: "each", price: 2.97))!
        XCTAssertNotNil(p.unitPrice(.volume), "no unit price at all, so it never enters the comparison")
        XCTAssertEqual((p.unitPrice(.volume)?.perBase ?? 0) * 128, 2.97, accuracy: 0.01)
    }

    /// control: a stated size still wins when the name adds nothing.
    func testStatedSizeStillWinsWhenTheNameAddsNothing() {
        let p = ProductFactory.make(ProductInput(
            storeId: "aldi", id: "a1", name: "Friendly Farms Whole Milk",
            sizeText: "1 gal", price: 2.42))!
        XCTAssertEqual((p.unitPrice(.volume)?.perBase ?? 0) * 128, 2.42, accuracy: 0.01)
        // And a hyphenated pack count in the name is read as a pack, not a bare count.
        let q = ProductFactory.make(ProductInput(
            storeId: "costco", id: "c3", name: "Kirkland Water, 16.9 fl oz, 40-count",
            sizeText: "each", price: 4.99))!
        XCTAssertLessThan((q.unitPrice(.volume)?.perBase ?? 0) * 676, 5.01)
    }
}

final class PortedMatchTests: XCTestCase {
    private func score(_ q: String, _ name: String, _ brand: String = "") -> Double {
        Match.relevance(query: q, name: name, brand: brand)
    }

    private func rejects(_ q: String, _ name: String, _ brand: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let s = score(q, name, brand)
        XCTAssertLessThan(s, Match.relevant, "\"\(q)\" vs \"\(brand) \(name)\" scored \(s) — trap accepted", file: file, line: line)
    }

    private func matches(_ q: String, _ name: String, _ brand: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let s = score(q, name, brand)
        XCTAssertGreaterThanOrEqual(s, Match.relevant, "\"\(q)\" vs \"\(brand) \(name)\" scored \(s) — real match rejected", file: file, line: line)
    }

    // MARK: FIX 11 + FIX 12 — trap nouns are counted on BOTH sides of the head noun

    func testPeanutButterDoesNotMatchButter() {
        rejects("butter", "Jif Creamy Peanut Butter", "Jif")
    }

    func testButterLettuceDoesNotMatchButter() {
        rejects("butter", "Organic Butter Lettuce", "Earthbound")
    }

    func testCreamCheeseDoesNotMatchCheese() {
        rejects("cheese", "Philadelphia Original Cream Cheese", "Philadelphia")
    }

    func testMorePreHeadTraps() {
        rejects("cheese", "Kraft Macaroni & Cheese Dinner", "Kraft")
        rejects("beef", "Better Than Bouillon Beef Base", "Better Than Bouillon")
        rejects("beef", "Hormel Beef Chili with Beans", "Hormel")
    }

    // MARK: FIX 13 — ALT_BASE and MILD penalties are position-independent

    func testWordOrderDoesNotChangeTheScore() {
        let after = score("orange juice", "Orange Juice Concentrate Frozen", "Minute Maid")
        let before = score("orange juice", "Frozen Orange Juice Concentrate", "Minute Maid")
        XCTAssertEqual(after, before, accuracy: 0.05,
                       "word order changes the score: \"...Concentrate Frozen\"=\(after) vs \"Frozen Orange Juice...\"=\(before)")
        XCTAssertLessThan(after, Match.relevant, "concentrate is not comparable per fl oz with ready-to-drink juice")
    }

    // MARK: controls — traps that were already rejected must stay rejected

    func testKnownTrapsStillRejected() {
        rejects("milk", "Hershey's Milk Chocolate Bar", "Hershey's")
        rejects("milk", "TruMoo Chocolate Milk", "TruMoo")
        rejects("milk", "Chobani Greek Yogurt made with Whole Milk", "Chobani")
        rejects("milk", "Milk-Bone Original Dog Treats", "Milk-Bone")
        rejects("milk", "Thai Kitchen Coconut Milk", "Thai Kitchen")
        rejects("chicken", "Swanson Chicken Broth", "Swanson")
        rejects("beef", "Jack Link's Beef Jerky Original", "Jack Link's")
    }

    func testNewTrapsCorrectlyRejected() {
        rejects("milk", "Silk Almond Milk Unsweetened", "Silk")
        rejects("milk", "Nesquik Strawberry Milk", "Nesquik")
        rejects("milk", "Carnation Evaporated Milk", "Carnation")
        rejects("milk", "Eagle Brand Sweetened Condensed Milk", "Eagle Brand")
        rejects("butter", "Butterball Turkey Breast", "Butterball")
        rejects("butter", "Kodiak Buttermilk Power Cakes Flapjack Mix", "Kodiak")
        rejects("butter", "Butter Flavored Cooking Spray", "Pam")
        rejects("cheese", "Cheez-It Baked Snack Crackers", "Cheez-It")
        rejects("cheese", "Cheetos Crunchy Cheese Flavored Snacks", "Cheetos")
        rejects("chicken", "Tyson Chicken Nuggets Frozen", "Tyson")
        rejects("chicken", "Banquet Chicken Pot Pie", "Banquet")
        rejects("eggs", "Eggo Homestyle Waffles", "Eggo")
        rejects("eggs", "Barilla Egg Noodles", "Barilla")
        rejects("eggs", "Cadbury Creme Eggs Candy", "Cadbury")
        rejects("bread", "Progresso Italian Style Bread Crumbs", "Progresso")
        rejects("bread", "Pepperidge Farm Banana Bread")
        rejects("rice", "Rice Krispies Cereal", "Kellogg's")
        rejects("water", "Gatorade Thirst Quencher", "Gatorade")
        rejects("coffee", "Coffee mate French Vanilla Creamer", "Coffee mate")
        rejects("tomatoes", "Hunt's Tomato Sauce", "Hunt's")
        rejects("potatoes", "Lay's Classic Potato Chips", "Lay's")
        rejects("apples", "Mott's Apple Sauce Cups", "Mott's")
        rejects("onions", "Funyuns Onion Flavored Rings", "Funyuns")
        rejects("salmon", "Purina Fancy Feast Salmon Cat Food", "Purina")
        rejects("bacon", "Bacon Bits Salad Topping", "Hormel")
        rejects("sugar", "Sugar Free Red Bull Energy Drink", "Red Bull")
        rejects("flour", "Bob's Red Mill Almond Flour", "Bob's Red Mill")
        rejects("yogurt", "Yoplait Original Strawberry Yogurt", "Yoplait")
    }

    /// The controls that matter most: every one of these is a real product a shopper searched for.
    /// A trap fix that also rejects these has made the app worse, not better.
    func testRealMatchesAreStillAccepted() {
        matches("milk", "Whole Milk", "Prairie Farms")
        matches("milk", "Organic Valley Whole Milk, Half Gallon", "Organic Valley")
        matches("milk", "Fairlife 2% Reduced Fat Ultra-Filtered Milk", "Fairlife")
        matches("milk", "Lactaid Lactose Free Whole Milk", "Lactaid")
        matches("butter", "Land O Lakes Salted Butter Sticks", "Land O Lakes")
        matches("butter", "Kerrygold Pure Irish Butter", "Kerrygold")
        matches("cheese", "Tillamook Medium Cheddar Cheese Block", "Tillamook")
        matches("cheese", "Kraft Shredded Mozzarella Cheese", "Kraft")
        matches("chicken", "Boneless Skinless Chicken Breast", "Perdue")
        matches("chicken breast", "Boneless Skinless Chicken Breasts Value Pack", "Tyson")
        matches("beef", "Ground Beef 80/20", "Open Nature")
        matches("ground beef", "Ground Beef Chuck 80% Lean")
        matches("eggs", "Large Grade A Eggs, 12 ct", "Lucerne")
        matches("eggs", "Eggland's Best Cage Free Large White Eggs", "Eggland's Best")
        matches("orange juice", "Tropicana Pure Premium Orange Juice No Pulp", "Tropicana")
        matches("bananas", "Bananas")
        matches("greek yogurt", "Chobani Non-Fat Greek Yogurt Plain", "Chobani")
        matches("rice", "Uncle Ben's Ready Rice Original", "Uncle Ben's")
        matches("water", "Poland Spring Natural Spring Water", "Poland Spring")
        matches("coffee", "Starbucks Pike Place Roast Ground Coffee", "Starbucks")
        matches("tomatoes", "Roma Tomatoes")
        matches("potatoes", "Russet Potatoes 5 lb Bag")
        matches("apples", "Honeycrisp Apples")
        matches("onions", "Yellow Onions 3 lb")
        matches("salmon", "Salmon Fillet Atlantic Fresh")
        matches("bacon", "Oscar Mayer Center Cut Bacon", "Oscar Mayer")
        matches("sugar", "Domino Granulated Sugar", "Domino")
        matches("flour", "Gold Medal All Purpose Flour", "Gold Medal")
        matches("yogurt", "Stonyfield Organic Whole Milk Plain Yogurt", "Stonyfield")
        matches("half and half", "Land O Lakes Half & Half", "Land O Lakes")
        matches("heavy cream", "Heavy Whipping Cream", "Horizon")
        matches("sour cream", "Daisy Pure & Natural Sour Cream", "Daisy")
        // Every new trap word is guarded by "not in the query", so these still work:
        matches("cream cheese", "Philadelphia Original Cream Cheese", "Philadelphia")
        matches("peanut butter", "Jif Creamy Peanut Butter", "Jif")
        matches("toilet paper", "Charmin Ultra Soft Toilet Paper", "Charmin")
        matches("paper towels", "Bounty Select-A-Size Paper Towels", "Bounty")
    }

    // Shellfish traps, mirroring test/qa-match-relevance.test.js.
    func testShellfishDishesDoNotAnswerTheirSauce() {
        rejects("butter", "Garlic Butter Mussels", "Kirkland Signature")
        rejects("butter", "Butter Garlic Clams", "Trader Joe\u{2019}s")
        rejects("butter", "Lemon Butter Squid Rings")
        rejects("garlic", "Garlic Octopus Salad")
        rejects("crackers", "Oyster Crackers", "Nabisco")
    }

    func testOysterMushroomsAndShellfishStillMatchThemselves() {
        matches("mushrooms", "King Oyster Mushrooms")
        matches("mushrooms", "Organic Oyster Mushrooms", "Wegmans")
        matches("clams", "Chopped Clams", "Bumble Bee")
        matches("oysters", "Fancy Whole Oysters", "Crown Prince")
        matches("mussels", "Fresh Mussels")
    }

    // Wine named after a food, mirroring test/qa-match-relevance.test.js. PriceSearch.ads keeps a
    // flyer item at relevance >= 0.4, so the wine must fall under that.
    func testWineNamedAfterAFoodIsNotAnAdMatch() {
        XCTAssertLessThan(score("butter", "Butter Chardonnay", ""), 0.4)
        XCTAssertLessThan(score("noir", "Meiomi Pinot Noir", ""), 0.4)
        matches("chardonnay", "Kendall-Jackson Vintner\u{2019}s Reserve Chardonnay")
        matches("pinot noir", "Meiomi Pinot Noir")
        matches("butter", "Truly Grass Fed Butter")
    }
}

final class PortedDealsTests: XCTestCase {

    // MARK: FIX 14 — a deal carrying only a must-buy requirement is not discarded

    func testMustBuyOnlyDealSurvives() {
        let d = DealParser.parse("must buy 2 or pay $3.49 ea", basePrice: 2.99)
        XCTAssertNotNil(d, "the must-buy requirement is silently lost")
        XCTAssertEqual(d?.mustBuy, 2)
    }

    func testBareMustBuySurvives() {
        let d = DealParser.parse("MUST BUY 4", basePrice: 3.99)
        XCTAssertNotNil(d)
        XCTAssertEqual(d?.mustBuy, 4)
    }

    // MARK: FIX 15 — the other two must-buy phrasings

    func testWhenYouBuyIsRecognised() {
        let d = DealParser.parse("$3.99 ea when you buy 4", basePrice: 3.99)
        XCTAssertNotNil(d, "\"when you buy 4\" is unparsed")
        XCTAssertEqual(d?.mustBuy ?? d?.qty, 4)
    }

    func testBuyNOrMoreIsRecognised() {
        XCTAssertEqual(DealParser.parse("$1.99 ea. buy 3 or more")?.mustBuy, 3)
    }

    // MARK: FIX 16 — "$1.00 off 2"

    func testDollarOffWithRequiredCount() {
        let d = DealParser.parse("$1.00 off 2", basePrice: 3.49)
        XCTAssertNotNil(d)
        XCTAssertEqual(d?.kind, .save)
        XCTAssertEqual(d?.save, 1)
        XCTAssertEqual(d?.mustBuy, 2)
        XCTAssertEqual(d?.each, 2.49)
    }

    // MARK: FIX 17 — circular coupon form "$2 OFF (2)" / "75¢ OFF (1)"

    func testParenthesisedBuyCountIsNotPartOfTheDiscount() {
        for (text, save, mustBuy) in [("$2 OFF (2)", 2.0, 2), ("75¢ OFF (1)", 0.75, 0),
                                      ("50¢ OFF (2)", 0.5, 2), ("$1 OFF (3)", 1.0, 3),
                                      ("$3 OFF (4)", 3.0, 4), ("$1.00 OFF (2)", 1.0, 2),
                                      ("$1.50 OFF (1)", 1.5, 0)] {
            let d = DealParser.parse(text)
            XCTAssertEqual(d?.kind, .save, text)
            XCTAssertEqual(d?.save ?? -1, save, accuracy: 0.005, "\(text) -> save \(String(describing: d?.save))")
            XCTAssertEqual(d?.mustBuy ?? 0, mustBuy, "\(text) -> mustBuy \(String(describing: d?.mustBuy))")
            XCTAssertEqual(d?.needsCoupon, true, "\(text) is a coupon")
        }
    }

    // MARK: FIX 18 — never claim an item is free

    /// `each` is either a real positive price or nil, and never 0 or negative.
    private func assertEachIsSane(_ d: DealTerms?, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(d, "\(label): no deal parsed", file: file, line: line)
        guard let each = d?.each else { return }
        XCTAssertGreaterThan(each, 0, "\(label): each = \(each) claims the item is free", file: file, line: line)
    }

    func testSaveLargerThanPriceIsNotFree() {
        assertEachIsSane(DealParser.parse("Save $2.00", basePrice: 1.99), "\"Save $2.00\" on $1.99")
        assertEachIsSane(DealParser.parse("Save $5.00", basePrice: 1.99), "\"Save $5.00\" on $1.99")
        assertEachIsSane(DealParser.parse("save $3.49", basePrice: 3.49), "\"save $3.49\" on $3.49")
        // A save that genuinely fits still produces a price.
        XCTAssertEqual(DealParser.parse("Save $1.00", basePrice: 3.49)?.each, 2.49)
    }

    func testHundredPercentOffIsNotFree() {
        assertEachIsSane(DealParser.parse("100% off", basePrice: 3.49), "100% off")
        XCTAssertEqual(DealParser.parse("25% off", basePrice: 4.00)?.each, 3)
    }

    func testMultiBuyForZeroIsNotFree() {
        let d = DealParser.parse("2 for $0")
        XCTAssertTrue(d == nil || (d?.each ?? 1) > 0, "each = \(String(describing: d?.each))")
        XCTAssertEqual(DealParser.parse("2 for $5")?.each, 2.5)
    }

    // MARK: controls

    func testMultiBuyForms() {
        for text in ["2 for $5", "2/$5"] {
            let d = DealParser.parse(text, basePrice: 3.49)
            XCTAssertEqual(d?.kind, .multi, text)
            XCTAssertEqual(d?.qty, 2, text)
            XCTAssertEqual(d?.total, 5, text)
            XCTAssertEqual(d?.each, 2.5, text)
        }
        let ten = DealParser.parse("10/$10")
        XCTAssertEqual(ten?.qty, 10)
        XCTAssertEqual(ten?.each, 1)
        XCTAssertEqual(DealParser.parse("3 for $12")?.label, "3 for $12")
    }

    func testBogoAndBuyXGetY() {
        XCTAssertEqual(DealParser.parse("BOGO", basePrice: 4.99)?.kind, .bogo)
        XCTAssertEqual(DealParser.parse("Buy One Get One Free", basePrice: 4.99)?.each, 2.5)
        XCTAssertEqual(DealParser.parse("B1G1", basePrice: 4.99)?.pct, 50)
        let b2g1 = DealParser.parse("Buy 2 Get 1 Free", basePrice: 4.99)
        XCTAssertEqual(b2g1?.kind, .bxgy)
        XCTAssertEqual(b2g1?.qty, 3)
        XCTAssertEqual(DealParser.parse("Buy 2, Get 2 Free", basePrice: 4.99)?.pct, 50)
        XCTAssertEqual(DealParser.parse("buy 2 get 1 50% off", basePrice: 4.99)?.qty, 3)
    }

    func testLimitsCouponsAndCardPrices() {
        XCTAssertEqual(DealParser.parse("limit 2", basePrice: 3.49)?.limit, 2)
        XCTAssertEqual(DealParser.parse("2 for $5, limit 2", basePrice: 3.49)?.limit, 2)
        XCTAssertEqual(DealParser.parse("with digital coupon", basePrice: 3.49)?.needsCoupon, true)
        XCTAssertEqual(DealParser.parse("for U", basePrice: 3.49)?.needsCoupon, true)
        XCTAssertEqual(DealParser.parse("with card", basePrice: 3.49)?.needsCard, true)
        let combo = DealParser.parse("3 for $12 with digital coupon, limit 1", basePrice: 4.99)
        XCTAssertEqual(combo?.qty, 3)
        XCTAssertEqual(combo?.needsCoupon, true)
        XCTAssertEqual(combo?.limit, 1)
    }

    func testSaveAndPercentArithmetic() {
        XCTAssertEqual(DealParser.parse("Save $1.00", basePrice: 3.49)?.each, 2.49)
        XCTAssertEqual(DealParser.parse("Save $1.00 lb.", basePrice: 4.99)?.perLb, true)
        XCTAssertEqual(DealParser.parse("25% off", basePrice: 4.0)?.each, 3.0)
        XCTAssertEqual(DealParser.parse("20 % off", basePrice: 4.0)?.each, 3.2)
    }

    func testJunkTextNeverProducesABogusKind() {
        for t in ["", "   ", "Fresh Produce", "1/$5", "0/$5", "$5 for 2"] {
            let d = DealParser.parse(t, basePrice: 3.49)
            XCTAssertNotEqual(d?.kind, .multi, "\"\(t)\" -> \(String(describing: d))")
        }
        XCTAssertNil(DealParser.parse(nil, basePrice: 3.49))
    }

    func testNoParsedDealEverProducesNaNOrInfinity() {
        let texts = ["2 for $5", "BOGO", "Buy 2 Get 1 Free", "25% off", "Save $1.00", "2 for $0", "100% off", "Save $5.00", "$2 OFF (2)", "MUST BUY 2"]
        for t in texts {
            for base in [nil, 0, 1.99, 4.99, Double.nan] as [Double?] {
                guard let d = DealParser.parse(t, basePrice: base) else { continue }
                for (k, v) in [("each", d.each), ("total", d.total), ("save", d.save), ("pct", d.pct)] {
                    guard let v else { continue }
                    XCTAssertTrue(v.isFinite, "parse(\"\(t)\", \(String(describing: base))).\(k) = \(v)")
                }
            }
        }
    }
}

final class PortedFlippCouponTests: XCTestCase {
    /// An item shaped exactly as Flipp's item search returns it: the detail carries a sale story
    /// but NO dollarsOff, which is what selects the fallback that used to be wrong.
    private func searchItem(_ name: String, _ story: String, _ current: Double) -> (FlippSource.FlyerItem, FlippSource.Detail) {
        (FlippSource.FlyerItem(id: 1, flyerId: 1, name: name, brand: "", price: String(current), discount: nil, image: nil, validFrom: nil, validTo: nil),
         FlippSource.Detail(description: nil, pre: nil, priceText: nil, post: nil, story: story, original: nil, current: current,
                            disclaimer: nil, dollarsOff: nil, percentOff: nil, externalCategory: "Dairy"))
    }

    // MARK: FIX 19 — read the discount from the captured group

    func testCouponDiscountDoesNotSwallowTheBuyCount() {
        for (story, want) in [("75¢ OFF (1)", 0.75), ("50¢ OFF (2)", 0.5), ("$2 OFF (2)", 2.0),
                              ("$1 OFF (3)", 1.0), ("$3 OFF (4)", 3.0), ("$1.00 OFF (2)", 1.0), ("$1.50 OFF (1)", 1.5)] {
            let (item, det) = searchItem("Oscar Mayer Bacon", story, want)
            let d = FlippSource.deal(item: item, detail: det, retailerId: "jewel", merchant: "Jewel-Osco")
            XCTAssertEqual(d.terms?.save ?? -1, want, accuracy: 0.005,
                           "\"\(story)\" -> save \(String(describing: d.terms?.save)), shown as \"\(d.priceText)\"")
        }
    }

    func testCouponCardTextIsNotInflated() {
        let (item, det) = searchItem("Kraft Shredded Cheese", "$2 OFF (2)", 2)
        let d = FlippSource.deal(item: item, detail: det, retailerId: "jewel", merchant: "Jewel-Osco")
        XCTAssertEqual(d.priceText, "$2 off when you buy 2", "deal card reads \"\(d.priceText)\"")
        XCTAssertEqual(d.mustBuy, 2)
        XCTAssertTrue(d.coupon)
        XCTAssertNil(d.price, "a coupon amount is not a price")
    }

    // MARK: FIX 14 + 15 reaching the deal card

    func testMustBuyReachesTheDealCard() {
        for (story, want) in [("MUST BUY 2", 2), ("must buy 2 or pay $3.49 ea", 2), ("WHEN YOU BUY 4", 4), ("$3.99 EA WHEN YOU BUY 4", 4)] {
            let (item, det) = searchItem("Pepsi 12 Pack", story, 5.99)
            let d = FlippSource.deal(item: item, detail: det, retailerId: "jewel", merchant: "Jewel-Osco")
            XCTAssertEqual(d.mustBuy, want, "\"\(story)\" -> mustBuy \(String(describing: d.mustBuy)), price shown as \"\(d.priceText)\" with no qualifier")
        }
    }

    func testLimitStillSurvives() {
        let (item, det) = searchItem("Pepsi 12 Pack", "LIMIT 2", 5.99)
        let d = FlippSource.deal(item: item, detail: det, retailerId: "jewel", merchant: "Jewel-Osco")
        XCTAssertEqual(d.limit, 2)
    }
}

/// End-to-end: what the shopper actually sees. These mirror
/// basket/test/qa-compare-best-price.test.js and show the user-visible damage the unit and
/// relevance defects caused.
final class PortedBestPriceTests: XCTestCase {
    private func p(_ storeId: String, _ id: String, _ name: String, _ sizeText: String?, _ price: Double) -> Product {
        ProductFactory.make(ProductInput(storeId: storeId, id: id, name: name, sizeText: sizeText, price: price))!
    }

    func testCheapestButterIsNotPeanutButter() {
        let r = Compare.bestPerStore(query: "butter", results: [
            "jewel": [p("jewel", "j1", "Land O Lakes Salted Butter Sticks", "16 oz", 4.99)],
            "mariano": [p("mariano", "m1", "Jif Creamy Peanut Butter", "40 oz", 7.99),
                        p("mariano", "m2", "Challenge Unsalted Butter", "16 oz", 5.49)],
        ])
        let pick = r.stores["mariano"]?.product.name ?? ""
        XCTAssertFalse(pick.lowercased().contains("peanut"), "best \"butter\" at mariano = \"\(pick)\"")
    }

    func testCheapestCheeseIsNotCreamCheese() {
        let r = Compare.bestPerStore(query: "cheese", results: [
            "jewel": [p("jewel", "j1", "Tillamook Medium Cheddar Cheese Block", "8 oz", 3.99)],
            "mariano": [p("mariano", "m1", "Philadelphia Original Cream Cheese", "8 oz", 2.49),
                        p("mariano", "m2", "Kraft Sharp Cheddar Cheese Block", "8 oz", 4.29)],
        ])
        let pick = r.stores["mariano"]?.product.name ?? ""
        XCTAssertFalse(pick.lowercased().contains("cream cheese"), "best \"cheese\" at mariano = \"\(pick)\"")
    }

    func testWeightRangeDoesNotMakeAStoreLookSeventyFiveTimesCheaper() {
        let r = Compare.bestPerStore(query: "chicken breast", results: [
            "jewel": [p("jewel", "j1", "Tyson Boneless Skinless Chicken Breast", "2.5 lb", 12.99)],
            "mariano": [p("mariano", "m1", "Perdue Boneless Skinless Chicken Breast", "0.75-1.25 lb", 6.49)],
        ])
        let m = (r.stores["mariano"]?.perBase ?? 0) * 16
        let j = (r.stores["jewel"]?.perBase ?? 0) * 16
        XCTAssertGreaterThan(m, j / 3, "mariano $\(m)/lb vs jewel $\(j)/lb — the app would claim mariano is much cheaper")
    }

    func testNoStoreVanishesOverListingStyle() {
        let byStore: [String: [Product]] = [
            "jewel": [p("jewel", "j1", "Coca-Cola Soda Pop, 12 fl oz, 12 Pack Cans", nil, 8.99)],
            "mariano": [p("mariano", "m1", "Coca-Cola Cans", "12 pk, 12 fl oz", 8.49)],
            "aldi": [p("aldi", "a1", "Coca-Cola Classic Soda", "2 L", 2.79)],
        ]
        let r = Compare.bestPerStore(query: "coca cola", results: byStore)
        let dropped = byStore.keys.filter { r.stores[$0] == nil }.sorted()
        XCTAssertEqual(dropped, [], "dim=\(String(describing: r.dim)); dropped \(dropped.joined(separator: ", "))")
    }

    // MARK: controls

    func testBestPerStorePicksTheGenuinelyLowestUnitPrice() {
        let r = Compare.bestPerStore(query: "orange juice", results: [
            "jewel": [p("jewel", "j1", "Tropicana Pure Premium Orange Juice", "59 fl oz", 4.99),
                      p("jewel", "j2", "Great Value Orange Juice", "1 gal", 7.98)],
            "mariano": [p("mariano", "m1", "Florida's Natural Orange Juice", "52 fl oz", 4.49)],
        ])
        XCTAssertEqual(r.dim, .volume)
        XCTAssertEqual(r.stores["jewel"]?.product.productId, "j2", "the gallon is cheapest per fl oz")
        XCTAssertLessThan(r.stores["jewel"]?.perBase ?? .infinity, r.stores["mariano"]?.perBase ?? 0)
    }

    func testNoZeroNegativeOrInfiniteUnitPrice() {
        let r = Compare.bestPerStore(query: "milk", results: [
            "a": [p("a", "1", "Prairie Farms Whole Milk", "1 gal", 3.49),
                  p("a", "2", "Broken Listing Whole Milk", "0 oz", 2.99),
                  p("a", "3", "Free Whole Milk", "1 gal", 0)],
            "b": [p("b", "1", "Kemps Whole Milk", "half gallon", 2.49)],
        ])
        XCTAssertEqual(r.stores.count, 2, "a store dropped out; \"half gallon\" must parse")
        for (store, best) in r.stores {
            XCTAssertTrue(best.perBase.isFinite, "\(store): perBase=\(best.perBase)")
            XCTAssertGreaterThan(best.perBase, 0, "\(store): perBase=\(best.perBase) for \"\(best.product.name)\"")
        }
    }
}

// MARK: - Live outlier traps (mirrors basket/test/qa-match-relevance.test.js)
//
// Each of these scored a full 0.920 for "butter" in live Sam's Club and Costco results and then
// produced an absurd per-pound price. The cause was a conflated list: popcorn, danish and shrimp
// were in the fluid-vs-weight list in Units but never in Match's traps. The JS is the reference
// implementation; if one of these fails, fix BOTH sides in one change.
final class LiveOutlierTrapTests: XCTestCase {
    private func score(_ q: String, _ name: String) -> Double {
        Match.relevance(query: q, name: name, brand: "", category: nil)
    }

    func testSearchedWordAsModifierOfADifferentFoodIsRejected() {
        for (q, n) in [
            ("butter", "Banneton Bakery All Butter Danish Twist"),
            ("butter", "Kirkland Signature Garlic Butter Shrimp, 2 lbs"),
            ("butter", "ACT II Butter Lovers Microwave Popcorn"),
            ("milk", "Milk Chocolate Almonds"),
        ] {
            XCTAssertLessThan(score(q, n), Match.relevant, "\(q) -> \(n) was accepted")
        }
    }

    func testSearchingForThoseFoodsStillFindsThem() {
        // Every trap is guarded by "not in the query", so adding real product nouns must not make
        // those products unfindable.
        for (q, n) in [
            ("popcorn", "Skinny Pop Popcorn"),
            ("shrimp", "Kirkland Raw Shrimp"),
            ("bacon", "Oscar Mayer Center Cut Bacon"),
            ("salmon", "Atlantic Salmon Fillet"),
            ("chicken breast", "Perdue Boneless Skinless Chicken Breast"),
        ] {
            XCTAssertGreaterThanOrEqual(score(q, n), Match.relevant, "\(q) -> \(n) was rejected")
        }
    }

    func testRealButterIsUntouched() {
        for n in ["Land O Lakes Salted Butter", "Butter Quarters, Salted", "Kerrygold Salted Irish Butter Sticks"] {
            XCTAssertGreaterThanOrEqual(score("butter", n), Match.relevant, "\(n) was rejected")
        }
    }
}

// MARK: - Wrong prices (mirrors basket/test/qa-implausible-prices.test.js)
//
// A wrong price is worse than no price: this product is sold on the number being trustworthy, so a
// confidently-wrong figure is the most damaging defect available. The JS is the reference
// implementation; if one of these fails, fix BOTH sides in one change.
final class ImplausiblePriceTests: XCTestCase {
    private func item(_ storeId: String, _ name: String, _ sizeText: String, _ price: Double) -> Product {
        ProductFactory.make(ProductInput(storeId: storeId, id: "\(storeId)-\(name)", name: name, sizeText: sizeText, price: price))!
    }

    private var butter: [String: [Product]] {
        [
            "aldi": [item("aldi", "Countryside Creamery Salted Butter", "16 oz", 3.15)],
            "jewel": [item("jewel", "Land O Lakes Salted Butter", "16 oz", 4.99)],
            "marianos": [item("marianos", "Kroger Salted Butter", "16 oz", 4.49)],
            "traderjoes": [item("traderjoes", "Butter Quarters, Salted", "16 oz", 2.99)],
            "woodmans": [item("woodmans", "Salted Butter Quarters", "16 oz", 2.99)],
            "wholefoods": [item("wholefoods", "365 Salted Butter", "16 oz", 4.29)],
            // Sam's Club states one 4 oz stick's size but charges for the multi-pack: $58/lb.
            "samsclub": [item("samsclub", "Kerrygold Salted Irish Butter Sticks", "4 oz", 14.60)],
        ]
    }

    func testACasePricedOutlierNeverWinsBestPrice() {
        let (dim, stores) = Compare.bestPerStore(query: "butter", results: butter)
        XCTAssertEqual(dim, .weight)
        XCTAssertNil(stores["samsclub"], "a price we cannot believe became a store's headline number")
        for s in ["aldi", "jewel", "marianos", "traderjoes", "woodmans", "wholefoods"] {
            XCTAssertNotNil(stores[s], "\(s) lost its best price")
            XCTAssertNil(stores[s]?.product.implausible)
        }
    }

    func testAnImplausiblyCheapPriceIsFlaggedToo() {
        // Too cheap is the dangerous direction: it wins the comparison and becomes the headline.
        var withCheap = butter
        withCheap["cheap"] = [item("cheap", "Salted Butter", "16 oz", 0.12)]
        let (_, stores) = Compare.bestPerStore(query: "butter", results: withCheap)
        XCTAssertNil(stores["cheap"], "an unbelievable price won the comparison")
    }

    func testGenuineVariationIsLeftAlone() {
        // Organic against store brand is a real spread and must not be touched.
        let spread: [String: [Product]] = [
            "a": [item("a", "Store Brand Salted Butter", "16 oz", 2.99)],
            "b": [item("b", "Organic Grass-Fed Salted Butter", "16 oz", 8.99)],
            "c": [item("c", "Salted Butter", "16 oz", 4.49)],
            "d": [item("d", "Irish Salted Butter", "8 oz", 4.99)],
            "e": [item("e", "Salted Butter Quarters", "16 oz", 3.49)],
        ]
        let (_, stores) = Compare.bestPerStore(query: "butter", results: spread)
        XCTAssertEqual(stores.count, 5, "a 3x spread is normal and every store should still report")
    }

    func testTooFewResultsToJudgeMeansNothingIsFlagged() {
        var three = [item("a", "Salted Butter", "16 oz", 3.49), item("b", "Salted Butter", "16 oz", 3.99), item("c", "Salted Butter", "4 oz", 14.60)]
        Compare.flagImplausible(&three, dim: .weight)
        for p in three { XCTAssertNil(p.implausible, "flagged an outlier from too small a sample") }
    }

    // The egg carton bug: sizeText "1 ea" with the real count only in the name.
    func testABareEachNeverBeatsACountInTheName() {
        let p = item("costco", "Kirkland Signature Organic Eggs, Large, 24 count", "1 ea", 9.32)
        let per = p.unitPrice(.count)?.perBase
        XCTAssertNotNil(per)
        XCTAssertEqual(per!, 9.32 / 24, accuracy: 0.001, "a 24-count carton was priced per carton, not per egg")
    }

    func testARealEachIsStillAnEach() {
        // Bananas genuinely are sold each; the name adds no quantity, so nothing should change.
        let p = item("aldi", "Fresh Bananas", "each", 0.29)
        XCTAssertEqual(p.unitPrice(.count)?.perBase ?? -1, 0.29, accuracy: 0.001)
    }
}


// MARK: - Single-serve forms (mirrors basket/test/qa-match-relevance.test.js)
//
// A K-Cup box cannot be compared per pound with ground coffee, and a wellness shot is not a carton
// of juice. Found live at 16x to 59x the median unit price. The JS is the reference implementation.
final class SingleServeTrapTests: XCTestCase {
    private func score(_ q: String, _ name: String) -> Double {
        Match.relevance(query: q, name: name, brand: "", category: nil)
    }

    func testSingleServeFormsDoNotMatchThePlainQuery() {
        for (q, n) in [
            ("coffee", "Dunkin Original Blend Medium Roast Coffee, Keurig K-Cup Pods"),
            ("coffee", "Single Origin Kilimanjaro Instant Coffee"),
            ("coffee", "Starbucks Coffee Capsules"),
            ("orange juice", "Orange Juice Shot"),
        ] {
            XCTAssertLessThan(score(q, n), Match.relevant, "\(q) -> \(n) was accepted")
        }
    }

    func testAskingForThoseFormsOnPurposeStillFindsThem() {
        XCTAssertGreaterThanOrEqual(score("coffee pods", "Starbucks Coffee Pods"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("instant coffee", "Nescafe Instant Coffee"), Match.relevant)
        for n in ["Folgers Classic Roast Ground Coffee", "Maxwell House Original Ground Coffee"] {
            XCTAssertGreaterThanOrEqual(score("coffee", n), Match.relevant, "\(n) was rejected")
        }
        XCTAssertGreaterThanOrEqual(score("butter", "Kerrygold Salted Irish Butter Sticks"), Match.relevant)
    }
}


// MARK: - Non-food traps (mirrors basket/test/qa-match-relevance.test.js)
//
// Found in a live Austin sweep: "Body Butter" skincare matched a butter search at $119/lb.
// The controls matter as much as the traps: "pan" and "skillet" are deliberately NOT traps.
final class NonFoodTrapTests: XCTestCase {
    private func score(_ q: String, _ name: String) -> Double {
        Match.relevance(query: q, name: name, brand: "", category: nil)
    }

    func testSkincareDoesNotMatchAFoodQuery() {
        for (q, n) in [
            ("butter", "Moo Elixir The Body Butter Tallow-Based Skincare"),
            ("butter", "Barker Wellness Co Body Butter"),
            ("eggs", "Meadowgreek Cage-free Hard-boiled Eggs"),
        ] {
            XCTAssertLessThan(score(q, n), Match.relevant, "\(q) -> \(n) was accepted")
        }
    }

    func testPanAndSkilletAreNotTraps() {
        XCTAssertGreaterThanOrEqual(score("pizza", "DiGiorno Rising Crust Pan Pizza"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("pizza", "Red Baron Classic Crust Pepperoni Pizza"), Match.relevant)
    }

    func testTheFoodItselfIsUntouched() {
        for (q, n) in [
            ("butter", "Land O Lakes Salted Butter"),
            ("eggs", "Eggland's Best Large White Eggs"),
            ("milk", "Prairie Farms Whole Milk"),
        ] {
            XCTAssertGreaterThanOrEqual(score(q, n), Match.relevant, "\(q) -> \(n) was rejected")
        }
        XCTAssertGreaterThanOrEqual(score("body wash", "Dove Body Wash"), Match.relevant)
    }
}

/// The Christmas run (mirrors test/qa-christmas-dates.test.js): sale and weekly-ad dates are calendar
/// days, read in the shopper's time zone. "DEFECT" cases failed before the fix.
final class ChristmasDatesTests: XCTestCase {
    private var chicago: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        // "Thru Jan 5" is US order; pinned so the test passes on a Mac set to any region.
        c.locale = Locale(identifier: "en_US")
        return c
    }()
    private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
        chicago.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }
    private func ends(_ to: Date?, _ now: Date) -> String { SaleDates.endsText(to!, now: now, calendar: chicago) }

    func testDefectWholeFoodsSaleStillOnDuringItsLastDay() {
        let to = SaleDates.saleDay("2026-12-29T06:00:00Z", end: true, calendar: chicago)
        XCTAssertEqual(ends(to, at(2026, 12, 29, 10)), "Ends today")
        XCTAssertEqual(ends(to, at(2026, 12, 28, 10)), "Ends tomorrow")
        XCTAssertEqual(ends(to, at(2026, 12, 30, 0, 30)), "Ended")
        // September's page sends 05:00Z for the same wall-clock midnight: same last day.
        XCTAssertEqual(SaleDates.saleDay("2026-09-29T05:00:00Z", end: true, calendar: chicago), chicago.date(from: DateComponents(year: 2026, month: 9, day: 29, hour: 23, minute: 59, second: 59)))
    }

    func testDefectFlippAdIsItsPrintedDays() {
        let from = SaleDates.wallClock("2026-12-30T00:00:00-05:00", calendar: chicago)!
        XCTAssertEqual(chicago.component(.day, from: from), 30, "an Eastern-time start is not the day before in Chicago")
        let xmasEve = SaleDates.wallClock("2026-12-24T23:59:59-05:00", calendar: chicago)
        XCTAssertEqual(ends(xmasEve, at(2026, 12, 24, 23, 15)), "Ends today")
        XCTAssertEqual(ends(xmasEve, at(2026, 12, 23, 23, 30)), "Ends tomorrow")
        XCTAssertEqual(ends(xmasEve, at(2026, 12, 25, 0, 1)), "Ended")
    }

    func testControlNewYear() {
        let to = SaleDates.wallClock("2027-01-05T23:59:59-05:00", calendar: chicago)
        XCTAssertEqual(ends(to, at(2026, 12, 20, 12)), "Thru Jan 5")
        XCTAssertEqual(SaleDates.calendarDaysUntil(at(2027, 1, 1, 10), now: at(2026, 12, 31, 22), calendar: chicago), 1)
        XCTAssertNil(SaleDates.wallClock("Dec 24"))
        XCTAssertNil(SaleDates.saleDay(nil, end: true))
    }
}

/// The Christmas basket (mirrors test/qa-christmas-pricing.test.js).
final class ChristmasPricingTests: XCTestCase {
    private func score(_ q: String, _ name: String) -> Double { Match.relevance(query: q, name: name) }

    func testDefectDecorIsNotGroceries() {
        XCTAssertLessThan(score("candy canes", "Holiday Time Indoor/Outdoor LED Light-Up Christmas Candy Cane Lawn Stakes - Red & White"), Match.relevant)
        XCTAssertLessThan(score("gingerbread", "Gingerbread Man Scented Candle, 14 oz"), Match.relevant)
    }

    func testDefectRealCandyCanesMatch() {
        XCTAssertGreaterThanOrEqual(score("candy canes", "Brach's Peppermint Candy Canes, 12 ct"), Match.relevant)
        XCTAssertLessThan(score("candy canes", "Cherry Candy Canes"), Match.relevant)
        XCTAssertLessThan(score("milk", "Peppermint Milk"), Match.relevant)
    }

    func testDefectSprinklesMix() {
        XCTAssertGreaterThanOrEqual(score("sprinkles", "Wilton Christmas Sprinkles Mix"), Match.relevant)
        XCTAssertLessThan(score("sprinkles", "Betty Crocker Cake Mix Sprinkles"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("christmas tree cakes", "Little Debbie Christmas Tree Cakes, 10 ct"), Match.relevant)
    }
}

extension ChristmasPricingTests {
    func testDefectFlavouredWaterAndOceanSpray() {
        XCTAssertLessThan(score("sparkling cider", "Spiced Cider Sparkling Water 12pk"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("sparkling cider", "Martinelli's Sparkling Cider, 25.4 fl oz"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("crackers", "Carr's Table Water Crackers"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("cranberry sauce", "Ocean Spray Jellied Cranberry Sauce"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("cranberry juice", "Ocean Spray Cranberry Juice Cocktail"), Match.relevant)
        XCTAssertLessThan(score("cranberry juice", "Cranberry Vodka Cocktail"), Match.relevant)
        XCTAssertLessThan(score("sparkling cider", "Samuel Smith Organic Perry Sparkling Pear Cider"), Match.relevant)
    }
}

extension ChristmasPricingTests {
    func testDefectGelatinAndScrub() {
        XCTAssertLessThan(score("eggnog", "D'Gari Gelatin Dessert, Eggnog"), Match.relevant)
        XCTAssertLessThan(score("candy canes", "Tree Hut TH Candy Cane Scrub"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("gelatin", "Knox Unflavored Gelatin"), Match.relevant)
    }
}

/// The St. Patrick's run (mirrors test/qa-stpatricks.test.js) and the holiday cards.
final class StPatricksTests: XCTestCase {
    private func score(_ q: String, _ name: String) -> Double { Match.relevance(query: q, name: name) }

    func testDefectCornedBeefHashIsNotCornedBeef() {
        XCTAssertLessThan(score("corned beef", "Food Club Corned Beef Hash"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("corned beef", "Mosey's Corned Beef Brisket Point Cut with Spice Packet"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("corned beef hash", "Hormel Corned Beef Hash, 15 oz"), Match.relevant)
    }

    func testDefectBabyVegetablesAreVegetables() {
        XCTAssertGreaterThanOrEqual(score("carrots", "Baby Carrots 1 lb"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("spinach", "Baby Spinach 5 oz"), Match.relevant)
        XCTAssertLessThan(score("carrots", "Gerber Baby Food Carrots Puree"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("formula", "Similac Baby Formula"), Match.relevant)
    }

    func testDefectDollAndFries() {
        XCTAssertLessThan(score("cabbage", "Cabbage Patch Kids Doll"), Match.relevant)
        XCTAssertLessThan(score("russet potatoes", "Ore-Ida Russet Potato Fries"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("french fries", "Ore-Ida Golden Crinkles French Fries"), Match.relevant)
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }

    func testDefectBothHolidaysAreFeatured() {
        // Hanukkah 2027 begins Dec 24: the one-card version showed it instead of Christmas all December.
        let dec = Seasonal.featured(from: day(2027, 12, 10)).map(\.name)
        XCTAssertTrue(dec.contains("Christmas"), "\(dec)")
        XCTAssertTrue(dec.contains("Hanukkah"), "\(dec)")
        let mar = Seasonal.featured(from: day(2027, 3, 1)).map(\.name)
        XCTAssertTrue(mar.contains("St. Patrick’s Day"), "\(mar)")
        XCTAssertLessThanOrEqual(mar.count, 2)
    }
}

extension StPatricksTests {
    func testDefectTieGoesToTheShelfPrice() {
        XCTAssertEqual(Compare.tieBreak(.shelf, false, .online, false), true)
        XCTAssertEqual(Compare.tieBreak(.online, false, .shelf, false), false)
        XCTAssertEqual(Compare.tieBreak(.shelf, true, .shelf, false), false)
        XCTAssertNil(Compare.tieBreak(.shelf, false, .shelf, false))
    }
}

/// Apple-device review (mirrors test/qa-deal-terms.test.js): a buy-some-get-some badge is the offer.
final class DealBadgeTests: XCTestCase {
    func testDefectMultiBuyBadgeIsTheOffer() {
        XCTAssertEqual(DealParser.parse("Buy 1 Get 1 Free")?.offerBadge, "Buy 1 get 1 free")
        XCTAssertEqual(DealParser.parse("Buy 2, Get 1 Free")?.offerBadge, "Buy 2 get 1 free")
        XCTAssertNil(DealParser.parse("30% off")?.offerBadge)
    }
}

final class UnitPriceFormatTests: XCTestCase {
    /// A $1.99 two-pound bag is 99.5¢/lb; the 0.995 cut printed it "$0.99" (mirrors qa-chart-scale).
    func testDefectNinetyNineAndAHalfCents() {
        XCTAssertEqual(Money.unit(1.99 / 32, .lb), "99.5¢")
        XCTAssertEqual(Money.unit(0.99 / 16, .lb), "99¢")
        XCTAssertEqual(Money.unit(1.0 / 16, .lb), "$1.00")
    }
}

extension UnitPriceFormatTests {
    /// The per-store chart's "≈ same" follows `standings`: an Instacart price a few cents over a shelf
    /// price is not beaten; a clearly dearer one is.
    func testChartCloseFollowsStandings() {
        XCTAssertTrue(Compare.isClose(winner: 0.25, .shelf, false, to: 0.27, .online, false))
        XCTAssertFalse(Compare.isClose(winner: 0.25, .shelf, false, to: 0.40, .online, false))
        XCTAssertFalse(Compare.isClose(winner: 0.25, .shelf, false, to: 0.30, .shelf, false))
    }
}

extension UnitPriceFormatTests {
    func testDefectPromoNeverCutThroughAPrice() {
        XCTAssertEqual(Money.shortPromo("Mix & match 5 for $12.50 with card"), "Mix & match 5 for $12.50 with card")
        XCTAssertEqual(Money.shortPromo("Select varieties while supplies last"), "Select varieties…")
    }

    func testDefectOneDayAway() {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let o = Occasion(id: "t", name: "Christmas", date: tomorrow, symbol: "gift", blurb: "", keywords: [], list: [])
        XCTAssertEqual(o.whenText, "is tomorrow")
    }
}

/// The nationwide staples audit (mirrors test/qa-nationwide.test.js).
final class NationwideAuditTests: XCTestCase {
    func testDefectBareQuartOnALiquid() {
        XCTAssertEqual(Units.sizeFromName("Alta Dena Whole Milk, Paper Quart")?.base, 32)
        XCTAssertNil(Units.sizeFromName("Ziploc Quart Freezer Bags"))
        XCTAssertLessThan(Match.relevance(query: "eggs", name: "Surprise Crystal Egg"), Match.relevant)
    }

    /// Denver: a slug that only ends in the stated size does not settle a name that says otherwise.
    func testDefectHalfGallonStatedTwoGallonsIsAConflict() {
        let milk = ProductFactory.make(ProductInput(
            storeId: "kingsoopers", id: "ks-1", name: "King Soopers® City Market® 2% Reduced Fat Milk Half Gallon", sizeText: "2 gal",
            price: 2.99, soldBy: .each, url: URL(string: "https://www.instacart.com/products/19280305-king-soopers-2-reduced-fat-milk-2-gal?retailerSlug=king-soopers"), category: nil, priceBasis: .online
        ))!
        XCTAssertNotNil(milk.sizeConflict)
        XCTAssertNil(milk.unitPrice(.volume))
        // Control: Costco's slug says 10 lbs in the name part too, so that one is settled.
        let potatoes = ProductFactory.make(ProductInput(
            storeId: "costco", id: "c-1", name: "Sweet Potatoes, 5 lbs", sizeText: "10 lb",
            price: 8.07, soldBy: .each, url: URL(string: "https://www.instacart.com/products/18848374-sweet-potatoes-10-lbs-10-lb?retailerSlug=costco"), category: nil, priceBasis: .shelf
        ))!
        XCTAssertNil(potatoes.sizeConflict)
    }

    /// Minneapolis/Dallas: juice-flavoured drinks are not juice; "from concentrate" juice is.
    func testDefectCitrusPunchIsNotOrangeJuice() {
        XCTAssertLessThan(Match.relevance(query: "orange juice", name: "Sunny D Citrus Punch, Tangy Original, 11.3 fl oz, 30-Count", category: "Orange Juice"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "orange juice", name: "Sunnyd Tangy Original Orange Juice"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "orange juice", name: "Minute Maid Orange Juice From Concentrate"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "orange juice", name: "Minute Maid Frozen Orange Juice Concentrate"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cranberry juice", name: "Ocean Spray Cranberry Juice Cocktail"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "fruit punch", name: "Hawaiian Punch Fruit Juicy Red"), Match.relevant)
    }

    /// Dallas: "<the thing> a la <style>" is a prepared dish, not the thing.
    func testDefectALaIsADish() {
        XCTAssertLessThan(Match.relevance(query: "coffee", name: "Coffee a la Jaggery", brand: "Kimbala"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "chicken", name: "Stouffers Chicken a la King"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chicken a la king", name: "Stouffers Chicken a la King"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "coffee", name: "La Colombe Coffee"), Match.relevant)
    }

    /// Capture sweep: a category naming a processed form does not cover the plain query.
    func testDefectProcessedCategoryIsNotThePlainThing() {
        XCTAssertLessThan(Match.relevance(query: "bananas", name: "Crispy Green Crispy Fruit All Banana", category: "Dried Bananas"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "bananas", name: "Kroger® Frozen Sliced Bananas", category: "Frozen Bananas"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "orange juice", name: "Snapple Orangeade", category: "Orange Juice"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bananas", name: "Banana", category: "Yellow Bananas"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "frozen bananas", name: "Kroger Frozen Sliced Bananas", category: "Frozen Bananas"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "boneless skinless chicken breast", name: "Tyson Boneless Skinless Chicken Breasts, 4 lb. (Frozen)", category: "Frozen Chicken Breasts"), Match.relevant)
    }

    /// Dallas: an apple pectin supplement is not apples, and a tablet is not an apple.
    func testDefectSupplementIsNotTheFood() {
        XCTAssertLessThan(Match.relevance(query: "apples", name: "NaturesPlus Apple Pectin 500 mg Tablets"), Match.relevant)
        XCTAssertNil(Units.produceWeightLb("NaturesPlus Apple Pectin 500 mg Tablets"))
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "apples", name: "Gala Apples"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "apple pectin", name: "NaturesPlus Apple Pectin 500 mg Tablets"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "milk", name: "Lactaid Milk with Vitamin D 400 IU"), Match.relevant)
    }

    /// Nashville et al.: ketchup and canned tomatoes are not tomatoes; a squash is not spaghetti.
    func testDefectTomatoProductsAreNotTomatoes() {
        XCTAssertLessThan(Match.relevance(query: "tomatoes", name: "Burman's Tomato Ketchup"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "tomatoes", name: "Take Root Organics Diced Canned Tomatoes"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "spaghetti", name: "Fresh Spaghetti Squash"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "tomatoes", name: "Cherry Tomatoes 10 oz"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "canned tomatoes", name: "Hunt's Diced Canned Tomatoes"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "zucchini", name: "Zucchini Squash"), Match.relevant)
    }

    /// Every-state tests: an accented name finds its chain; "H Mart" is not inside "Health Mart";
    /// "Publix Liquors" is not Publix's weekly ad (ports of shared/catalog.js norm/containsWhole/NOT_A_GROCER).
    func testDefectMerchantNamesResolveLikeTheWeb() {
        XCTAssertEqual(RetailerCatalog.chain(forMerchant: "Northgate González")?.id, "northgate")
        XCTAssertNil(RetailerCatalog.chain(forStoreName: "Health Mart Pharmacy").flatMap { $0.id == "hmart" ? $0 : nil })
        XCTAssertNil(RetailerCatalog.chain(forMerchant: "Publix Liquors"))
        XCTAssertEqual(RetailerCatalog.chain(forMerchant: "Publix")?.id, "publix")
        XCTAssertEqual(RetailerCatalog.chain(forStoreName: "H Mart")?.id, "hmart")
    }

    /// Phoenix: the slug says per lb, the stated size is a 25 lb case; no unit price from that.
    func testDefectPerLbSlugOverAFixedWeightIsAConflict() {
        let carrots = ProductFactory.make(ProductInput(
            storeId: "smartfinal", id: "x", name: "Table Carrots", sizeText: "25 lb", price: 2.19, soldBy: .each,
            url: URL(string: "https://www.instacart.com/products/26519058-bulk-carrots-per-lb?retailerSlug=smart-final"), category: nil, priceBasis: .online
        ))!
        XCTAssertNotNil(carrots.sizeConflict)
        XCTAssertNil(carrots.unitPrice(.weight))
        let loose = ProductFactory.make(ProductInput(
            storeId: "elsuper", id: "y", name: "Carrots (Loose)", sizeText: "1 lb", price: 0.69, soldBy: .each,
            url: URL(string: "https://www.instacart.com/products/19653636-carrots-loose-per-lb?retailerSlug=el-super"), category: nil, priceBasis: .shelf
        ))!
        XCTAssertNil(loose.sizeConflict)
    }

    /// Phoenix: corned beef filed under Canned Meat is not the brisket; canned green beans stay.
    func testDefectCannedAisleIsNotTheFreshCut() {
        XCTAssertLessThan(Match.relevance(query: "corned beef", name: "Brookdale Corned Beef", category: "Canned Meat"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "corned beef", name: "Corned Beef Brisket Point Cut", category: "Beef"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "green beans", name: "Del Monte Cut Green Beans", category: "Canned Vegetables"), Match.relevant)
    }

    /// State x holiday audit: a case size on a single piece is flagged; a real bulk buy is not.
    private func mk(_ name: String, _ size: String, _ price: Double) -> Product {
        ProductFactory.make(ProductInput(storeId: "s", id: "\(name)-\(size)", name: name, sizeText: size, price: price, soldBy: .each, url: nil, category: nil, priceBasis: .shelf))!
    }
    func testDefectCaseSizeOnASinglePieceIsFlagged() {
        var avocados = [mk("Avocado", "1 each", 0.79), mk("Avocado", "1 each", 1.79), mk("Avocado Bag", "4 ct", 5.59), mk("Avocado Hass Variety, 6-count", "6 ct", 7.33), mk("Avocado", "40 ct", 1.09)]
        _ = Compare.flagImplausible(&avocados, dim: .count)
        XCTAssertEqual(avocados[4].implausible?.sizeOutlier, true)
        XCTAssertTrue(avocados.prefix(4).allSatisfy { $0.implausible == nil })
        var eggs = [mk("Organic Eggs", "12 ct", 6.49), mk("Pasture Eggs", "12 ct", 7.99), mk("Eggs", "12 ct", 5.99), mk("Eggs", "18 ct", 6.99), mk("Kroger Grade A Large White Eggs", "60 ct", 5.99)]
        _ = Compare.flagImplausible(&eggs, dim: .count)
        XCTAssertTrue(eggs.allSatisfy { $0.implausible == nil }, "Kroger 60 eggs at $1.20 a dozen is real")
        XCTAssertNil(Units.produceWeightLb("Store Brand Deli Style Pepper Jack Cheese Slices"))
        XCTAssertEqual(Units.produceWeightLb("Jalapeno Pepper"), 0.05)
    }

    /// Charlotte: a lookup that failed is recorded as unresolved, not "no store". A directory cached
    /// before that field existed must still decode, or every phone would lose its store list.
    func testDirectoryCachedBeforeUnresolvedStillDecodes() throws {
        let place = UserPlace(zip: "28205", latitude: 35.22, longitude: -80.79, city: "Charlotte", state: "NC")
        let chain = NearbyChain(id: "aldi", name: "ALDI", short: "ALDI", distance: 2.1, address: nil, latitude: nil, longitude: nil,
                                status: .shelf, hasAds: true, onMap: true, mapCount: 1, note: nil)
        let dir = Directory(place: place, radius: 25, chains: [chain], others: [], adMerchants: [], builtAt: Date(), unresolved: ["foodlion"])
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(dir)) as! [String: Any]
        XCTAssertEqual(json["unresolved"] as? [String], ["foodlion"])
        json["unresolved"] = nil
        let old = try JSONDecoder().decode(Directory.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.unresolved)
        XCTAssertEqual(old.chains.map(\.id), ["aldi"])
    }
}

// BEGIN GENERATED HOLIDAY MATRIX (scripts/gen-ios-holiday-tests.js)
/// Every holiday list item against real product names and look-alikes (test/fixtures/holiday-matrix.json).
final class HolidayMatrixTests: XCTestCase {
    func testSparklingWine() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sparkling wine", name: "La Marca Prosecco Sparkling Wine 750 ml"), Match.relevant, "La Marca Prosecco Sparkling Wine 750 ml")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sparkling wine", name: "Cook's California Champagne Brut Sparkling Wine"), Match.relevant, "Cook's California Champagne Brut Sparkling Wine")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sparkling wine", name: "Cook's California Champagne Brut"), Match.relevant, "Cook's California Champagne Brut")
        XCTAssertLessThan(Match.relevance(query: "sparkling wine", name: "Martinelli's Sparkling Cider"), Match.relevant, "Martinelli's Sparkling Cider")
        XCTAssertLessThan(Match.relevance(query: "sparkling wine", name: "Sparkling Wine Glass Set"), Match.relevant, "Sparkling Wine Glass Set")
        XCTAssertLessThan(Match.relevance(query: "sparkling wine", name: "Champagne Grapes"), Match.relevant, "Champagne Grapes")
    }
    func testShrimpCocktail() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "shrimp cocktail", name: "Censea Shrimp Cocktail with Sauce 16 oz"), Match.relevant, "Censea Shrimp Cocktail with Sauce 16 oz")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "shrimp cocktail", name: "Shrimp Cocktail Ring"), Match.relevant, "Shrimp Cocktail Ring")
        XCTAssertLessThan(Match.relevance(query: "shrimp cocktail", name: "Kelchner's Cocktail Sauce"), Match.relevant, "Kelchner's Cocktail Sauce")
    }
    func testCheese() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cheese", name: "Kraft Singles American Cheese Slices"), Match.relevant, "Kraft Singles American Cheese Slices")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cheese", name: "Tillamook Medium Cheddar Cheese Block"), Match.relevant, "Tillamook Medium Cheddar Cheese Block")
        XCTAssertLessThan(Match.relevance(query: "cheese", name: "Cheez-It Original Crackers"), Match.relevant, "Cheez-It Original Crackers")
        XCTAssertLessThan(Match.relevance(query: "cheese", name: "Kraft Macaroni & Cheese Dinner"), Match.relevant, "Kraft Macaroni & Cheese Dinner")
        XCTAssertLessThan(Match.relevance(query: "cheese", name: "Philadelphia Cream Cheese"), Match.relevant, "Philadelphia Cream Cheese")
        XCTAssertLessThan(Match.relevance(query: "cheese", name: "Darigold Cottage Cheese 2% Low Fat, 3 lbs"), Match.relevant, "Darigold Cottage Cheese 2% Low Fat, 3 lbs")
    }
    func testCrackers() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "crackers", name: "Ritz Original Crackers"), Match.relevant, "Ritz Original Crackers")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "crackers", name: "Triscuit Original Crackers"), Match.relevant, "Triscuit Original Crackers")
        XCTAssertLessThan(Match.relevance(query: "crackers", name: "Oyster Crackers Soup"), Match.relevant, "Oyster Crackers Soup")
    }
    func testBlackEyedPeas() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "black-eyed peas", name: "Bush's Best Blackeye Peas 15.8 oz"), Match.relevant, "Bush's Best Blackeye Peas 15.8 oz")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "black-eyed peas", name: "Camellia Black Eyed Peas Dry 1 lb"), Match.relevant, "Camellia Black Eyed Peas Dry 1 lb")
    }
    func testCabbage() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cabbage", name: "Green Cabbage"), Match.relevant, "Green Cabbage")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cabbage", name: "Red Cabbage per lb"), Match.relevant, "Red Cabbage per lb")
        XCTAssertLessThan(Match.relevance(query: "cabbage", name: "Dole Coleslaw Mix Shredded Cabbage & Carrots"), Match.relevant, "Dole Coleslaw Mix Shredded Cabbage & Carrots")
    }
    func testChickenWings() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chicken wings", name: "Tyson Chicken Wings Frozen 2.5 lb"), Match.relevant, "Tyson Chicken Wings Frozen 2.5 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chicken wings", name: "Fresh Chicken Party Wings"), Match.relevant, "Fresh Chicken Party Wings")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chicken wings", name: "Chicken Wing Drumettes and Flats"), Match.relevant, "Chicken Wing Drumettes and Flats")
        XCTAssertLessThan(Match.relevance(query: "chicken wings", name: "Buffalo Wild Wings Sauce"), Match.relevant, "Buffalo Wild Wings Sauce")
        XCTAssertLessThan(Match.relevance(query: "chicken wings", name: "Tyson Any'tizers Boneless Chicken Wyngz"), Match.relevant, "Tyson Any'tizers Boneless Chicken Wyngz")
        XCTAssertLessThan(Match.relevance(query: "chicken wings", name: "Great Value Chicken Drumsticks, Natural"), Match.relevant, "Great Value Chicken Drumsticks, Natural")
    }
    func testTortillaChips() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "tortilla chips", name: "Tostitos Scoops Tortilla Chips"), Match.relevant, "Tostitos Scoops Tortilla Chips")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "tortilla chips", name: "Mission Tortilla Triangles Chips"), Match.relevant, "Mission Tortilla Triangles Chips")
        XCTAssertLessThan(Match.relevance(query: "tortilla chips", name: "Mission Flour Tortillas"), Match.relevant, "Mission Flour Tortillas")
    }
    func testSalsa() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "salsa", name: "Pace Chunky Salsa Medium"), Match.relevant, "Pace Chunky Salsa Medium")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "salsa", name: "Tostitos Chunky Salsa Mild"), Match.relevant, "Tostitos Chunky Salsa Mild")
        XCTAssertLessThan(Match.relevance(query: "salsa", name: "Doritos Salsa Verde Flavored Tortilla Chips"), Match.relevant, "Doritos Salsa Verde Flavored Tortilla Chips")
    }
    func testAvocados() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "avocados", name: "Hass Avocados"), Match.relevant, "Hass Avocados")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "avocados", name: "Avocados 4 ct Bag"), Match.relevant, "Avocados 4 ct Bag")
        XCTAssertLessThan(Match.relevance(query: "avocados", name: "Wholly Guacamole Classic"), Match.relevant, "Wholly Guacamole Classic")
        XCTAssertLessThan(Match.relevance(query: "avocados", name: "Chosen Foods Avocado Oil"), Match.relevant, "Chosen Foods Avocado Oil")
    }
    func testSourCream() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sour cream", name: "Daisy Pure & Natural Sour Cream 16 oz"), Match.relevant, "Daisy Pure & Natural Sour Cream 16 oz")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sour cream", name: "Breakstone's Sour Cream"), Match.relevant, "Breakstone's Sour Cream")
        XCTAssertLessThan(Match.relevance(query: "sour cream", name: "Lay's Sour Cream & Onion Potato Chips"), Match.relevant, "Lay's Sour Cream & Onion Potato Chips")
        XCTAssertLessThan(Match.relevance(query: "sour cream", name: "Sour Cream & Onion Dip"), Match.relevant, "Sour Cream & Onion Dip")
    }
    func testSoda() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "soda", name: "Coca-Cola Soda 12 pk 12 fl oz Cans"), Match.relevant, "Coca-Cola Soda 12 pk 12 fl oz Cans")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "soda", name: "Sprite Lemon Lime Soda 2 L"), Match.relevant, "Sprite Lemon Lime Soda 2 L")
        XCTAssertLessThan(Match.relevance(query: "soda", name: "Arm & Hammer Baking Soda"), Match.relevant, "Arm & Hammer Baking Soda")
        XCTAssertLessThan(Match.relevance(query: "soda", name: "Club Soda Canada Dry"), Match.relevant, "Club Soda Canada Dry")
    }
    func testFrozenPizza() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "frozen pizza", name: "DiGiorno Rising Crust Pepperoni Frozen Pizza"), Match.relevant, "DiGiorno Rising Crust Pepperoni Frozen Pizza")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "frozen pizza", name: "Red Baron Classic Crust Pepperoni Pizza Frozen"), Match.relevant, "Red Baron Classic Crust Pepperoni Pizza Frozen")
        XCTAssertLessThan(Match.relevance(query: "frozen pizza", name: "Totino's Pizza Rolls"), Match.relevant, "Totino's Pizza Rolls")
    }
    func testStrawberries() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "strawberries", name: "Driscoll's Strawberries 1 lb"), Match.relevant, "Driscoll's Strawberries 1 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "strawberries", name: "Organic Strawberries 2 lb"), Match.relevant, "Organic Strawberries 2 lb")
        XCTAssertLessThan(Match.relevance(query: "strawberries", name: "Strawberry Yogurt"), Match.relevant, "Strawberry Yogurt")
        XCTAssertLessThan(Match.relevance(query: "strawberries", name: "Frozen Sliced Strawberries in Syrup"), Match.relevant, "Frozen Sliced Strawberries in Syrup")
        XCTAssertLessThan(Match.relevance(query: "strawberries", name: "Smucker's Strawberry Jam"), Match.relevant, "Smucker's Strawberry Jam")
        XCTAssertLessThan(Match.relevance(query: "strawberries", name: "Marzetti Glaze for Strawberries"), Match.relevant, "Marzetti Glaze for Strawberries")
    }
    func testChocolate() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chocolate", name: "Hershey's Milk Chocolate Bar"), Match.relevant, "Hershey's Milk Chocolate Bar")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chocolate", name: "Ghirardelli Dark Chocolate Squares"), Match.relevant, "Ghirardelli Dark Chocolate Squares")
        XCTAssertLessThan(Match.relevance(query: "chocolate", name: "Nesquik Chocolate Milk"), Match.relevant, "Nesquik Chocolate Milk")
        XCTAssertLessThan(Match.relevance(query: "chocolate", name: "Hershey's Chocolate Syrup"), Match.relevant, "Hershey's Chocolate Syrup")
    }
    func testSteak() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "steak", name: "USDA Choice Beef Ribeye Steak"), Match.relevant, "USDA Choice Beef Ribeye Steak")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "steak", name: "New York Strip Steak"), Match.relevant, "New York Strip Steak")
        XCTAssertLessThan(Match.relevance(query: "steak", name: "A.1. Original Steak Sauce"), Match.relevant, "A.1. Original Steak Sauce")
        XCTAssertLessThan(Match.relevance(query: "steak", name: "McCormick Montreal Steak Seasoning"), Match.relevant, "McCormick Montreal Steak Seasoning")
        XCTAssertLessThan(Match.relevance(query: "steak", name: "Stouffer's Family Size Salisbury Steak"), Match.relevant, "Stouffer's Family Size Salisbury Steak")
        XCTAssertLessThan(Match.relevance(query: "steak", name: "USDA Premium Bone-In Butt Pork Shoulder Steak, per lb"), Match.relevant, "USDA Premium Bone-In Butt Pork Shoulder Steak, per lb")
    }
    func testAsparagus() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "asparagus", name: "Green Asparagus Bunch"), Match.relevant, "Green Asparagus Bunch")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "asparagus", name: "Organic Asparagus"), Match.relevant, "Organic Asparagus")
        XCTAssertLessThan(Match.relevance(query: "asparagus", name: "Del Monte Asparagus Spears Canned"), Match.relevant, "Del Monte Asparagus Spears Canned")
    }
    func testWine() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "wine", name: "Barefoot Cabernet Sauvignon Red Wine 750 ml"), Match.relevant, "Barefoot Cabernet Sauvignon Red Wine 750 ml")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "wine", name: "Josh Cellars Chardonnay White Wine"), Match.relevant, "Josh Cellars Chardonnay White Wine")
        XCTAssertLessThan(Match.relevance(query: "wine", name: "Pompeian Red Wine Vinegar"), Match.relevant, "Pompeian Red Wine Vinegar")
        XCTAssertLessThan(Match.relevance(query: "wine", name: "Holland House Cooking Wine"), Match.relevant, "Holland House Cooking Wine")
    }
    func testCornedBeef() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "corned beef", name: "Corned Beef Brisket Point Cut"), Match.relevant, "Corned Beef Brisket Point Cut")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "corned beef", name: "Frick's Corned Beef Brisket Flat Cut"), Match.relevant, "Frick's Corned Beef Brisket Flat Cut")
        XCTAssertLessThan(Match.relevance(query: "corned beef", name: "Hormel Mary Kitchen Corned Beef Hash"), Match.relevant, "Hormel Mary Kitchen Corned Beef Hash")
        XCTAssertLessThan(Match.relevance(query: "corned beef", name: "Libby's Corned Beef Canned 12 oz"), Match.relevant, "Libby's Corned Beef Canned 12 oz")
    }
    func testPotatoes() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "potatoes", name: "Russet Potatoes 5 lb Bag"), Match.relevant, "Russet Potatoes 5 lb Bag")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "potatoes", name: "Red Potatoes 3 lb"), Match.relevant, "Red Potatoes 3 lb")
        XCTAssertLessThan(Match.relevance(query: "potatoes", name: "Lay's Classic Potato Chips"), Match.relevant, "Lay's Classic Potato Chips")
        XCTAssertLessThan(Match.relevance(query: "potatoes", name: "Ore-Ida Golden Crinkles French Fried Potatoes"), Match.relevant, "Ore-Ida Golden Crinkles French Fried Potatoes")
        XCTAssertLessThan(Match.relevance(query: "potatoes", name: "Idahoan Mashed Potatoes Buttery Homestyle"), Match.relevant, "Idahoan Mashed Potatoes Buttery Homestyle")
    }
    func testCarrots() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "carrots", name: "Carrots 2 lb Bag"), Match.relevant, "Carrots 2 lb Bag")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "carrots", name: "Organic Baby Carrots 1 lb"), Match.relevant, "Organic Baby Carrots 1 lb")
        XCTAssertLessThan(Match.relevance(query: "carrots", name: "Carrot Cake"), Match.relevant, "Carrot Cake")
        XCTAssertLessThan(Match.relevance(query: "carrots", name: "Del Monte Sliced Carrots Canned"), Match.relevant, "Del Monte Sliced Carrots Canned")
    }
    func testIrishSodaBread() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "irish soda bread", name: "Irish Soda Bread with Raisins"), Match.relevant, "Irish Soda Bread with Raisins")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "irish soda bread", name: "Bakery Fresh Irish Soda Bread"), Match.relevant, "Bakery Fresh Irish Soda Bread")
    }
    func testSpiralHam() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "spiral ham", name: "Smithfield Spiral Sliced Honey Ham"), Match.relevant, "Smithfield Spiral Sliced Honey Ham")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "spiral ham", name: "HoneyBaked Spiral Ham Half"), Match.relevant, "HoneyBaked Spiral Ham Half")
        XCTAssertLessThan(Match.relevance(query: "spiral ham", name: "Smithfield Spiral Ham Glaze Packet"), Match.relevant, "Smithfield Spiral Ham Glaze Packet")
    }
    func testEggs() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "eggs", name: "Eggland's Best Large Eggs 12 ct"), Match.relevant, "Eggland's Best Large Eggs 12 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "eggs", name: "Great Value Large White Eggs 18 ct"), Match.relevant, "Great Value Large White Eggs 18 ct")
        XCTAssertLessThan(Match.relevance(query: "eggs", name: "Egg Noodles Wide"), Match.relevant, "Egg Noodles Wide")
        XCTAssertLessThan(Match.relevance(query: "eggs", name: "Cadbury Creme Eggs"), Match.relevant, "Cadbury Creme Eggs")
        XCTAssertLessThan(Match.relevance(query: "eggs", name: "Reese's Peanut Butter Eggs"), Match.relevant, "Reese's Peanut Butter Eggs")
    }
    func testDinnerRolls() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "dinner rolls", name: "Sister Schubert's Parker House Style Yeast Dinner Rolls"), Match.relevant, "Sister Schubert's Parker House Style Yeast Dinner Rolls")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "dinner rolls", name: "Pillsbury Crescent Dinner Rolls"), Match.relevant, "Pillsbury Crescent Dinner Rolls")
        XCTAssertLessThan(Match.relevance(query: "dinner rolls", name: "Pepperidge Farm Cinnamon Rolls"), Match.relevant, "Pepperidge Farm Cinnamon Rolls")
    }
    func testJellyBeans() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "jelly beans", name: "Jelly Belly Jelly Beans"), Match.relevant, "Jelly Belly Jelly Beans")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "jelly beans", name: "Brach's Classic Jelly Beans"), Match.relevant, "Brach's Classic Jelly Beans")
        XCTAssertLessThan(Match.relevance(query: "jelly beans", name: "Bush's Black Beans"), Match.relevant, "Bush's Black Beans")
    }
    func testLimes() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "limes", name: "Limes"), Match.relevant, "Limes")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "limes", name: "Persian Limes 2 lb Bag"), Match.relevant, "Persian Limes 2 lb Bag")
        XCTAssertLessThan(Match.relevance(query: "limes", name: "Lime Juice ReaLime"), Match.relevant, "Lime Juice ReaLime")
        XCTAssertLessThan(Match.relevance(query: "limes", name: "Lime Sparkling Water"), Match.relevant, "Lime Sparkling Water")
    }
    func testTortillas() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "tortillas", name: "Mission Flour Tortillas Soft Taco"), Match.relevant, "Mission Flour Tortillas Soft Taco")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "tortillas", name: "Guerrero Corn Tortillas"), Match.relevant, "Guerrero Corn Tortillas")
        XCTAssertLessThan(Match.relevance(query: "tortillas", name: "Tostitos Tortilla Chips"), Match.relevant, "Tostitos Tortilla Chips")
        XCTAssertLessThan(Match.relevance(query: "tortillas", name: "Tortilla Soup"), Match.relevant, "Tortilla Soup")
    }
    func testGroundBeef() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ground beef", name: "80/20 Ground Beef 1 lb"), Match.relevant, "80/20 Ground Beef 1 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ground beef", name: "Lean Ground Beef 93/7"), Match.relevant, "Lean Ground Beef 93/7")
        XCTAssertLessThan(Match.relevance(query: "ground beef", name: "Hamburger Helper Cheeseburger Macaroni"), Match.relevant, "Hamburger Helper Cheeseburger Macaroni")
        XCTAssertLessThan(Match.relevance(query: "ground beef", name: "Beef Broth"), Match.relevant, "Beef Broth")
    }
    func testCilantro() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cilantro", name: "Cilantro Bunch"), Match.relevant, "Cilantro Bunch")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cilantro", name: "Organic Cilantro"), Match.relevant, "Organic Cilantro")
        XCTAssertLessThan(Match.relevance(query: "cilantro", name: "Cilantro Lime Rice Mix"), Match.relevant, "Cilantro Lime Rice Mix")
        XCTAssertLessThan(Match.relevance(query: "cilantro", name: "Cilantro Dressing"), Match.relevant, "Cilantro Dressing")
        XCTAssertLessThan(Match.relevance(query: "cilantro", name: "Fresh Cut In Store Chopped Cilantro & White Onions"), Match.relevant, "Fresh Cut In Store Chopped Cilantro & White Onions")
        XCTAssertLessThan(Match.relevance(query: "cilantro", name: "Organic Petite Diced Tomatoes with Jalapeno And Cilantro"), Match.relevant, "Organic Petite Diced Tomatoes with Jalapeno And Cilantro")
    }
    func testBacon() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bacon", name: "Oscar Mayer Naturally Hardwood Smoked Bacon"), Match.relevant, "Oscar Mayer Naturally Hardwood Smoked Bacon")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bacon", name: "Wright Brand Thick Cut Bacon"), Match.relevant, "Wright Brand Thick Cut Bacon")
        XCTAssertLessThan(Match.relevance(query: "bacon", name: "Bacon Bits Hormel"), Match.relevant, "Bacon Bits Hormel")
        XCTAssertLessThan(Match.relevance(query: "bacon", name: "Bacon Ranch Dressing"), Match.relevant, "Bacon Ranch Dressing")
    }
    func testOrangeJuice() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "orange juice", name: "Tropicana Pure Premium Orange Juice No Pulp"), Match.relevant, "Tropicana Pure Premium Orange Juice No Pulp")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "orange juice", name: "Simply Orange Juice Pulp Free"), Match.relevant, "Simply Orange Juice Pulp Free")
        XCTAssertLessThan(Match.relevance(query: "orange juice", name: "Sunny D Tangy Original"), Match.relevant, "Sunny D Tangy Original")
        XCTAssertLessThan(Match.relevance(query: "orange juice", name: "Orange Soda"), Match.relevant, "Orange Soda")
    }
    func testCroissants() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "croissants", name: "Butter Croissants 6 ct"), Match.relevant, "Butter Croissants 6 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "croissants", name: "Mini Croissants 12 ct"), Match.relevant, "Mini Croissants 12 ct")
        XCTAssertLessThan(Match.relevance(query: "croissants", name: "Croissant Sandwich Jimmy Dean"), Match.relevant, "Croissant Sandwich Jimmy Dean")
    }
    func testFlowers() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "flowers", name: "Fresh Cut Flowers Bouquet"), Match.relevant, "Fresh Cut Flowers Bouquet")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "flowers", name: "Mixed Flower Bouquet"), Match.relevant, "Mixed Flower Bouquet")
        XCTAssertLessThan(Match.relevance(query: "flowers", name: "Hello Hobby Satin Flowers - Hot Pink"), Match.relevant, "Hello Hobby Satin Flowers - Hot Pink")
    }
    func testHotDogs() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "hot dogs", name: "Ball Park Beef Franks Hot Dogs"), Match.relevant, "Ball Park Beef Franks Hot Dogs")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "hot dogs", name: "Oscar Mayer Classic Wieners Hot Dogs"), Match.relevant, "Oscar Mayer Classic Wieners Hot Dogs")
        XCTAssertLessThan(Match.relevance(query: "hot dogs", name: "Hot Dog Buns"), Match.relevant, "Hot Dog Buns")
        XCTAssertLessThan(Match.relevance(query: "hot dogs", name: "Hot Dog Chili Sauce"), Match.relevant, "Hot Dog Chili Sauce")
    }
    func testHamburgerBuns() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "hamburger buns", name: "Ball Park Hamburger Buns 8 ct"), Match.relevant, "Ball Park Hamburger Buns 8 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "hamburger buns", name: "Sesame Seed Hamburger Buns"), Match.relevant, "Sesame Seed Hamburger Buns")
        XCTAssertLessThan(Match.relevance(query: "hamburger buns", name: "Hamburger Helper"), Match.relevant, "Hamburger Helper")
    }
    func testHotDogBuns() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "hot dog buns", name: "Hot Dog Buns 8 ct"), Match.relevant, "Hot Dog Buns 8 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "hot dog buns", name: "Ball Park Hot Dog Buns"), Match.relevant, "Ball Park Hot Dog Buns")
        XCTAssertLessThan(Match.relevance(query: "hot dog buns", name: "Ball Park Beef Franks Hot Dogs"), Match.relevant, "Ball Park Beef Franks Hot Dogs")
    }
    func testCorn() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "corn", name: "Sweet Corn on the Cob"), Match.relevant, "Sweet Corn on the Cob")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "corn", name: "Yellow Corn 4 ct"), Match.relevant, "Yellow Corn 4 ct")
        XCTAssertLessThan(Match.relevance(query: "corn", name: "Corn Flakes Kellogg's"), Match.relevant, "Corn Flakes Kellogg's")
        XCTAssertLessThan(Match.relevance(query: "corn", name: "Corn Tortillas"), Match.relevant, "Corn Tortillas")
        XCTAssertLessThan(Match.relevance(query: "corn", name: "Corn Chips Fritos"), Match.relevant, "Corn Chips Fritos")
        XCTAssertLessThan(Match.relevance(query: "corn", name: "Candy Corn"), Match.relevant, "Candy Corn")
        XCTAssertLessThan(Match.relevance(query: "corn", name: "Corn Starch Forks"), Match.relevant, "Corn Starch Forks")
        XCTAssertLessThan(Match.relevance(query: "corn", name: "Don Pancho Tortillas, White Corn, Table Style"), Match.relevant, "Don Pancho Tortillas, White Corn, Table Style")
    }
    func testWatermelon() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "watermelon", name: "Seedless Watermelon"), Match.relevant, "Seedless Watermelon")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "watermelon", name: "Mini Watermelon"), Match.relevant, "Mini Watermelon")
        XCTAssertLessThan(Match.relevance(query: "watermelon", name: "Jolly Rancher Hard Candy Watermelon"), Match.relevant, "Jolly Rancher Hard Candy Watermelon")
        XCTAssertLessThan(Match.relevance(query: "watermelon", name: "Gatorade Thirst Quencher Watermelon Sports Drink"), Match.relevant, "Gatorade Thirst Quencher Watermelon Sports Drink")
    }
    func testCharcoal() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "charcoal", name: "Kingsford Original Charcoal Briquettes 16 lb"), Match.relevant, "Kingsford Original Charcoal Briquettes 16 lb")
        XCTAssertLessThan(Match.relevance(query: "charcoal", name: "Activated Charcoal Capsules"), Match.relevant, "Activated Charcoal Capsules")
        XCTAssertLessThan(Match.relevance(query: "charcoal", name: "Charcoal Toothpaste"), Match.relevant, "Charcoal Toothpaste")
    }
    func testRibeyeSteak() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ribeye steak", name: "USDA Choice Ribeye Steak Boneless"), Match.relevant, "USDA Choice Ribeye Steak Boneless")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ribeye steak", name: "Beef Ribeye Steak Bone-In"), Match.relevant, "Beef Ribeye Steak Bone-In")
    }
    func testBabyBackRibs() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "baby back ribs", name: "Pork Baby Back Ribs"), Match.relevant, "Pork Baby Back Ribs")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "baby back ribs", name: "Smithfield Baby Back Ribs"), Match.relevant, "Smithfield Baby Back Ribs")
        XCTAssertLessThan(Match.relevance(query: "baby back ribs", name: "Baby Back Rib Sauce"), Match.relevant, "Baby Back Rib Sauce")
    }
    func testBbqSauce() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bbq sauce", name: "Sweet Baby Ray's Barbecue Sauce"), Match.relevant, "Sweet Baby Ray's Barbecue Sauce")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bbq sauce", name: "KC Masterpiece Original BBQ Sauce"), Match.relevant, "KC Masterpiece Original BBQ Sauce")
        XCTAssertLessThan(Match.relevance(query: "bbq sauce", name: "BBQ Potato Chips Lay's"), Match.relevant, "BBQ Potato Chips Lay's")
    }
    func testBuns() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "buns", name: "Hamburger Buns 8 ct"), Match.relevant, "Hamburger Buns 8 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "buns", name: "Hot Dog Buns 8 ct"), Match.relevant, "Hot Dog Buns 8 ct")
    }
    func testPotatoChips() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "potato chips", name: "Lay's Classic Potato Chips"), Match.relevant, "Lay's Classic Potato Chips")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "potato chips", name: "Kettle Brand Sea Salt Potato Chips"), Match.relevant, "Kettle Brand Sea Salt Potato Chips")
        XCTAssertLessThan(Match.relevance(query: "potato chips", name: "Russet Potatoes 5 lb Bag"), Match.relevant, "Russet Potatoes 5 lb Bag")
    }
    func testBlueberries() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "blueberries", name: "Blueberries 1 pint"), Match.relevant, "Blueberries 1 pint")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "blueberries", name: "Driscoll's Blueberries 6 oz"), Match.relevant, "Driscoll's Blueberries 6 oz")
        XCTAssertLessThan(Match.relevance(query: "blueberries", name: "Blueberry Muffins"), Match.relevant, "Blueberry Muffins")
        XCTAssertLessThan(Match.relevance(query: "blueberries", name: "Frozen Blueberries Wyman's"), Match.relevant, "Frozen Blueberries Wyman's")
        XCTAssertLessThan(Match.relevance(query: "blueberries", name: "Blueberry Yogurt"), Match.relevant, "Blueberry Yogurt")
    }
    func testBread() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bread", name: "Wonder Classic White Bread"), Match.relevant, "Wonder Classic White Bread")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bread", name: "Nature's Own Honey Wheat Bread"), Match.relevant, "Nature's Own Honey Wheat Bread")
        XCTAssertLessThan(Match.relevance(query: "bread", name: "Bread Crumbs Progresso"), Match.relevant, "Bread Crumbs Progresso")
        XCTAssertLessThan(Match.relevance(query: "bread", name: "Banana Bread Mix"), Match.relevant, "Banana Bread Mix")
    }
    func testPeanutButter() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "peanut butter", name: "Jif Creamy Peanut Butter"), Match.relevant, "Jif Creamy Peanut Butter")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "peanut butter", name: "Skippy Super Chunk Peanut Butter"), Match.relevant, "Skippy Super Chunk Peanut Butter")
        XCTAssertLessThan(Match.relevance(query: "peanut butter", name: "Reese's Peanut Butter Cups"), Match.relevant, "Reese's Peanut Butter Cups")
        XCTAssertLessThan(Match.relevance(query: "peanut butter", name: "Peanut Butter Crackers Lance"), Match.relevant, "Peanut Butter Crackers Lance")
    }
    func testTurkeyLunchMeat() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey lunch meat", name: "Oscar Mayer Deli Fresh Oven Roasted Turkey Breast Lunch Meat"), Match.relevant, "Oscar Mayer Deli Fresh Oven Roasted Turkey Breast Lunch Meat")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey lunch meat", name: "Hillshire Farm Ultra Thin Honey Roasted Turkey Lunch Meat"), Match.relevant, "Hillshire Farm Ultra Thin Honey Roasted Turkey Lunch Meat")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey lunch meat", name: "Oscar Mayer Deli Fresh Oven Roasted Turkey Breast"), Match.relevant, "Oscar Mayer Deli Fresh Oven Roasted Turkey Breast")
        XCTAssertLessThan(Match.relevance(query: "turkey lunch meat", name: "Jennie-O Ground Turkey"), Match.relevant, "Jennie-O Ground Turkey")
    }
    func testStringCheese() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "string cheese", name: "Frigo Cheese Heads String Cheese 12 ct"), Match.relevant, "Frigo Cheese Heads String Cheese 12 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "string cheese", name: "Sargento Light String Cheese"), Match.relevant, "Sargento Light String Cheese")
    }
    func testGranolaBars() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "granola bars", name: "Nature Valley Crunchy Granola Bars Oats n Honey"), Match.relevant, "Nature Valley Crunchy Granola Bars Oats n Honey")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "granola bars", name: "Quaker Chewy Granola Bars"), Match.relevant, "Quaker Chewy Granola Bars")
    }
    func testApples() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "apples", name: "Gala Apples 3 lb Bag"), Match.relevant, "Gala Apples 3 lb Bag")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "apples", name: "Honeycrisp Apples"), Match.relevant, "Honeycrisp Apples")
        XCTAssertLessThan(Match.relevance(query: "apples", name: "Mott's Applesauce"), Match.relevant, "Mott's Applesauce")
        XCTAssertLessThan(Match.relevance(query: "apples", name: "Apple Juice Mott's"), Match.relevant, "Apple Juice Mott's")
        XCTAssertLessThan(Match.relevance(query: "apples", name: "Apple Pie"), Match.relevant, "Apple Pie")
    }
    func testJuiceBoxes() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "juice boxes", name: "Juicy Juice 100% Juice Boxes Apple 8 ct"), Match.relevant, "Juicy Juice 100% Juice Boxes Apple 8 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "juice boxes", name: "Honest Kids Juice Boxes"), Match.relevant, "Honest Kids Juice Boxes")
    }
    func testBrats() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "brats", name: "Johnsonville Original Brats"), Match.relevant, "Johnsonville Original Brats")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "brats", name: "Johnsonville Beer Brats"), Match.relevant, "Johnsonville Beer Brats")
    }
    func testPotatoSalad() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "potato salad", name: "Deli Potato Salad Classic"), Match.relevant, "Deli Potato Salad Classic")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "potato salad", name: "Reser's American Potato Salad"), Match.relevant, "Reser's American Potato Salad")
    }
    func testChips() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chips", name: "Lay's Classic Potato Chips"), Match.relevant, "Lay's Classic Potato Chips")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chips", name: "Tostitos Tortilla Chips"), Match.relevant, "Tostitos Tortilla Chips")
        XCTAssertLessThan(Match.relevance(query: "chips", name: "Nestle Toll House Chocolate Chips"), Match.relevant, "Nestle Toll House Chocolate Chips")
    }
    func testHalloweenCandy() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "halloween candy", name: "Hershey's Halloween Candy Assortment Snack Size"), Match.relevant, "Hershey's Halloween Candy Assortment Snack Size")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "halloween candy", name: "Mars Halloween Candy Variety Pack"), Match.relevant, "Mars Halloween Candy Variety Pack")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "halloween candy", name: "Mars & Chocolate Halloween Candy Variety Bulk"), Match.relevant, "Mars & Chocolate Halloween Candy Variety Bulk")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "halloween candy", name: "Child's Play Individually Wrapped Assorted Halloween Candy"), Match.relevant, "Child's Play Individually Wrapped Assorted Halloween Candy")
        XCTAssertLessThan(Match.relevance(query: "halloween candy", name: "Jet-Puffed Candy Corn Shaped Halloween Fall Marshmallows"), Match.relevant, "Jet-Puffed Candy Corn Shaped Halloween Fall Marshmallows")
    }
    func testPumpkin() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pie Pumpkin"), Match.relevant, "Pie Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Carving Pumpkin Large"), Match.relevant, "Carving Pumpkin Large")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pumpkin"), Match.relevant, "Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Jumbo Pumpkin"), Match.relevant, "Jumbo Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Halloween Pumpkins"), Match.relevant, "Halloween Pumpkins")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Rent's Due Ranch Local Organic |Jack-O-Lantern Pumpkins"), Match.relevant, "Rent's Due Ranch Local Organic |Jack-O-Lantern Pumpkins")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Heirloom Pumpkins, Each, Assorted Colors"), Match.relevant, "Heirloom Pumpkins, Each, Assorted Colors")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Sugar Pie Pumpkin"), Match.relevant, "Sugar Pie Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Orange Pumpkin Medium - Weight Between 10-15 Lb"), Match.relevant, "Orange Pumpkin Medium - Weight Between 10-15 Lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Large Carving Pumpkin"), Match.relevant, "Large Carving Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pumpkin, Casper"), Match.relevant, "Pumpkin, Casper")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pumpkin, Sparkler"), Match.relevant, "Pumpkin, Sparkler")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pie Pumpkins"), Match.relevant, "Pie Pumpkins")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Heirloom Pumpkin"), Match.relevant, "Heirloom Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Libby's Pumpkin Pie Mix"), Match.relevant, "Libby's Pumpkin Pie Mix")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Pumpkin Spice Coffee Creamer"), Match.relevant, "Pumpkin Spice Coffee Creamer")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Pumpkin Seeds"), Match.relevant, "Pumpkin Seeds")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Licensed LSU Tigers Pumpkin"), Match.relevant, "Licensed LSU Tigers Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Lil' Tiger Stripe Pumpkin"), Match.relevant, "Lil' Tiger Stripe Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Mini Pumpkin"), Match.relevant, "Mini Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Wee B Little Mini Orange Pumpkin"), Match.relevant, "Wee B Little Mini Orange Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "PUMPKIN JACK BE LITTLE"), Match.relevant, "PUMPKIN JACK BE LITTLE")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Lolita Ornamental Pumpkin"), Match.relevant, "Lolita Ornamental Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Kercher's Sunrise Orchards Fall Pumpkin Decor"), Match.relevant, "Kercher's Sunrise Orchards Fall Pumpkin Decor")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Meijer Corporate Seasonal Hot Pink Halloween Pumpkin Pail"), Match.relevant, "Meijer Corporate Seasonal Hot Pink Halloween Pumpkin Pail")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "SYLVANIA LED Battery-Operated Ghost Pumpkin Bat"), Match.relevant, "SYLVANIA LED Battery-Operated Ghost Pumpkin Bat")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Ten Little Pumpkins Book"), Match.relevant, "Ten Little Pumpkins Book")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Wellsley Farms 12 Inch Pumpkin Pie"), Match.relevant, "Wellsley Farms 12 Inch Pumpkin Pie")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Poppin Pumpkin Snaps"), Match.relevant, "Poppin Pumpkin Snaps")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Tiger Striped Pumpkin"), Match.relevant, "Tiger Striped Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Kirkton House Pumpkins Vinyl Tablecloth - 52\" X 70\""), Match.relevant, "Kirkton House Pumpkins Vinyl Tablecloth - 52\" X 70\"")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Klein International Glow Fun Pumpkin Eye Mask"), Match.relevant, "Klein International Glow Fun Pumpkin Eye Mask")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "The Halloween Collection Pumpkin Ice Mold"), Match.relevant, "The Halloween Collection Pumpkin Ice Mold")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Bendon Pumpkins Halloween Scratch Art"), Match.relevant, "Bendon Pumpkins Halloween Scratch Art")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Crofton Pumpkin Silicone Baking Pans"), Match.relevant, "Crofton Pumpkin Silicone Baking Pans")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Pumpkin Masters 3 in 1 Light"), Match.relevant, "Pumpkin Masters 3 in 1 Light")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "PPI Spooky Pumpkin Balloon"), Match.relevant, "PPI Spooky Pumpkin Balloon")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Klein International Glow Pumpkin Wand"), Match.relevant, "Klein International Glow Pumpkin Wand")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Pumpkin Porter 6pk"), Match.relevant, "Pumpkin Porter 6pk")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "Kirkton House Fall Napkins, Pumpkin"), Match.relevant, "Kirkton House Fall Napkins, Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin", name: "BGL Pumpkin RSN"), Match.relevant, "BGL Pumpkin RSN")
    }
    func testAppleCider() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "apple cider", name: "Martinelli's Apple Cider"), Match.relevant, "Martinelli's Apple Cider")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "apple cider", name: "Fresh Pressed Apple Cider 1 gal"), Match.relevant, "Fresh Pressed Apple Cider 1 gal")
        XCTAssertLessThan(Match.relevance(query: "apple cider", name: "Bragg Apple Cider Vinegar"), Match.relevant, "Bragg Apple Cider Vinegar")
        XCTAssertLessThan(Match.relevance(query: "apple cider", name: "Angry Orchard Hard Cider"), Match.relevant, "Angry Orchard Hard Cider")
    }
    func testCaramelApples() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "caramel apples", name: "Caramel Apples 4 ct"), Match.relevant, "Caramel Apples 4 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "caramel apples", name: "Gourmet Caramel Apples 2 ct"), Match.relevant, "Gourmet Caramel Apples 2 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "caramel apples", name: "Tastee Caramel Apples"), Match.relevant, "Tastee Caramel Apples")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "caramel apples", name: "Affy Tapple Plain Caramel Apples"), Match.relevant, "Affy Tapple Plain Caramel Apples")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "caramel apples", name: "Caramel Apples"), Match.relevant, "Caramel Apples")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "caramel apples", name: "Daffy Farms Red Caramel Apple"), Match.relevant, "Daffy Farms Red Caramel Apple")
        XCTAssertLessThan(Match.relevance(query: "caramel apples", name: "Lucky Leaf Caramel Apple Fruit Filling"), Match.relevant, "Lucky Leaf Caramel Apple Fruit Filling")
        XCTAssertLessThan(Match.relevance(query: "caramel apples", name: "HD Designs® Harvest Caramel Apple Scented Wax Melts"), Match.relevant, "HD Designs® Harvest Caramel Apple Scented Wax Melts")
        XCTAssertLessThan(Match.relevance(query: "caramel apples", name: "Tootsie Pops Assorted Caramel Apple Pops Variety Pack"), Match.relevant, "Tootsie Pops Assorted Caramel Apple Pops Variety Pack")
    }
    func testWholeTurkey() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "whole turkey", name: "Butterball Whole Turkey Frozen 12-16 lb"), Match.relevant, "Butterball Whole Turkey Frozen 12-16 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "whole turkey", name: "Jennie-O Whole Turkey"), Match.relevant, "Jennie-O Whole Turkey")
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Turkey Breast Deli Sliced"), Match.relevant, "Turkey Breast Deli Sliced")
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Honeysuckle White Whole Turkey Breast"), Match.relevant, "Honeysuckle White Whole Turkey Breast")
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Kirkwood Ground Turkey"), Match.relevant, "Kirkwood Ground Turkey")
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "TURKEY WING CUT UP"), Match.relevant, "TURKEY WING CUT UP")
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Turkey Centerpiece"), Match.relevant, "Turkey Centerpiece")
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Reynolds Kitchens Turkey Size Oven Bags"), Match.relevant, "Reynolds Kitchens Turkey Size Oven Bags")
    }
    func testStuffing() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "stuffing", name: "Stove Top Stuffing Mix Turkey"), Match.relevant, "Stove Top Stuffing Mix Turkey")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "stuffing", name: "Pepperidge Farm Herb Seasoned Stuffing"), Match.relevant, "Pepperidge Farm Herb Seasoned Stuffing")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "stuffing", name: "Pepperidge Farm Herb Seasoned Classic Stuffing"), Match.relevant, "Pepperidge Farm Herb Seasoned Classic Stuffing")
    }
    func testCranberrySauce() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cranberry sauce", name: "Ocean Spray Jellied Cranberry Sauce"), Match.relevant, "Ocean Spray Jellied Cranberry Sauce")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cranberry sauce", name: "Ocean Spray Whole Berry Cranberry Sauce"), Match.relevant, "Ocean Spray Whole Berry Cranberry Sauce")
        XCTAssertLessThan(Match.relevance(query: "cranberry sauce", name: "Ocean Spray Cranberry Juice Cocktail"), Match.relevant, "Ocean Spray Cranberry Juice Cocktail")
    }
    func testSweetPotatoes() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sweet potatoes", name: "Sweet Potatoes per lb"), Match.relevant, "Sweet Potatoes per lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sweet potatoes", name: "Organic Sweet Potatoes 3 lb"), Match.relevant, "Organic Sweet Potatoes 3 lb")
        XCTAssertLessThan(Match.relevance(query: "sweet potatoes", name: "Alexia Sweet Potato Fries"), Match.relevant, "Alexia Sweet Potato Fries")
        XCTAssertLessThan(Match.relevance(query: "sweet potatoes", name: "Garden Sweet Russet Potato"), Match.relevant, "Garden Sweet Russet Potato")
    }
    func testRussetPotatoes() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "russet potatoes", name: "Russet Potatoes 5 lb Bag"), Match.relevant, "Russet Potatoes 5 lb Bag")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "russet potatoes", name: "Idaho Russet Potatoes 10 lb"), Match.relevant, "Idaho Russet Potatoes 10 lb")
        XCTAssertLessThan(Match.relevance(query: "russet potatoes", name: "Russet Potato Chips"), Match.relevant, "Russet Potato Chips")
    }
    func testGreenBeans() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "green beans", name: "Fresh Green Beans per lb"), Match.relevant, "Fresh Green Beans per lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "green beans", name: "Del Monte Cut Green Beans"), Match.relevant, "Del Monte Cut Green Beans")
        XCTAssertLessThan(Match.relevance(query: "green beans", name: "Green Bean Casserole French's Crispy Fried Onions"), Match.relevant, "Green Bean Casserole French's Crispy Fried Onions")
    }
    func testButter() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "butter", name: "Land O Lakes Salted Butter 4 Sticks"), Match.relevant, "Land O Lakes Salted Butter 4 Sticks")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "butter", name: "Kerrygold Pure Irish Butter"), Match.relevant, "Kerrygold Pure Irish Butter")
        XCTAssertLessThan(Match.relevance(query: "butter", name: "Jif Creamy Peanut Butter"), Match.relevant, "Jif Creamy Peanut Butter")
        XCTAssertLessThan(Match.relevance(query: "butter", name: "Butter Popcorn Orville"), Match.relevant, "Butter Popcorn Orville")
        XCTAssertLessThan(Match.relevance(query: "butter", name: "Country Crock Spread"), Match.relevant, "Country Crock Spread")
        XCTAssertLessThan(Match.relevance(query: "butter", name: "Musselman's Apple Butter"), Match.relevant, "Musselman's Apple Butter")
        XCTAssertLessThan(Match.relevance(query: "butter", name: "Trader Joe's Speculoos Cookie Butter"), Match.relevant, "Trader Joe's Speculoos Cookie Butter")
    }
    func testHeavyCream() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "heavy cream", name: "Horizon Organic Heavy Whipping Cream"), Match.relevant, "Horizon Organic Heavy Whipping Cream")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "heavy cream", name: "Great Value Heavy Whipping Cream 16 oz"), Match.relevant, "Great Value Heavy Whipping Cream 16 oz")
        XCTAssertLessThan(Match.relevance(query: "heavy cream", name: "Coffee Mate Creamer"), Match.relevant, "Coffee Mate Creamer")
    }
    func testPumpkinPieFilling() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin pie filling", name: "Comstock Pumpkin Pie Filling"), Match.relevant, "Comstock Pumpkin Pie Filling")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin pie filling", name: "Libby's Easy Pumpkin Pie Filling Mix"), Match.relevant, "Libby's Easy Pumpkin Pie Filling Mix")
    }
    func testPumpkinPuree() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin puree", name: "Libby's 100% Pure Pumpkin"), Match.relevant, "Libby's 100% Pure Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin puree", name: "Baker's Corner 100% Pure Pumpkin"), Match.relevant, "Baker's Corner 100% Pure Pumpkin")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin puree", name: "Organic Pumpkin Puree"), Match.relevant, "Organic Pumpkin Puree")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin puree", name: "365 Organic Pumpkin Puree 15 oz"), Match.relevant, "365 Organic Pumpkin Puree 15 oz")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Libby's Easy Pumpkin Pie Mix"), Match.relevant, "Libby's Easy Pumpkin Pie Mix")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Pumpkin Pie"), Match.relevant, "Pumpkin Pie")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Pie Pumpkin"), Match.relevant, "Pie Pumpkin")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Pumpkin Spice Coffee"), Match.relevant, "Pumpkin Spice Coffee")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Pumpkin Bread Mix"), Match.relevant, "Pumpkin Bread Mix")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Pumpkin Spice Latte Creamer"), Match.relevant, "Pumpkin Spice Latte Creamer")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "Pumpkin Seeds"), Match.relevant, "Pumpkin Seeds")
        XCTAssertLessThan(Match.relevance(query: "pumpkin puree", name: "McCormick Pumpkin Pie Spice"), Match.relevant, "McCormick Pumpkin Pie Spice")
    }
    func testPieCrust() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pie crust", name: "Pillsbury Refrigerated Pie Crusts 2 ct"), Match.relevant, "Pillsbury Refrigerated Pie Crusts 2 ct")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pie crust", name: "Keebler Ready Crust Graham Pie Crust"), Match.relevant, "Keebler Ready Crust Graham Pie Crust")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pie crust", name: "Marie Callender's Deep Dish Pie Shells"), Match.relevant, "Marie Callender's Deep Dish Pie Shells")
        XCTAssertLessThan(Match.relevance(query: "pie crust", name: "Mrs. Smith's Original Flaky Crust Dutch Apple Pie"), Match.relevant, "Mrs. Smith's Original Flaky Crust Dutch Apple Pie")
        XCTAssertLessThan(Match.relevance(query: "pie crust", name: "Pie Crust Shield"), Match.relevant, "Pie Crust Shield")
    }
    func testCelery() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "celery", name: "Celery Stalk"), Match.relevant, "Celery Stalk")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "celery", name: "Organic Celery Hearts"), Match.relevant, "Organic Celery Hearts")
        XCTAssertLessThan(Match.relevance(query: "celery", name: "Celery Salt McCormick"), Match.relevant, "Celery Salt McCormick")
        XCTAssertLessThan(Match.relevance(query: "celery", name: "Celery Seed"), Match.relevant, "Celery Seed")
        XCTAssertLessThan(Match.relevance(query: "celery", name: "Celery Root (Knob)"), Match.relevant, "Celery Root (Knob)")
    }
    func testOnions() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Yellow Onions 3 lb Bag"), Match.relevant, "Yellow Onions 3 lb Bag")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Red Onion"), Match.relevant, "Red Onion")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Fresh Yellow Onions"), Match.relevant, "Fresh Yellow Onions")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Pearl Onions"), Match.relevant, "Pearl Onions")
        XCTAssertLessThan(Match.relevance(query: "onions", name: "French's Crispy Fried Onions"), Match.relevant, "French's Crispy Fried Onions")
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Onion Powder McCormick"), Match.relevant, "Onion Powder McCormick")
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Onion Rings Frozen"), Match.relevant, "Onion Rings Frozen")
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Green Onions (Scallions)"), Match.relevant, "Green Onions (Scallions)")
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Spring Onions"), Match.relevant, "Spring Onions")
    }
    func testChickenBroth() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chicken broth", name: "Swanson Chicken Broth 32 oz"), Match.relevant, "Swanson Chicken Broth 32 oz")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chicken broth", name: "Pacific Organic Free Range Chicken Broth"), Match.relevant, "Pacific Organic Free Range Chicken Broth")
    }
    func testFlour() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "flour", name: "Gold Medal All Purpose Flour 5 lb"), Match.relevant, "Gold Medal All Purpose Flour 5 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "flour", name: "King Arthur Unbleached All-Purpose Flour"), Match.relevant, "King Arthur Unbleached All-Purpose Flour")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "flour", name: "King Arthur Unbleached Bread Flour 5 lb"), Match.relevant, "King Arthur Unbleached Bread Flour 5 lb")
        XCTAssertLessThan(Match.relevance(query: "flour", name: "Flour Tortillas Mission"), Match.relevant, "Flour Tortillas Mission")
    }
    func testSugar() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sugar", name: "Domino Granulated Sugar 4 lb"), Match.relevant, "Domino Granulated Sugar 4 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "sugar", name: "C&H Pure Cane Sugar"), Match.relevant, "C&H Pure Cane Sugar")
        XCTAssertLessThan(Match.relevance(query: "sugar", name: "Sugar Cookies"), Match.relevant, "Sugar Cookies")
        XCTAssertLessThan(Match.relevance(query: "sugar", name: "Sugar Free Jell-O"), Match.relevant, "Sugar Free Jell-O")
    }
    func testChocolateChips() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chocolate chips", name: "Nestle Toll House Semi-Sweet Chocolate Chips"), Match.relevant, "Nestle Toll House Semi-Sweet Chocolate Chips")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chocolate chips", name: "Ghirardelli Semi-Sweet Chocolate Chips"), Match.relevant, "Ghirardelli Semi-Sweet Chocolate Chips")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chocolate chips", name: "Nestle Toll House Semi-Sweet Chocolate Morsels 12 oz"), Match.relevant, "Nestle Toll House Semi-Sweet Chocolate Morsels 12 oz")
        XCTAssertLessThan(Match.relevance(query: "chocolate chips", name: "Chips Ahoy Chocolate Chip Cookies"), Match.relevant, "Chips Ahoy Chocolate Chip Cookies")
    }
    func testEggnog() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "eggnog", name: "Southern Comfort Eggnog"), Match.relevant, "Southern Comfort Eggnog")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "eggnog", name: "Horizon Organic Eggnog"), Match.relevant, "Horizon Organic Eggnog")
    }
    func testCreamCheese() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cream cheese", name: "Philadelphia Original Cream Cheese Brick"), Match.relevant, "Philadelphia Original Cream Cheese Brick")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cream cheese", name: "Great Value Cream Cheese 8 oz"), Match.relevant, "Great Value Cream Cheese 8 oz")
        XCTAssertLessThan(Match.relevance(query: "cream cheese", name: "Pillsbury Cream Cheese Frosting"), Match.relevant, "Pillsbury Cream Cheese Frosting")
    }
    func testVegetableOil() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "vegetable oil", name: "Crisco Pure Vegetable Oil 48 fl oz"), Match.relevant, "Crisco Pure Vegetable Oil 48 fl oz")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "vegetable oil", name: "Wesson Vegetable Oil"), Match.relevant, "Wesson Vegetable Oil")
        XCTAssertLessThan(Match.relevance(query: "vegetable oil", name: "Season Brand Sardines in Vegetable Oil"), Match.relevant, "Season Brand Sardines in Vegetable Oil")
    }
    func testApplesauce() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "applesauce", name: "Mott's Original Applesauce"), Match.relevant, "Mott's Original Applesauce")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "applesauce", name: "Musselman's Unsweetened Applesauce"), Match.relevant, "Musselman's Unsweetened Applesauce")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "applesauce", name: "Musselman's Cinnamon Applesauce"), Match.relevant, "Musselman's Cinnamon Applesauce")
    }
    func testBrisket() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "brisket", name: "Beef Brisket Flat Cut"), Match.relevant, "Beef Brisket Flat Cut")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "brisket", name: "Whole Packer Beef Brisket"), Match.relevant, "Whole Packer Beef Brisket")
        XCTAssertLessThan(Match.relevance(query: "brisket", name: "Corned Beef Brisket Point Cut"), Match.relevant, "Corned Beef Brisket Point Cut")
        XCTAssertLessThan(Match.relevance(query: "brisket", name: "CP6 Pork Brisket Sparerib Strip"), Match.relevant, "CP6 Pork Brisket Sparerib Strip")
    }
    func testGhee() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ghee", name: "4th & Heart Original Ghee"), Match.relevant, "4th & Heart Original Ghee")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ghee", name: "Ancient Organics Ghee"), Match.relevant, "Ancient Organics Ghee")
    }
    func testBasmatiRice() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "basmati rice", name: "Royal Basmati Rice 10 lb"), Match.relevant, "Royal Basmati Rice 10 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "basmati rice", name: "Tilda Pure Basmati Rice"), Match.relevant, "Tilda Pure Basmati Rice")
    }
    func testLentils() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "lentils", name: "Goya Lentils 16 oz"), Match.relevant, "Goya Lentils 16 oz")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "lentils", name: "Bob's Red Mill Red Lentils"), Match.relevant, "Bob's Red Mill Red Lentils")
        XCTAssertLessThan(Match.relevance(query: "lentils", name: "Lentil Soup Progresso"), Match.relevant, "Lentil Soup Progresso")
    }
    func testMilk() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "milk", name: "Great Value Whole Milk 1 gal"), Match.relevant, "Great Value Whole Milk 1 gal")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "milk", name: "Lactaid 2% Reduced Fat Milk"), Match.relevant, "Lactaid 2% Reduced Fat Milk")
        XCTAssertLessThan(Match.relevance(query: "milk", name: "Hershey's Milk Chocolate Bar"), Match.relevant, "Hershey's Milk Chocolate Bar")
        XCTAssertLessThan(Match.relevance(query: "milk", name: "Milk Bone Dog Treats"), Match.relevant, "Milk Bone Dog Treats")
        XCTAssertLessThan(Match.relevance(query: "milk", name: "Nesquik Chocolate Milk"), Match.relevant, "Nesquik Chocolate Milk")
    }
    func testCashews() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cashews", name: "Planters Deluxe Whole Cashews"), Match.relevant, "Planters Deluxe Whole Cashews")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "cashews", name: "Kirkland Signature Whole Fancy Cashews"), Match.relevant, "Kirkland Signature Whole Fancy Cashews")
    }
    func testDumplingWrappers() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "dumpling wrappers", name: "Twin Marquis Dumpling Wrappers"), Match.relevant, "Twin Marquis Dumpling Wrappers")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "dumpling wrappers", name: "Nasoya Round Wraps Dumpling Wrappers"), Match.relevant, "Nasoya Round Wraps Dumpling Wrappers")
        XCTAssertLessThan(Match.relevance(query: "dumpling wrappers", name: "Bibigo Pork Dumplings"), Match.relevant, "Bibigo Pork Dumplings")
    }
    func testGroundPork() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ground pork", name: "Ground Pork 1 lb"), Match.relevant, "Ground Pork 1 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "ground pork", name: "Smithfield Ground Pork"), Match.relevant, "Smithfield Ground Pork")
        XCTAssertLessThan(Match.relevance(query: "ground pork", name: "Jimmy Dean Pork Sausage"), Match.relevant, "Jimmy Dean Pork Sausage")
    }
    func testNoodles() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "noodles", name: "Nissin Chow Mein Noodles"), Match.relevant, "Nissin Chow Mein Noodles")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "noodles", name: "Lo Mein Noodles"), Match.relevant, "Lo Mein Noodles")
    }
    func testMandarins() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "mandarins", name: "Cuties Clementine Mandarins 3 lb"), Match.relevant, "Cuties Clementine Mandarins 3 lb")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "mandarins", name: "Halos Mandarins"), Match.relevant, "Halos Mandarins")
        XCTAssertLessThan(Match.relevance(query: "mandarins", name: "Dole Mandarin Oranges in Syrup"), Match.relevant, "Dole Mandarin Oranges in Syrup")
    }
    func testBokChoy() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bok choy", name: "Baby Bok Choy"), Match.relevant, "Baby Bok Choy")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "bok choy", name: "Bok Choy per lb"), Match.relevant, "Bok Choy per lb")
    }
    func testDates() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "dates", name: "Medjool Dates"), Match.relevant, "Medjool Dates")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "dates", name: "Sun-Maid Pitted Dates"), Match.relevant, "Sun-Maid Pitted Dates")
    }
    func testLamb() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "lamb", name: "Lamb Loin Chops"), Match.relevant, "Lamb Loin Chops")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "lamb", name: "Ground Lamb 1 lb"), Match.relevant, "Ground Lamb 1 lb")
        XCTAssertLessThan(Match.relevance(query: "lamb", name: "Lamb Chop Dog Toy"), Match.relevant, "Lamb Chop Dog Toy")
    }
    func testYogurt() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "yogurt", name: "Chobani Plain Greek Yogurt"), Match.relevant, "Chobani Plain Greek Yogurt")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "yogurt", name: "Dannon Plain Whole Milk Yogurt 32 oz"), Match.relevant, "Dannon Plain Whole Milk Yogurt 32 oz")
        XCTAssertLessThan(Match.relevance(query: "yogurt", name: "Yogurt Covered Pretzels"), Match.relevant, "Yogurt Covered Pretzels")
        XCTAssertLessThan(Match.relevance(query: "yogurt", name: "Yogurt Raisins"), Match.relevant, "Yogurt Raisins")
    }
    func testPistachios() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pistachios", name: "Wonderful Pistachios Roasted & Salted"), Match.relevant, "Wonderful Pistachios Roasted & Salted")
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pistachios", name: "Kirkland Signature Shelled Pistachios"), Match.relevant, "Kirkland Signature Shelled Pistachios")
        XCTAssertLessThan(Match.relevance(query: "pistachios", name: "Pistachio Ice Cream"), Match.relevant, "Pistachio Ice Cream")
    }
}
// END GENERATED HOLIDAY MATRIX

/// Multi-buy weekly-ad terms, found during App Store screenshot capture on 2026-10-20: Fresh Thyme
/// ZIP 60618, Flipp item 1045842565 Chobani is "10 for $10.00". The search result has price 10 and
/// no pre_price_text; the item's detail has pre "10 for" and original_price 18.9 (ten at $1.89).
/// Same values as test/qa-multibuy-terms.test.js.
final class FlippMultiBuyTermsTests: XCTestCase {
    private let item = FlippSource.FlyerItem(id: 1045842565, flyerId: 7001, name: "Chobani Greek, Less Sugar, No Sugar or Flip Yogurt", brand: "",
                                             price: "10", discount: nil, image: nil, validFrom: nil, validTo: nil)
    private func itemDetail(pre: String? = "10 for", story: String? = nil, original: Double? = 18.9, current: Double? = 10) -> FlippSource.Detail {
        FlippSource.Detail(description: "4.5-5.3 oz", pre: pre, priceText: nil, post: nil, story: story, original: original, current: current,
                           disclaimer: nil, dollarsOff: nil, percentOff: nil, externalCategory: nil)
    }

    /// DEFECT: compared with $18.90 for all ten, one cup at $1.00 read as 95% off.
    func testBundleRegularPriceIsReadPerUnit() {
        let d = FlippSource.deal(item: item, detail: itemDetail(), retailerId: "freshthyme", merchant: "Fresh Thyme")
        XCTAssertEqual(d.priceText, "10 for $10.00")
        XCTAssertEqual(d.qty, 10)
        XCTAssertEqual(d.each, 1)
        XCTAssertEqual(d.regular, 1.89)
        XCTAssertEqual(d.pctOff, 47)
    }

    /// DEFECT: the ad's "save up to $8.90" and the percent off tell the same story.
    func testSaveUpToAgreesWithPercentOff() {
        let d = FlippSource.deal(item: item, detail: itemDetail(story: "SAVE UP TO $8.90"), retailerId: "freshthyme", merchant: "Fresh Thyme")
        XCTAssertEqual(d.pctOff, 47)
        XCTAssertEqual(((d.regular ?? 0) - (d.each ?? 0)) * Double(d.qty), 8.9, accuracy: 0.005)
    }

    /// DEFECT: a bare "10 for" made the terms ten for $1.00.
    func testBareMultiplierIsReadAgainstTheTotal() {
        let d = FlippSource.deal(item: item, detail: itemDetail(), retailerId: "freshthyme", merchant: "Fresh Thyme")
        XCTAssertEqual(d.terms?.kind, .multi)
        XCTAssertEqual(d.terms?.total, 10)
        XCTAssertEqual(d.terms?.each, 1)
    }

    /// DEFECT: a search hit without its multiplier counted as enriched, so the deal screen showed
    /// "$10.00" as one cup's price and never fetched the terms.
    func testSearchHitWithoutMultiplierIsPending() {
        var search = itemDetail(pre: nil)
        search.description = nil
        search.partial = true
        let d = FlippSource.deal(item: item, detail: search, retailerId: "freshthyme", merchant: "Fresh Thyme")
        XCTAssertFalse(d.enriched)
        XCTAssertTrue(d.termsPending)
    }

    /// DEFECT: a deal shown before enrichment (qty 1, "$10.00") is rebuilt from the item's detail
    /// when the deal screen reads it.
    func testUnenrichedDealIsRebuiltFromItsDetail() {
        let before = FlippSource.deal(item: item, detail: nil, retailerId: "freshthyme", merchant: "Fresh Thyme")
        XCTAssertTrue(before.termsPending)
        XCTAssertEqual(before.qty, 1)
        let after = FlippSource.deal(before, detail: itemDetail())
        XCTAssertFalse(after.termsPending)
        XCTAssertEqual(after.priceText, "10 for $10.00")
        XCTAssertEqual(after.each, 1)
        XCTAssertEqual(after.pctOff, 47)
        XCTAssertEqual(after.id, before.id)
    }

    /// control: a unit regular price below the bundle total is left alone.
    func testUnitRegularPriceIsLeftAlone() {
        let d = FlippSource.deal(item: item, detail: itemDetail(pre: "2 for", original: 3.49, current: 5), retailerId: "jewel", merchant: "Jewel-Osco")
        XCTAssertEqual(d.regular, 3.49)
        XCTAssertEqual(d.each, 2.5)
        XCTAssertEqual(d.pctOff, 28)
    }
}

/// The third Halloween QA pass (ops/coverage/halloween-qa-2026-10-24.md), bugs 1, 2 and 4, held to
/// the same cases as test/qa-halloween-round3.test.js. Bug 3 is the deals card's wording, which that
/// file checks in ios/App/UI/Deals/DealsView.swift.
final class HalloweenRound3Tests: XCTestCase {
    private func make(_ store: String, _ name: String, _ size: String, _ price: Double, soldBy: SoldBy = .each, estEach: Double? = nil, category: String? = "Pumpkin") -> Product {
        ProductFactory.make(ProductInput(storeId: store, id: "\(store)-\(name)", name: name, sizeText: size, price: price, soldBy: soldBy, estEach: estEach, category: category))!
    }

    /// DEFECT 1: ALDI's vinyl tablecloth and Fry's eye mask were the best pumpkins in Phoenix.
    func testNonFoodIsNotAPumpkinWithItsSizeAndAisle() {
        let cloth = make("aldi", "Kirkton House Pumpkins Vinyl Tablecloth - 52\" X 70\"", "1 ea", 3.39, category: "Seasonal")
        let mask = make("frys", "Klein International Glow Fun Pumpkin Eye Mask", "3 ct", 4.99, category: nil)
        for p in [cloth, mask] {
            XCTAssertLessThan(Compare.score(query: "pumpkin", [p])[0].score, Match.relevant, p.name)
        }
        let (_, stores) = Compare.bestPerStore(query: "pumpkin", results: ["aldi": [cloth], "frys": [mask, make("frys", "Large Carving Pumpkin", "1 ea", 5.99)]])
        XCTAssertEqual(Array(stores.keys), ["frys"])
        XCTAssertEqual(stores["frys"]?.product.name, "Large Carving Pumpkin")
    }

    func testTheNonFoodTrapIsGeneralAndAskingFindsIt() {
        XCTAssertLessThan(Match.relevance(query: "caramel apples", name: "Caramel Apple Silicone Candy Mold"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "candy corn", name: "Candy Corn Costume"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "apple cider", name: "Apple Cider Scented Wax Melts"), Match.relevant)
        for (q, n) in [("cake pans", "Wilton Cake Pans"), ("candles", "Birthday Candles"), ("light cream", "Light Cream"), ("tuna", "Light Tuna in Water"),
                       ("pan de muerto", "Pan de Muerto"), ("halloween candy", "Halloween Candy Wands")] {
            XCTAssertGreaterThanOrEqual(Match.relevance(query: q, name: n), Match.relevant, "\(q) | \(n)")
        }
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pumpkin Cinderella", category: "Produce"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pumpkin", name: "Pumpkin Howden", soldBy: .lb), Match.relevant)
    }

    /// DEFECT 2: Fry's "Pumpkin", 13 lb at $7.99, is one pumpkin at $7.99; per-lb pumpkins are named.
    func testWeighedWholePumpkinIsOnePumpkin() {
        let frys = make("frys", "Pumpkin", "13 lb", 7.99)
        XCTAssertEqual(frys.unitPrice(.count)?.perBase, 7.99)
        XCTAssertEqual(frys.unitPrice(.count)?.est, false)
        XCTAssertGreaterThanOrEqual(Compare.score(query: "pumpkin", [frys])[0].score, Match.relevant)
        XCTAssertNil(make("walmart", "Great Value Pumpkin", "15 oz", 1.0, category: nil).unitPrice(.count))
        XCTAssertNil(make("x", "Pumpkin Seeds", "2 lb", 9.99, category: nil).unitPrice(.count))
    }

    func testPerLbPumpkinsAreNamedNotRanked() {
        let items = [
            make("bashas", "Pumpkin", "1 each", 0.44, soldBy: .lb),
            make("elsuper", "Pumpkin", "1 each", 0.33, soldBy: .lb, estEach: 0.66),
            make("frys", "Pumpkin", "13 lb", 7.99),
            make("sprouts", "Lolita Pumpkin", "1 ea", 2.19),
            make("walmart", "Large Carving Pumpkin", "1 ea", 4.97),
        ]
        let scored = Compare.score(query: "pumpkin", items)
        let dim = Compare.dominantDim(scored.filter { $0.score >= Match.relevant }.map(\.product))
        XCTAssertEqual(dim, .count)
        let aside = Compare.perLbAside(scored.map { ($0.product, $0.score) }, dim: dim)
        XCTAssertEqual(aside.map(\.storeId), ["elsuper", "bashas"])
        XCTAssertEqual(aside.map(\.perLb), [0.33, 0.44])
        for a in aside { XCTAssertNil(a.product.unitPrice(.count), "no invented per-pumpkin price") }
        XCTAssertTrue(Compare.perLbAside(scored.map { ($0.product, $0.score) }, dim: .weight).isEmpty)
        let line = Compare.perLbLine(aside, unitLabel: "each", storeName: { $0 == "elsuper" ? "El Super" : "Bashas'" })
        XCTAssertEqual(line, "Sold by the lb, so not ranked per each: El Super $0.33/lb, Bashas' $0.44/lb. Listed below.")
    }

    /// DEFECT 4: Halloween stays featured on Nov 1, with the after-Halloween line.
    func testHalloweenIsFeaturedTheDayAfter() {
        let cal = Calendar(identifier: .gregorian)
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: 30))! }
        for h in [0, 12, 23] {
            let first = Seasonal.featured(from: at(2026, 11, 1, h)).first
            XCTAssertEqual(first?.name, "Halloween", "Nov 1 \(h):30")
            XCTAssertEqual(first?.whenText, "was yesterday")
            XCTAssertEqual(first?.blurb, Seasonal.dayAfter["halloween"])
        }
        XCTAssertEqual(Seasonal.featured(from: at(2026, 11, 1)).map(\.name), ["Halloween", "Diwali"])
        let oct31 = Seasonal.featured(from: at(2026, 10, 31)).first
        XCTAssertEqual(oct31?.name, "Halloween")
        XCTAssertEqual(oct31?.dayAfter, false)
        XCTAssertFalse(Seasonal.featured(from: at(2026, 11, 2, 0)).contains { $0.name == "Halloween" })
        XCTAssertFalse(Seasonal.featured(from: at(2027, 1, 2)).contains { $0.name == "New Year’s" })
        XCTAssertFalse(Seasonal.featured(from: at(2026, 12, 26)).contains { $0.name == "Christmas" })
    }
}

/// The live rerun on the round-3 fixes (26 Oct): the whole-pumpkin rule must not read word order,
/// and a caramel apple flavour is not a caramel apple. Same cases as test/qa-halloween-round3.test.js.
final class HalloweenLiveRerunTests: XCTestCase {
    private func score(_ q: String, _ name: String, category: String? = nil, soldBy: SoldBy = .each) -> Double {
        Match.relevance(query: q, name: name, category: category, soldBy: soldBy)
    }

    func testNapkinsAndBagelsAreNotPumpkins() {
        for (n, c) in [("Kirkton House Fall Napkins, Pumpkin", nil), ("Kirkton House Fall Napkins, Pumpkin", "Paper Goods"), ("Kirkton House Fall Napkins, Pumpkin", "Party Supplies"),
                       ("BGL Pumpkin RSN", nil), ("BGL Pumpkin RSN", "Bakery"), ("Pumpkin", "Bakery"), ("Pumpkin", "Party Supplies"), ("Spice Muffin Pumpkin", nil)] as [(String, String?)] {
            XCTAssertLessThan(score("pumpkin", n, category: c), Match.relevant, "\(n) [\(c ?? "-")]")
        }
        XCTAssertLessThan(score("halloween candy", "Halloween Candy Corn Napkins"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("napkins", "Kirkton House Fall Napkins"), Match.relevant)
    }

    func testPumpkinNamesInAnyOrder() {
        for (n, c) in [("Pumpkin, Casper", nil), ("Pumpkin, Sparkler", nil), ("Pumpkin Cinderella", nil), ("Pie Pumpkins", nil), ("Heirloom Pumpkin", nil),
                       ("Pumpkin", "Produce"), ("Pumpkin", "Seasonal Produce"), ("Sugar Pie Pumpkin", nil), ("Rent's Due Ranch Local Organic |Jack-O-Lantern Pumpkins", nil)] as [(String, String?)] {
            XCTAssertGreaterThanOrEqual(score("pumpkin", n, category: c), Match.relevant, "\(n) [\(c ?? "-")]")
        }
        XCTAssertGreaterThanOrEqual(score("mini pumpkins", "Wee B Little Mini Orange Pumpkin"), Match.relevant)
    }

    func testCaramelAppleFlavourIsNotCaramelApples() {
        for n in ["Tootsie Pops Assorted Caramel Apple Pops Variety Pack", "Caramel Apple Lollipops", "Kraft Caramel Apple Candy Chews",
                  "Green Mountain Caramel Apple Coffee K-Cup Pods", "Caramel Apple Lip Balm", "Caramel Apple Flavored Creamer"] {
            XCTAssertLessThan(score("caramel apples", n), Match.relevant, n)
        }
        XCTAssertLessThan(score("pumpkin pie", "Pumpkin Pie Pop-Tarts"), Match.relevant)
        for (q, n) in [("caramel apples", "Caramel Apples"), ("caramel apples", "Daffy Farms Red Caramel Apple"), ("caramel apples", "Kroger Caramel Apples with Peanuts"),
                       ("caramel apples", "Mallow Fireside Caramel Apples"), ("candy apples", "Candy Apples"), ("caramel apple pops", "Tootsie Pops Assorted Caramel Apple Pops Variety Pack")] {
            XCTAssertGreaterThanOrEqual(score(q, n), Match.relevant, "\(q) | \(n)")
        }
    }
}

/// Thanksgiving food styles (ops/coverage/thanksgiving-food-styles-2026-11-03.md): dietary searches,
/// the vegan analogue of an animal food, brand searches and regional names. Same cases as
/// test/qa-thanksgiving-food-styles.test.js.
final class ThanksgivingFoodStylesTests: XCTestCase {
    private func score(_ q: String, _ name: String, brand: String? = nil, category: String? = nil) -> Double {
        Match.relevance(query: q, name: name, brand: brand, category: category)
    }
    private func matches(_ q: String, _ name: String, brand: String? = nil, category: String? = nil, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(score(q, name, brand: brand, category: category), Match.relevant, "\(q) | \(name)", line: line)
    }
    private func rejects(_ q: String, _ name: String, brand: String? = nil, category: String? = nil, line: UInt = #line) {
        XCTAssertLessThan(score(q, name, brand: brand, category: category), Match.relevant, "\(q) | \(name)", line: line)
    }

    func testVeganSearchFindsPlantBasedAndDairyFreeLabels() {
        matches("vegan butter", "Country Crock Plant Butter with Olive Oil", category: "Butter & Margarine")
        matches("vegan butter", "Miyoko's Creamery Plant Milk Butter Vegan")
        matches("vegan butter", "Country Crock Dairy Free Butter Sticks")
        matches("plant based roast", "Tofurky Plant-Based Roast & Gravy")
        matches("vegan roast", "Field Roast Celebration Roast")
        matches("tofurky", "Tofurky Plant-Based Roast & Gravy")
        matches("vegetarian gravy", "Imagine Vegan Gravy")
    }

    func testVeganSearchStillRefusesAnimalFoodAndLookAlikes() {
        rejects("vegan butter", "Land O Lakes Salted Butter", category: "Butter")
        rejects("vegan butter", "Vegan Butter Cookies")
        rejects("vegan butter", "Justin's Vegan Almond Butter")
        rejects("vegan butter", "Vegan Coconut Butter")
        rejects("vegan gravy", "McCormick Turkey Gravy Mix", category: "Gravy")
        rejects("vegan gravy", "Dairy Free Turkey Gravy")
        rejects("vegan cheese", "Kraft Cheddar Cheese", category: "Cheese")
        rejects("vegetarian stuffing", "Stove Top Stuffing Chicken", category: "Stuffing")
        rejects("plant based roast", "Beef Chuck Roast", category: "Roast")
        rejects("plant based roast", "Field Roast Plant-Based Slices, Creamy Original", brand: "Field Roast", category: "Cheese Alternatives")
        rejects("plant based roast", "Classic Smoked Plant Based Frankfurter", brand: "Field Roast")
        matches("plant based roast", "Field Roast Celebration Roast", brand: "Field Roast")
        matches("plant based roast", "Hazelnut Cranberry Plant Based Roast")
        matches("plant based roast", "Tofurky Stuffed Veggie Roast", brand: "Tofurky")
        matches("field roast", "Field Roast Plant-Based Slices, Creamy Original", brand: "Field Roast")
        rejects("oysters", "King Oyster Mushroom", category: "Mushrooms")
        matches("oyster mushrooms", "King Oyster Mushroom")
    }

    func testPlainAnimalFoodIsNotItsVeganAnalogue() {
        rejects("turkey", "Field Roast Celebration Roast Vegan", category: "Turkey")
        rejects("turkey", "Tofurky Plant-Based Roast", category: "Turkey")
        rejects("butter", "Miyoko's Vegan Butter", category: "Butter")
        rejects("butter", "Country Crock Plant Butter", category: "Butter")
        rejects("ham", "Tofurky Plant-Based Deli Slices Hickory Smoked Ham Style")
        matches("baked beans", "Bush's Vegetarian Baked Beans")
        matches("stuffing", "Vegan Herb Stuffing Mix", category: "Stuffing")
        matches("gravy", "Imagine Vegan Gravy", category: "Gravy")
    }

    func testGlutenFreeIsOneClaim() {
        rejects("gluten free stuffing", "Stove Top Fat Free Stuffing", category: "Stuffing")
        rejects("gluten free pie crust", "Pillsbury Pie Crust Sugar Free")
        matches("gluten free stuffing", "Aleia's Gluten-Free Stuffing")
        matches("gluten free pie crust", "Wholly Gluten Free Pie Shells")
        XCTAssertEqual(Match.tokens("Gluten-Free Plant-Based Non-Dairy"), ["glutenfree", "plant", "dairyfree"])
        rejects("halal turkey", "Butterball Whole Turkey", category: "Whole Turkey")
        rejects("kosher turkey", "Butterball Whole Turkey", category: "Whole Turkey")
        rejects("kosher turkey", "Morton Kosher Salt")
        matches("halal turkey", "Crescent Foods Halal Whole Turkey")
        matches("kosher turkey", "Empire Kosher Whole Turkey")
    }

    func testWholeBrandSearch() {
        matches("kerrygold", "Pure Irish Butter", brand: "Kerrygold")
        rejects("milk", "Milk-Bone Original Dog Treats", brand: "Milk-Bone")
    }

    func testRegionalNames() {
        for (q, n) in [("cornbread dressing", "Stove Top Cornbread Stuffing Mix"), ("chitterlings", "Aunt Bessie's Chitlins"), ("chitterlings", "Pork Chitterlings"),
                       ("prime rib", "Beef Rib Roast Bone-In"), ("pernil", "Pork Shoulder Picnic Bone-In"), ("japchae noodles", "Ottogi Sweet Potato Glass Noodles"),
                       ("canned yams", "Bruce's Cut Sweet Potatoes in Syrup"), ("canned yams", "Princella Cut Yams in Light Syrup"), ("mac and cheese", "Kraft Macaroni & Cheese Dinner"),
                       ("tres leches", "Tres Leches Cake"), ("andouille", "Aidells Cajun Style Andouille Sausage"), ("tamales", "Pork Tamales"),
                       ("sweet potatoes", "Garnet Yams"), ("tamales", "Frozen Pork Tamales"), ("italian dressing", "Ken's Italian Dressing"), ("tamale masa", "Coarse-Ground Tamale Masa"), ("ribs", "Pork Spare Ribs")] {
            matches(q, n)
        }
        for (q, n) in [("prime rib", "Prime Rib Seasoning"), ("stuffing", "Ken's Italian Dressing"), ("sweet potatoes", "Chinese Yam"), ("sweet potatoes", "Mountain Yam (Nagaimo)"),
                       ("oysters", "Oyster Crackers"), ("oysters", "Oyster Sauce"), ("smoked turkey wings", "Smoked Turkey Necks"),
                       ("tamales", "Traditional Prepared Tamale Masa"), ("prime rib", "Boneless Choice Beef Chuck Cross Rib Roast"),
                       ("prime rib", "Archer Full Size Beef Sticks with Prime Rib"), ("ribs", "Beef Ribeye Steak"), ("oysters", "Tobagi Oyster Kimchi"),
                       ("wild rice", "Great Value Ready-to-Heat 90-Second Long Grain & Wild Rice"), ("wild rice", "Long Grain Brown & Wild Rice"),
                       ("wild rice", "RiceSelect Premium Royal Blend Whole Grain With Wild Rice")] {
            rejects(q, n)
        }
        rejects("prime rib", "Boneless Pork Rib Roast", category: "Pork Roasts")
        matches("prime rib", "Beef Ribeye Roast", category: "Ribeye Roasts")
        matches("prime rib", "Beef Standing Rib Roast")
        matches("wild rice", "Lundberg Family Farms Organic Wild Rice", category: "Wild Rice")
        matches("wild rice blend", "Lundberg Wild Blend Rice")
        rejects("wild rice", "Nature's Wild Sweet Rice", category: "Rice")
        matches("lumpia wrappers", "Pamana Frozen Lumpia Wrapper", category: "Frozen Dumpling and Wonton Wraps")
        matches("flan", "Goya Coconut Flan", category: "Flan")
        matches("flan", "El Exquisito Sabor Vanilla Flan", category: "Flan")
        matches("tres leches", "8\" Strawberry Tres Leches Cake", category: "Standard Frosted Cakes")
        matches("spiral ham", "Smithfield Red Spiral Sliced Glazed Ham", category: "Ham Roast")
        matches("spiral ham", "Fully Cooked Spiral Sliced Uncured Half Ham")
        matches("andouille", "Holmes Smokehouse Pecan Smoked Andouille Sausage", category: "Andouille Sausage")
        matches("canned yams", "Best Choice CUT SWEET POTATOES 40 OZ", category: "Other Canned Vegetables")
        rejects("pecans", "Pecan Smoked Bacon")
        rejects("rolls", "Cinnamon Rolls")
        rejects("tamales", "HOT TAMALES 4.25OZ TROPICAL HEAT BOX", category: "Chewy Candy")
        rejects("tamales", "HOT TAMALES 4.25OZ TROPICAL HEAT BOX")
        matches("tamales", "Old Style Hot Tamales", category: "Prepared Tamales")
        matches("tamales", "Mickey Brown's Hot Tamale", category: "Frozen Tamales")
        matches("hot tamales candy", "HOT TAMALES Fierce Cinnamon Chewy Candies", category: "Chewy Candy")
        matches("long grain and wild rice", "Great Value Ready-to-Heat 90-Second Long Grain & Wild Rice")
    }
}

/// The Thanksgiving core dinner list (ops/coverage/thanksgiving-core-qa-2026-11-03.md). Mirrors
/// test/qa-thanksgiving-core.test.js; the name-only cases are also in the generated HolidayMatrixTests.
final class ThanksgivingCoreTests: XCTestCase {
    private func make(_ store: String, _ name: String, _ size: String, _ price: Double, soldBy: SoldBy = .each, category: String? = nil) -> Product {
        ProductFactory.make(ProductInput(storeId: store, id: "\(store)-\(name)", name: name, sizeText: size, price: price, soldBy: soldBy, category: category))!
    }
    private func rejects(_ q: String, _ n: String, category: String? = nil, soldBy: SoldBy = .each, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(Match.relevance(query: q, name: n, category: category, soldBy: soldBy), Match.relevant, "\(q) | \(n)", file: file, line: line)
    }
    private func matches(_ q: String, _ n: String, category: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: q, name: n, category: category), Match.relevant, "\(q) | \(n)", file: file, line: line)
    }

    /// DEFECT 1: ground turkey, a wing, necks and deli turkey answered "turkey" in Newark.
    func testTurkeyWithNoPartNamedIsTheBird() {
        for q in ["turkey", "whole turkey", "frozen turkey", "fresh turkey"] {
            for n in ["FESTIVE Ground Turkey with MST Frozen- 1lb, 16 OZ", "Kirkwood Ground Turkey", "TURKEY WING CUT UP", "Turkey Neck", "Jennie-O Turkey Bacon",
                      "Oscar Mayer Deli Fresh Oven Roasted Turkey Breast", "Hillshire Farm Turkey Kielbasa", "Honeysuckle White Whole Turkey Breast"] { rejects(q, n) }
        }
        rejects("turkey breast", "Herb Roasted Turkey Breast", category: "Deli Turkey")
        rejects("turkey breast", "Turkey Breast Tenderloins")
        for q in ["turkey", "whole turkey"] {
            matches(q, "Butterball Frozen Whole Turkey 10-16 lb")
            matches(q, "Butterball Whole Turkey with Neck and Giblets")
            matches(q, "10-16 Grade A Turkey", category: "Frozen Whole Turkey")
        }
        matches("turkey breast", "Butterball Frozen Turkey Breast")
        matches("turkey breast", "Butterball Frozen Boneless Turkey Breast Roast with Gravy Packet")
        matches("ground turkey", "Kirkwood Ground Turkey")
        matches("turkey wings", "TURKEY WING CUT UP")
        matches("deli turkey", "Herb Roasted Turkey Breast", category: "Deli Turkey")
        matches("turkey lunch meat", "Oscar Mayer Deli Fresh Oven Roasted Turkey Breast")
        let (_, stores) = Compare.bestPerStore(query: "turkey", results: [
            "walmart": [make("walmart", "FESTIVE Ground Turkey with MST Frozen- 1lb, 16 OZ", "16 oz", 1.98, category: "Other Frozen Turkey"),
                        make("walmart", "Shady Brook Farms Frozen Whole Turkey", "per lb", 0.97, soldBy: .lb, category: "Frozen Whole Turkey")],
            "foodbazaar": [make("foodbazaar", "TURKEY WING CUT UP", "per lb", 3.49, soldBy: .lb, category: "Turkey Wing")],
        ])
        XCTAssertEqual(Array(stores.keys), ["walmart"])
        XCTAssertEqual(stores["walmart"]?.product.name, "Shady Brook Farms Frozen Whole Turkey")
    }

    /// DEFECT 2: a $0.84/lb frozen bird was Newark's best "fresh turkey".
    func testAFrozenBirdIsNotAFreshTurkey() {
        rejects("fresh turkey", "Shady Brook Farms Frozen Whole Turkey", category: "Frozen Whole Turkey")
        rejects("fresh turkey", "Butterball Whole Turkey", category: "Frozen Whole Turkey")
        rejects("fresh green beans", "Frozen Cut Green Beans")
        matches("fresh turkey", "Wegmans Fresh Young Turkey, 10-14 lb.", category: "Whole Turkey")
        matches("frozen turkey", "Shady Brook Farms Frozen Whole Turkey", category: "Frozen Whole Turkey")
        matches("turkey", "Shady Brook Farms Frozen Whole Turkey", category: "Frozen Whole Turkey")
    }

    /// DEFECT 3: "canned pumpkin" rejected every can, and a 15 oz can missed "pumpkin puree".
    func testACanOfPumpkinAnswersCannedPumpkinAndPuree() {
        for q in ["canned pumpkin", "pumpkin puree"] {
            matches(q, "Libby's 100% Pure Pumpkin")
            XCTAssertGreaterThanOrEqual(Compare.score(query: q, [make("walmart", "Great Value Pumpkin", "15 oz", 1.0)])[0].score, Match.relevant, q)
            rejects(q, "Libby's Easy Pumpkin Pie Mix")
            rejects(q, "McCormick Pumpkin Pie Spice")
            rejects(q, "Pumpkin Seeds")
            XCTAssertLessThan(Compare.score(query: q, [make("x", "Pie Pumpkin", "1 each", 1.29, soldBy: .lb, category: "Produce")])[0].score, Match.relevant, q)
            XCTAssertLessThan(Compare.score(query: q, [make("x", "Large Carving Pumpkin", "1 ea", 4.99, category: "Pumpkins")])[0].score, Match.relevant, q)
        }
        matches("canned pumpkin", "Pumpkin", category: "Canned Vegetables")
        XCTAssertLessThan(Compare.score(query: "pumpkin", [make("walmart", "Great Value Pumpkin", "15 oz", 1.0)])[0].score, Match.relevant)
    }

    /// DEFECT 4: condensed soup, turkey gravy, stuffing, pie shells and PET milk scored under the cut.
    func testThanksgivingStaplesAnswerTheirSearches() {
        matches("cream of mushroom soup", "Campbell's Condensed Cream of Mushroom Soup")
        matches("gravy", "Heinz HomeStyle Turkey Gravy")
        matches("gravy", "Kinder's Roasted Turkey Gravy")
        matches("stuffing mix", "Pepperidge Farm Herb Seasoned Classic Stuffing")
        matches("pie crust", "Marie Callender's Deep Dish Pie Shells")
        matches("evaporated milk", "Pet Evaporated Milk")
        rejects("cream of mushroom soup", "Campbell's Condensed Cream of Chicken Soup")
        rejects("milk", "Eagle Brand Sweetened Condensed Milk")
        rejects("gravy", "Biscuits and Gravy")
        rejects("turkey", "Butterball Turkey Gravy")
        rejects("dog food", "Pet Evaporated Milk")
    }

    /// DEFECT 5: a centerpiece, a gravy boat and a pie crust shield answered food searches.
    func testTableAndKitchenGoodsAreNotFood() {
        rejects("turkey", "Turkey Centerpiece")
        rejects("turkey", "Reynolds Kitchens Turkey Size Oven Bags")
        rejects("turkey", "Turkey Roasting Rack")
        rejects("gravy", "Gravy Boat")
        rejects("pie crust", "Pie Crust Shield")
        matches("gravy boat", "Gravy Boat")
    }

    /// DEFECT 6: a pie pumpkin, or anything sold by the pound, is not a pumpkin pie.
    func testTheProduceIsNotThePie() {
        rejects("pumpkin pie", "Pie Pumpkin")
        rejects("pumpkin pie", "Pumpkin Pie", soldBy: .lb)
        matches("pumpkin pie", "Marie Callender's Pumpkin Pie")
        matches("pie pumpkin", "Sugar Pie Pumpkin")
    }

    /// DEFECT 7: Mrs. Smith's "Original Flaky Crust Dutch Apple Pie" was the best pie crust at four Newark stores.
    func testAPieIsNotAPieCrust() {
        rejects("pie crust", "Mrs. Smith's Original Flaky Crust Dutch Apple Pie", category: "Frozen Pies")
        rejects("pie crust", "Mrs. Smith's Original Flaky Crust Apple Pie")
        rejects("pie crust", "Deep Dish Pumpkin Pie", category: "Frozen Pies")
        matches("pie crust", "Marie Callender's Pastry Pie Shells", category: "Frozen Pie Crusts")
        matches("pie crust", "Pillsbury Premade Refrigerated Pie Crusts", category: "Pie Dough")
    }

    /// DEFECT 8: a frozen pastry in Frozen Asian Meals answered "sweet potatoes" at 99 Ranch and H Mart.
    func testAMealAisleDoesNotAnswerAProduceSearch() {
        rejects("sweet potatoes", "Pulmuone Foods Sweet Potato Bungeo Pang", category: "Frozen Asian Meals")
        rejects("onions", "Onion Rings", category: "Frozen Snacks")
        matches("sweet potatoes", "Jumbo Sweet Potato (Yam)", category: "Sweet Potatoes")
        matches("celery", "Celery Hearts", category: "Fresh Vegetables")
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 9: light cream in Heavy Creams was Newark's best heavy cream; a canned "One-Pie Pumpkin" answered "pumpkin pie".
    func testCreamOfAnotherFatIsNotHeavyCream() {
        XCTAssertLessThan(Match.relevance(query: "heavy cream", name: "Wellsley Farms Light Cream", category: "Heavy Creams"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "light cream", name: "Heavy Whipping Cream"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "heavy cream", name: "Friendly Farms Heavy Whipping Cream", category: "Heavy Whipping Cream"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "light cream", name: "Wellsley Farms Light Cream"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "pumpkin pie", name: "One-Pie Pumpkin", category: "Canned Pumpkin"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "pumpkin pie", name: "Organic Sugar Pie Pumpkin", category: "Pumpkin", soldBy: .lb), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 10 (Charlotte, partial): turkey stuffing answered "fresh turkey"; sliced oven-roasted breast "turkey breast"; a prepared side "green beans".
    func testStuffingSlicedBreastAndPreparedSides() {
        for q in ["turkey", "fresh turkey", "whole turkey"] {
            XCTAssertLessThan(Match.relevance(query: q, name: "Chef's Cupboard Turkey Stuffing", category: "Boxed Stuffing"), Match.relevant, q)
        }
        XCTAssertLessThan(Match.relevance(query: "turkey breast", name: "Organic Oven Roasted Turkey Breast", category: "Chicken & Turkey"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "turkey breast", name: "Ultra Thin Oven Roasted Turkey Breast"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "green beans", name: "Garlic Shiitake Green Beans", category: "Entrées & Sides"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "stuffing", name: "Chef's Cupboard Turkey Stuffing", category: "Boxed Stuffing"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey lunch meat", name: "Hillshire Farm Ultra Thin Honey Roasted Turkey Lunch Meat"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "oven roasted turkey breast", name: "Organic Oven Roasted Turkey Breast", category: "Chicken & Turkey"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "green beans", name: "Happy Harvest Cut Green Beans", category: "Canned Green Beans"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "baked beans", name: "Bush's Original Baked Beans", category: "Canned Beans & Sides"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 11 (Milwaukee, partial): a breast roast filed under Turkey Breast answered "fresh turkey"; Chinese celery answered "celery".
    func testTheAisleNamesThePartAndChineseCeleryIsNotCelery() {
        XCTAssertLessThan(Match.relevance(query: "fresh turkey", name: "Butterball Natural Roast Gold Turkey", category: "Turkey Breast"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey breast", name: "Butterball Natural Roast Gold Turkey", category: "Turkey Breast"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey", name: "Jennie-O Less Than 14 Pounds Turkey", category: "Whole Turkey"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "celery", name: "Chinese Celery", category: "Celery"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "chinese celery", name: "Chinese Celery"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 12 (Dallas, partial): an oven bag answered "fresh turkey", whipped cream "heavy cream", candied pecans "pecans".
    func testOvenBagWhippedCreamAndCandiedPecans() {
        XCTAssertLessThan(Match.relevance(query: "fresh turkey", name: "Boulder Oven Turkey Bag 2ct", category: "Oven Cooking Bags"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "turkey", name: "Boulder Oven Turkey Bag 2ct"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "heavy cream", name: "Sweetened Whipped Heavy Cream", category: "Milk & Cream"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Candied Pecans", category: "Nuts, Dried Fruits, Seeds"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "heavy cream", name: "Heavy Whipping Cream"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "whipped cream", name: "Whipped Heavy Cream"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "candied pecans", name: "Candied Pecans"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pecans", name: "Pecan Halves"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 12 (Salt Lake City, partial): "Sweet & Spicy Pecans" answered "pecans".
    func testSnackPecansAreNotBakingPecans() {
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Sweet & Spicy Pecans", category: "Nuts, Dried Fruits, Seeds"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "walnuts", name: "Candied Walnuts"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pecans", name: "Diamond Pecan Halves", category: "Pecans"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "honey roasted peanuts", name: "Planters Honey Roasted Peanuts"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "peanut butter", name: "Jif Creamy Peanut Butter"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 13 (Salt Lake City, Portland, partial): Whole Foods' deli turkey by the pound answered "turkey".
    func testDeliTurkeyByThePoundIsNotABird() {
        XCTAssertLessThan(Match.relevance(query: "turkey", name: "No Salt Turkey", soldBy: .lb), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "turkey", name: "Peppered Turkey", soldBy: .lb), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "turkey breast", name: "In House Herb Turkey Breast", soldBy: .lb), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "deli turkey", name: "Peppered Turkey", category: "Deli Turkey"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey", name: "Honeysuckle White Frozen Whole Turkey", category: "Frozen Whole Turkey"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 14 (Anchorage, partial): Costco's turkey brine answered "fresh turkey".
    func testATurkeyBrineIsASeasoning() {
        XCTAssertLessThan(Match.relevance(query: "fresh turkey", name: "Rodelle Gourmet Turkey Brine, 25 oz", category: "Other Seasoning Mixes"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey brine", name: "Rodelle Gourmet Turkey Brine, 25 oz"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 15 (Honolulu): frozen pearl onions were the best onions at an estimated $0.33/lb.
    func testFrozenPearlOnionsAreNotOnions() {
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Great Value Pearl Onions", category: "Frozen Onions"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "frozen onions", name: "Great Value Pearl Onions", category: "Frozen Onions"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Red Onion Bag", category: "Red Onions"), Match.relevant)
        let (_, stores) = Compare.bestPerStore(query: "onions", results: ["walmart": [
            make("walmart", "Great Value Pearl Onions", "12 ct", 1.98, category: "Frozen Onions"),
            make("walmart", "Yellow Onions, 3 lb Bag", "3 lb", 2.97, category: "Yellow Onions")]])
        XCTAssertEqual(stores["walmart"]?.product.name, "Yellow Onions, 3 lb Bag")
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 16 (Manchester NH, Newark): a per-lb "Celery Stalk" was ranked at one rib's estimate ($0.47 "each").
    func testPerLbCeleryGetsNoPricePerBunch() {
        let stalk = ProductFactory.make(ProductInput(storeId: "hannaford", id: "h-celery", name: "Celery Stalk", sizeText: "1 each", price: 3.39, soldBy: .lb, estEach: 0.47, category: "Celery"))!
        XCTAssertNil(stalk.unitPrice(.count))
        XCTAssertEqual(stalk.unitPrice(.weight)!.perBase, 3.39 / 16, accuracy: 1e-9)
        let bananas = ProductFactory.make(ProductInput(storeId: "kroger", id: "k-bananas", name: "Bananas", sizeText: "1 each", price: 0.59, soldBy: .lb, estEach: 0.2))!
        XCTAssertEqual(bananas.unitPrice(.count)?.perBase, 0.2)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 17 (Greenville SC): a turkey panini answered "fresh turkey"; in-shell pecans ranked against shelled ones.
    func testATurkeySandwichAndInShellPecans() {
        XCTAssertLessThan(Match.relevance(query: "fresh turkey", name: "The Fresh Market The Turkey Trot (Half Panini)", category: "Prepared Sandwiches and Wraps"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "turkey", name: "Sprouts Turkey Carnitas", category: "Prepared Turkey"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Diamond In Shell Pecans", category: "Pecans"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "in shell pecans", name: "Diamond In Shell Pecans", category: "Pecans"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "fresh turkey", name: "Sprouts Fresh Whole Turkey", category: "Whole Turkey"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 18 (Las Vegas): mini phyllo shells were the best pie crust; shallots answered "onions"; a pecan cake "pecans".
    func testPhylloCupsShallotsAndAPecanCake() {
        XCTAssertLessThan(Match.relevance(query: "pie crust", name: "Signature SELECT Pastry Shells, Mini Phyllo", category: "Frozen Pie Crusts"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pie crust", name: "ALDI Deep Dish Pie Crusts - 2 Pack", category: "Frozen Pie Crusts"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Onions Shallots", category: "Shallots", soldBy: .lb), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Yellow Onion", category: "Yellow Onions", soldBy: .lb), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Pecan Brazo Gitano", category: "Other Cakes"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pecans", name: "Private Selection Shelled Pecans", category: "Pecans"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 17 (Virginia Beach, partial): BJ's "Infinite Herbs Turkey Blend" answered "fresh turkey".
    func testAnHerbBlendForTurkeyIsNotATurkey() {
        XCTAssertLessThan(Match.relevance(query: "fresh turkey", name: "Infinite Herbs Turkey Blend Rosemary + Sage + Thyme", category: "Other Seasoning Mixes"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey seasoning", name: "McCormick Turkey Seasoning", category: "Spices & Seasonings"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 19 (Charlotte): Ingles' "Fresh Hen & Turkey", 1 ea at $3.59, was the "fresh turkey" headline at $3.59 a bird.
    func testAWholeTurkeyEachWithNoWeightGetsNoPricePerBird() {
        let ingles = make("ingles", "Fresh Hen & Turkey", "1 ea", 3.59, category: "Whole Turkey")
        XCTAssertNil(ingles.unitPrice(.count))
        XCTAssertNotNil(make("x", "Butterball Whole Turkey", "12 lb", 15.99, category: "Whole Turkey").unitPrice(.weight))
        XCTAssertNotNil(make("x", "Turkey Necks", "1 ea", 3.99, category: "Whole Turkey").unitPrice(.count))
        let (_, stores) = Compare.bestPerStore(query: "fresh turkey", results: ["ingles": [ingles]])
        XCTAssertTrue(stores.isEmpty)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 20 (Newark rerun): Brown Turkey figs answered "fresh turkey"; a prepared baked sweet potato "sweet potatoes".
    func testBrownTurkeyFigsAndPreparedSweetPotatoes() {
        XCTAssertLessThan(Match.relevance(query: "fresh turkey", name: "Organic Heirloom Brown Turkey Fig Tree", category: "Figs"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "brown turkey figs", name: "Brown Turkey Figs"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "sweet potatoes", name: "HAITAI Baked Sweet Potato", category: "Prepared Potatoes"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "celery", name: "Celery Sticks", category: "Prepared Vegetables"), Match.relevant)
    }
}

extension ThanksgivingCoreTests {
    /// DEFECT 21 (Dallas retry): "Produce Onions Cipollini (Bagged)", 1 ea at $0.19, was weighed as one onion.
    func testABaggedOnionGetsNoOneOnionWeight() {
        XCTAssertNil(make("naturalgrocers", "Produce Onions Cipollini (Bagged)", "1 ea", 0.19, category: "Cipollini Onions").unitPrice(.weight))
        XCTAssertNotNil(make("x", "Yellow Onion", "1 ea", 0.89).unitPrice(.weight))
    }
}

/// QA, 9 Nov 2026 (test/qa-plant-milk-2026-11-09.test.js): "milk" showed canned coconut milk in the
/// weekly-ad strip (0.51 against the strip's 0.4 cut), and "oat milk" rejected Oatly.
final class PlantMilkTests: XCTestCase {
    private let adCut = 0.4 // PriceSearch's weekly-ad cut
    private func score(_ q: String, _ name: String) -> Double { Match.relevance(query: q, name: name, brand: nil, category: nil) }

    func testABaseRightBeforeMilkIsNotMilkEvenForAds() {
        for name in ["Rouses Coconut Milk", "Chaokoh, Coconut Milk", "Nestlé Carnation Evaporated Milk", "Chef's Quality Evaporated Milk", "Oatly Original Oatmilk"] {
            XCTAssertLessThan(score("milk", name), adCut, name)
        }
    }

    func testOatMilkFindsOatlyAndOneWordOatmilk() {
        for name in ["Oatly Oat Milk", "Oatly Original Oatmilk", "Planet Oat Oatmilk Original"] {
            XCTAssertGreaterThanOrEqual(score("oat milk", name), Match.relevant, name)
        }
    }

    func testNamedBasesAndPlainMilkStillMatch() {
        for (q, name) in [("coconut milk", "Rouses Coconut Milk"), ("evaporated milk", "Carnation Evaporated Milk"), ("almond milk", "Silk Unsweetened Almond Milk"), ("milk", "Great Value 2% Reduced Fat Milk"), ("milk", "Lucerne Whole Milk")] {
            XCTAssertGreaterThanOrEqual(score(q, name), Match.relevant, "\(q) | \(name)")
        }
    }

    func testRealAdMatchesInTheLowBandStay() {
        for (q, name) in [("eggs", "OrgaNick Pastures Organic Corn & Soy Feed Free Eggs"), ("green beans", "James Farm Frozen Cut Green Beans"), ("dinner rolls", "Rhodes Dinner or Cinnamon Rolls")] {
            XCTAssertGreaterThanOrEqual(score(q, name), adCut, "\(q) | \(name)")
        }
    }

    func testPlainSearchesStillRefusePlantAnalogues() {
        for (q, name) in [("milk", "Oatly Oat Milk"), ("milk", "Silk Almond Milk"), ("butter", "Earth Balance Plant Butter")] {
            XCTAssertLessThan(score(q, name), Match.relevant, "\(q) | \(name)")
        }
    }
}

/// QA, 9 Nov 2026 (test/qa-slug-product-2026-11-09.test.js): King Soopers' "KRO TURKEY STUFFING MIX"
/// carried a pretzel listing's slug, size and price and was Denver's best stuffing at $0.87/lb.
final class SlugProductTests: XCTestCase {
    private func ic(_ slug: String) -> URL { URL(string: "https://www.instacart.com/products/\(slug)?retailerSlug=x")! }

    func testAListingWhoseSlugNamesAnotherProductIsAContradiction() {
        let kro = ProductFactory.make(ProductInput(storeId: "kingsoopers", id: "k", name: "KRO TURKEY STUFFING MIX", sizeText: "20 oz", price: 1.09, url: ic("19275341-kroger-sugar-cinnamon-mini-pretzel-20-oz")))!
        XCTAssertNotNil(kro.sizeConflict)
        let pf = ProductFactory.make(ProductInput(storeId: "walmart", id: "w", name: "Pepperidge Farm Herb Seasoned Classic Stuffing", sizeText: "12 oz", price: 1.68, url: ic("20128745-pepperidge-farm-herb-seasoned-classic-stuffing-12-oz")))!
        XCTAssertNil(pf.sizeConflict)
    }

    func testWholeFoodsTurkeyRowsLinkingToChickenAreFlagged() {
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "Mary's Turkey No Antibiotics Ever, Turkey Bone-In Breast", url: ic("17852189-green-chile-chicken-sausage-bulk-1-lb")))
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "Plainville Farms Bone-In Turkey Breast, No Antibiotics Ever", url: ic("17852196-chicken-leg-quarters-package-1-lb")))
    }

    func testAbbreviationsAndReorderedWordsStillAgree() {
        for (name, slug) in [("GV CHKN BRTH", "1-great-value-chicken-broth-32-oz"),
                             ("Great Value Green Cut Beans", "2-great-value-cut-green-beans-14-5-oz"),
                             ("Hershey's Assorted, Halloween Candy Bulk Variety Bag, 51.03 oz (165 Pieces)", "64584342-chocolate-miniatures-assortment-stand-up-bag"),
                             ("Café Bustelo Espresso", "3-cafe-bustelo-espresso-10-oz"),
                             ("Costco Sweet Potatoes, 5 lbs", "18848374-sweet-potatoes-10-lbs-10-lb")] {
            XCTAssertNil(ProductFactory.slugProductConflict(name: name, url: ic(slug)), name)
        }
    }

    func testNoProductSlugOrTooFewWordsIsLeftAlone() {
        XCTAssertNil(ProductFactory.slugProductConflict(name: "KRO TURKEY STUFFING MIX", url: URL(string: "https://www.wholefoodsmarket.com/product/365-stuffing-b074")))
        XCTAssertNil(ProductFactory.slugProductConflict(name: "Celery", url: ic("5-organic-celery-hearts-1-ea")))
        XCTAssertNil(ProductFactory.slugProductConflict(name: "KRO TURKEY STUFFING MIX", url: ic("6-pretzels")))
    }
}

/// QA, 9 Nov 2026 (test/qa-per-pack-save-2026-11-09.test.js): Rouses' leg quarters at $0.58/lb with
/// "SAVE $2.19 PER PACK" showed 79% off and "Reg. $2.77" for a real 27%.
final class PerPackSaveTests: XCTestCase {
    private func deal(_ name: String, _ price: Double, post: String?, story: String?, original: Double?) -> Deal {
        let item = FlippSource.FlyerItem(id: 1, flyerId: 2, name: name, brand: "", price: String(price), discount: nil, image: nil, validFrom: nil, validTo: nil)
        let det = FlippSource.Detail(description: nil, pre: "ONLY", priceText: nil, post: post, story: story, original: original, current: price, disclaimer: nil, dollarsOff: nil, percentOff: nil, externalCategory: nil)
        return FlippSource.deal(item: item, detail: det, retailerId: "rouses", merchant: "Rouses Supermarkets")
    }

    func testPerPoundPriceWithPerPackSavingHasNoMadeUpPercentage() {
        for d in [deal("Chicken Leg Quarters", 0.58, post: "LB", story: "SAVE $2.19 PER PACK", original: 2.77),
                  deal("41/50 Count Headless Local Gulf Brown Shrimp", 4.99, post: "LB", story: "SAVE $10.03 PER BAG", original: 15.02)] {
            XCTAssertNil(d.regular, d.name)
            XCTAssertNil(d.pctOff, d.name)
        }
    }

    func testPerPoundSavingStillShowsItsPercentage() {
        let d = deal("Boneless Pork Loin", 1.99, post: "LB", story: "SAVE $1.50 LB", original: 3.49)
        XCTAssertEqual(d.regular, 3.49)
        XCTAssertEqual(d.pctOff, 43)
    }

    func testPerPackSavingOnAPackPriceKeepsItsPercentage() {
        let d = deal("Shrimp Bag 2 lb", 9.99, post: nil, story: "SAVE $5.00 PER BAG", original: 14.99)
        XCTAssertEqual(d.regular, 14.99)
        XCTAssertEqual(d.pctOff, 33)
    }
}

/// test/qa-national-close-2026-11-11.test.js: "≈ same" is measured against the cheapest LOCAL price
/// when the cheapest price is a chain-wide listing, and the onboarding header counts each kind.
final class NationalCloseTests: XCTestCase {
    private func best(_ id: String, _ basis: PriceBasis, _ perBase: Double) -> Compare.Best {
        let p = ProductFactory.make(ProductInput(storeId: id, id: "\(id)-celery", name: "Celery", sizeText: "1 ct",
                                                 price: perBase, soldBy: .each, url: nil, category: nil, priceBasis: basis))
        return Compare.Best(product: p!, perBase: perBase, est: false, member: false, score: 1)
    }

    func testANationalWinnerNoLongerMakesEveryShelfPriceAboutTheSame() {
        let r = Compare.standings(["walmart": best("walmart", .national, 1.0), "aldi": best("aldi", .shelf, 1.1),
                                   "kroger": best("kroger", .shelf, 1.2), "meijer": best("meijer", .shelf, 1.3)])
        XCTAssertEqual(r.map { "\($0.storeId):\($0.verdict)" }, ["walmart:best", "aldi:close", "kroger:dearer", "meijer:dearer"])
    }

    func testALocalWinnerIsUnchanged() {
        let r = Compare.standings(["aldi": best("aldi", .shelf, 1.0), "jewel": best("jewel", .online, 1.1), "kroger": best("kroger", .shelf, 1.3)])
        XCTAssertEqual(r.map { "\($0.storeId):\($0.verdict)" }, ["aldi:best", "jewel:close", "kroger:dearer"])
    }

    func testCloseAnchor() {
        XCTAssertEqual(Compare.closeAnchor([.national, .national]), 0)
        XCTAssertEqual(Compare.closeAnchor([.national, .online]), 1)
        XCTAssertEqual(Compare.closeAnchor([]), 0)
    }

    func testOnboardingHeaderCountsEachKind() {
        func c(_ id: String, _ s: PriceStatus) -> NearbyChain {
            NearbyChain(id: id, name: id, short: id.capitalized, distance: nil, address: nil, latitude: nil, longitude: nil,
                        status: s, hasAds: false, onMap: false, mapCount: 0, note: nil)
        }
        let chains = [c("aldi", .shelf), c("jewel", .online), c("walmart", .national), c("target", .adsOnly), c("x", .none)]
        XCTAssertEqual(NearbyChain.countLine(chains, miles: 15), "2 stores with prices within 15 miles, plus 1 with a weekly ad, plus chain-wide prices from Walmart")
        XCTAssertEqual(NearbyChain.countLine([c("aldi", .shelf)], miles: 25), "1 store with prices within 25 miles")
    }
}

/// QA 13 Nov 2026: ALDI's circular printed "CHEF'S CUPBOARD Assorted Stuffing", $0.79, on two pages,
/// and the "In this week's ads" strip showed it twice (the Deals tab already kept one).
final class AdStripDuplicateTests: XCTestCase {
    private func deal(_ id: Int, _ name: String, _ price: String, store: String = "aldi") -> Deal {
        let item = FlippSource.FlyerItem(id: id, flyerId: 8221120, name: name, brand: "", price: price, discount: nil, image: nil, validFrom: nil, validTo: nil)
        return FlippSource.deal(item: item, detail: nil, retailerId: store, merchant: store == "aldi" ? "ALDI" : "Jewel-Osco")
    }

    func testTheSameDealPrintedTwiceShowsOnce() {
        let ads = Deal.unique([deal(1, "CHEF'S CUPBOARD Assorted Stuffing", "0.79"), deal(2, "CHEF'S CUPBOARD Assorted Stuffing", "0.79")])
        XCTAssertEqual(ads.map(\.name), ["CHEF'S CUPBOARD Assorted Stuffing"])
    }

    func testControlDifferentPriceOrStoreStaysSeparate() {
        let ads = Deal.unique([
            deal(1, "CHEF'S CUPBOARD Assorted Stuffing", "0.79"),
            deal(2, "CHEF'S CUPBOARD Assorted Stuffing", "0.99"),
            deal(3, "CHEF'S CUPBOARD Assorted Stuffing", "0.79", store: "jewel"),
        ])
        XCTAssertEqual(ads.count, 3)
        XCTAssertEqual(ads.map(\.flippId), [1, 2, 3], "the strip keeps its relevance order")
    }
}

/// The home-screen widget's snapshot (WidgetSnapshot): what it may call a trend, the change it
/// prints, and which watch it shows when none was chosen.
final class WidgetSnapshotTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_794_000_000)

    private func watch(_ label: String, atTarget: Bool = false, lowest: Bool = false, checked: TimeInterval = 0) -> WidgetSnapshot.Watch {
        .init(id: UUID(), label: label, price: "$3.29", unit: "gal", storeId: "aldi", storeName: "ALDI", qualifiers: [], onSale: false,
              atTarget: atTarget, lowest: lowest, target: nil, trend: [], change: nil, checkedAt: t0.addingTimeInterval(checked), error: nil)
    }

    func testOneCheckIsTheBestStoreAtThatInstant() {
        // One refresh dates every store's point the same instant; the cheapest store is the check.
        let r = WidgetSnapshot.checks([(t0, 0.030), (t0, 0.026), (t0, 0.041), (t0.addingTimeInterval(3600), 0.028)])
        XCTAssertEqual(r.map(\.perBase), [0.026, 0.028])
    }

    func testABurstOfRefreshesIsNotATrend() {
        // Ten checks a minute apart: a change can be printed, but no line is drawn (WatchCard's rule).
        let r = (0..<10).map { WidgetSnapshot.Reading(at: t0.addingTimeInterval(Double($0) * 60), perBase: 0.03 - Double($0) * 0.0001) }
        let t = WidgetSnapshot.trend(r, factor: 128)
        XCTAssertEqual(t.line, [])
        XCTAssertEqual(t.change, -0.01)
    }

    func testChecksOverSixHoursAreATrendInDisplayUnits() {
        let r = [WidgetSnapshot.Reading(at: t0, perBase: 0.03), .init(at: t0.addingTimeInterval(7 * 3600), perBase: 0.025)]
        let t = WidgetSnapshot.trend(r, factor: 128)
        XCTAssertEqual(t.line.map { ($0 * 100).rounded() / 100 }, [3.84, 3.2])
        XCTAssertEqual(t.change, -0.64)
    }

    func testTheTrendIsCappedToTheLatestChecks() {
        let r = (0..<50).map { WidgetSnapshot.Reading(at: t0.addingTimeInterval(Double($0) * 3600), perBase: Double($0)) }
        let line = WidgetSnapshot.trend(r, factor: 1).line
        XCTAssertEqual(line.count, WidgetSnapshot.maxTrendPoints)
        XCTAssertEqual(line.last, 49)
    }

    func testAnUnchosenWidgetShowsATargetHitThenALowestThenTheLatest() {
        let a = watch("eggs", checked: 100), b = watch("milk", lowest: true), c = watch("butter", atTarget: true, checked: -100)
        let s = WidgetSnapshot(watches: [a, b, c], generatedAt: t0)
        XCTAssertEqual(WidgetSnapshot.ordered(s.watches).map(\.label), ["butter", "milk", "eggs"])
        XCTAssertEqual(s.watch(nil)?.label, "butter")
        XCTAssertEqual(s.watch(a.id)?.label, "eggs", "a chosen watch wins")
        XCTAssertEqual(s.watch(UUID())?.label, "butter", "a removed watch falls back rather than going blank")
        XCTAssertNil(WidgetSnapshot.empty.watch(nil))
    }

    func testTheSnapshotRoundTripsAsJSON() throws {
        let s = WidgetSnapshot(watches: [watch("milk", lowest: true)], generatedAt: t0)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try dec.decode(WidgetSnapshot.self, from: enc.encode(s)), s)
    }
}

/// QA 13 Nov 2026: a whole-turkey watch in Chicago headlined Mariano's Instacart 99¢/lb over ALDI's
/// 99¢ shelf price, because the best store was whichever tied store the dictionary listed first.
final class WatchTieBreakTests: XCTestCase {
    func testAShelfPriceWinsATieOverInstacartAndChainWide() {
        let order = Compare.watchOrder([("marianos", 0.061875, .online, false), ("walmart", 0.061875, .national, false), ("aldi", 0.061875, .shelf, false)])
        XCTAssertEqual(order, ["aldi", "marianos", "walmart"])
    }

    func testAnExactPriceWinsATieOverAnEstimate() {
        XCTAssertEqual(Compare.watchOrder([("tonys", 0.05, .shelf, true), ("jewel", 0.05, .shelf, false)]), ["jewel", "tonys"])
    }

    func testControlACheaperPriceStillWinsWhateverItsBasis() {
        XCTAssertEqual(Compare.watchOrder([("aldi", 0.062, .shelf, false), ("marianos", 0.061, .online, false)]).first, "marianos")
    }

    func testAFullTieIsDecidedByStoreIdNotArrivalOrder() {
        let a = Compare.watchOrder([("woodmans", 0.05, .shelf, false), ("aldi", 0.05, .shelf, false)])
        let b = Compare.watchOrder([("aldi", 0.05, .shelf, false), ("woodmans", 0.05, .shelf, false)])
        XCTAssertEqual(a, ["aldi", "woodmans"]); XCTAssertEqual(a, b)
    }
}

/// Mirrors test/qa-whole-bird-cut-2026-11-13.test.js: Costco's "Fresh Hen Turkey", filed under
/// Turkey Breast, answered "turkey breast" in Phoenix (13 Nov 2026).
final class WholeBirdForCutTests: XCTestCase {
    func testAWholeBirdInACutsAisleDoesNotAnswerTheCut() {
        XCTAssertLessThan(Match.relevance(query: "turkey breast", name: "Fresh Hen Turkey", category: "Turkey Breast"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "chicken breast", name: "Whole Chicken", category: "Chicken Breast"), Match.relevant)
    }

    func testControlRealCutsAndWholeBirdSearchesStillMatch() {
        for (q, name) in [("turkey breast", "Kirkwood Bone-In Turkey Breasts"), ("turkey breast", "Butterball Whole Turkey Breast"),
                          ("chicken breast", "Boneless Skinless Chicken Breasts"), ("chicken wings", "Whole Chicken Wings"), ("turkey", "Butterball Whole Turkey")] {
            XCTAssertGreaterThanOrEqual(Match.relevance(query: q, name: name), Match.relevant, "\(q): \(name)")
        }
    }
}

final class PecanCandyTests: XCTestCase {
    func testAGummyCandyFromAPecanCompanyIsNotPecans() {
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Durham-ellis Pecan Co. Orange Slices", category: "Gummy Candies"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pecans", name: "Southern Grove Chopped Pecans", category: "Nuts"), Match.relevant)
    }
}

/// Mirrors test/qa-ad-beats-best-2026-11-13.test.js: Mariano's 58¢/lb Jennie-O turkey (with card,
/// limit 5) against a 99¢/lb listing in Chicago, and "whole turkey" for a turkey sold as a bird.
final class AdBeatsBestTests: XCTestCase {
    private func adDeal(_ name: String, each: Double, perLb: Bool = true, card: Bool = false, coupon: Bool = false, disclaimer: String? = nil, desc: String? = nil) -> Deal {
        let item = FlippSource.FlyerItem(id: Int.random(in: 1...1_000_000), flyerId: 8214817, name: name, brand: "", price: String(each), discount: nil, image: nil, validFrom: nil, validTo: nil)
        let det = FlippSource.Detail(description: desc, pre: nil, priceText: perLb ? (card ? "lb With Card" : coupon ? "lb WITH DIGITAL COUPON" : "lb") : nil, post: nil, story: nil,
                                     original: nil, current: each, disclaimer: disclaimer, dollarsOff: nil, percentOff: nil, externalCategory: nil)
        return FlippSource.deal(item: item, detail: det, retailerId: "marianos", merchant: "Mariano's")
    }

    func testTheConditionInThePriceTextIsRead() {
        let d = adDeal("Jennie-O Turkey", each: 0.58, card: true, disclaimer: "Limit 5", desc: "Frozen, Grade A,")
        XCTAssertTrue(d.perLb)
        XCTAssertTrue(d.needsCard)
        XCTAssertEqual(d.conditions, ["with card", "limit 5"])
        XCTAssertTrue(adDeal("Butterball Turkey", each: 0.88, coupon: true).needsCoupon)
    }

    func testAPerPoundAdBelowEveryListingIsNamedCheapestFirst() {
        let ads = [adDeal("Butterball Turkey", each: 0.88, coupon: true, desc: "Frozen, Grade A, 10 lb and up"),
                   adDeal("Jennie-O Turkey", each: 0.58, card: true, desc: "Frozen, Grade A,")]
        let a = Compare.adBeatsBest(query: "whole turkey", ads: ads, bestPerBase: 0.99 / 16, dim: .weight)
        XCTAssertEqual(a?.deal.name, "Jennie-O Turkey")
        XCTAssertEqual(((a?.perBase ?? 0) * 16 * 100).rounded() / 100, 0.58)
    }

    func testControlNoCalloutForADearerEachOrCountAd() {
        XCTAssertNil(Compare.adBeatsBest(query: "whole turkey", ads: [adDeal("Jennie-O Turkey", each: 1.29, desc: "Frozen")], bestPerBase: 0.99 / 16, dim: .weight))
        XCTAssertNil(Compare.adBeatsBest(query: "turkey breast", ads: [adDeal("Jennie-O Turkey Breast", each: 8.99, perLb: false)], bestPerBase: 0.99 / 16, dim: .weight))
        XCTAssertNil(Compare.adBeatsBest(query: "whole turkey", ads: [adDeal("Jennie-O Turkey", each: 0.58, desc: "Frozen")], bestPerBase: 0.03, dim: .count))
    }

    func testATurkeySoldAsABirdIsAWholeTurkey() {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "whole turkey", name: "Butterball Turkey Frozen, Grade A, 10 lb and up"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "whole turkey", name: "Fresh Hen Turkey"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Jennie-O Ground Turkey Frozen"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "whole turkey", name: "Frozen Turkey Breast"), Match.relevant)
    }
}

/// Mirrors the knob onion / filled milk cases in test/qa-whole-bird-cut-2026-11-13.test.js.
final class KnobOnionFilledMilkTests: XCTestCase {
    func testKnobOnionsAndFilledMilkAreOtherProducts() {
        XCTAssertLessThan(Match.relevance(query: "onions", name: "Medium Knob Onions"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "evaporated milk", name: "Jans Enterprises Evaporated Filled Milk"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "onions", name: "Fresh Yellow Onions"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "evaporated milk", name: "Great Value Evaporated Milk"), Match.relevant)
    }
}

/// Mirrors test/qa-turkey-each-2026-11-14.test.js: "1 ea" birds at $5-$6 are prices per pound, and a
/// pastry or bread named for the nut is not the nut (Thanksgiving core list, 14 Nov 2026).
final class TurkeyEachAndNutFormTests: XCTestCase {
    func testTheEachPricedBirdFloorIsTenDollars() {
        XCTAssertEqual(Units.turkeyEachMin, 10)
    }

    func testAPastryOrBreadNamedForTheNutIsNotTheNut() {
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Lady Linda Pecan Twirls"), Match.relevant)
        XCTAssertLessThan(Match.relevance(query: "pecans", name: "Organic Raisin Pecan Sliced"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pecans", name: "Fisher Chopped Pecans"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "almonds", name: "Blue Diamond Sliced Almonds"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "pecan pie", name: "Mrs Smiths Pecan Pie"), Match.relevant)
    }
}

/// Mirrors test/qa-no-aisle-compounds-2026-11-15.test.js: names with no aisle (15 Nov 2026).
final class NoAisleCompoundTests: XCTestCase {
    func testOnionRingsCelerySodaAndMarshmallowCremeAreNotTheStaple() {
        for (q, name) in [("onions", "Onion Rings"), ("onions", "Ore-Ida Golden Onion Rings"), ("french fried onions", "Alexia Onion Rings"),
                          ("celery", "Dr. Brown's Cel-Ray Celery Soda"), ("marshmallows", "Marshmallow Fluff"),
                          ("marshmallows", "Jet-Puffed Marshmallow Creme"), ("marshmallows", "Peeps Marshmallow Chicks")] {
            XCTAssertLessThan(Match.relevance(query: q, name: name), Match.relevant, "\(q): \(name)")
        }
    }

    func testTheStaplesAndEachProductByNameStillMatch() {
        for (q, name) in [("onions", "Sweet Onions"), ("onions", "Pearl Onions"), ("french fried onions", "French's Crispy Fried Onions"),
                          ("celery", "Organic Celery"), ("marshmallows", "Kraft Jet-Puffed Marshmallows"),
                          ("onion rings", "Alexia Onion Rings"), ("marshmallow fluff", "Marshmallow Fluff"), ("marshmallow creme", "Jet-Puffed Marshmallow Creme")] {
            XCTAssertGreaterThanOrEqual(Match.relevance(query: q, name: name), Match.relevant, "\(q): \(name)")
        }
    }
}

/// Mirrors test/qa-aldi-house-brand-slug-2026-11-15.test.js: ALDI's "ALDI Evaporated Milk" slug is its
/// house brand and label words, not another product (Thanksgiving core list, Birmingham, 15 Nov 2026).
final class HouseBrandSlugTests: XCTestCase {
    private func u(_ slug: String) -> URL? { URL(string: "https://www.aldi.us/store/aldi/products/\(slug)") }

    func testAHouseBrandAndLabelWordsAreNotAnotherProduct() {
        XCTAssertNil(ProductFactory.slugProductConflict(name: "ALDI Evaporated Milk", url: u("18647623-baker-s-corner-vitamin-d-added-12-fl-oz")))
    }

    func testASlugNamingAnotherProductIsStillAConflict() {
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "KRO TURKEY STUFFING MIX", url: u("19275341-kroger-sugar-cinnamon-mini-pretzel-20-oz")))
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "ALDI Evaporated Milk", url: u("1-baker-s-corner-chocolate-almond-bark-24-oz")))
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "ALDI Evaporated Milk", url: u("1-friendly-farms-organic-hazelnut-creamer-32-fl-oz")))
    }
}

/// Thanksgiving core list, 18 Nov 2026: Fred Meyer's ranged turkey breast at $2.99 "each" over a stated
/// 6 lb was Portland's best at $0.50/lb, and Costco's "Turkey Flour" answered "turkey" in Salt Lake City.
/// Port of test/qa-ranged-turkey-per-lb-2026-11-18.test.js.
final class RangedTurkeyPerLbTests: XCTestCase {
    private func conflict(_ name: String, _ size: String, _ price: Double, soldByLb: Bool = false, category: String? = nil) -> SizeConflict? {
        ProductFactory.turkeyPerLbConflict(name: name, category: category, size: Units.parseSize(size), nameSize: Units.sizeFromName(name), price: price, soldByLb: soldByLb)
    }

    func testARangedTurkeyPricedEachUnderABirdsPriceIsPerLb() {
        XCTAssertEqual(conflict("Butterball Fresh Bone-In Turkey Breast, All Natural, 3-9 lbs., Serves 3-5", "6 lb", 2.99)?.name, "priced per lb")
        XCTAssertEqual(conflict("Jennie-O Whole Fresh Turkey (16-20 lb)", "20 lb", 1.59)?.name, "priced per lb")
        XCTAssertEqual(conflict("Shady Brook Farms® 24-26 Pound Frozen Turkey", "24 lb", 0.49)?.name, "priced per lb")
    }

    func testARealEachPriceAPerLbListingAFixedWeightAndAPumpkinStand() {
        XCTAssertNil(conflict("Kroger® Tender and Juicy Whole Frozen Turkey (14-16 lb) - Limit 5 at sale retail", "14 lb", 18.99))
        XCTAssertNil(conflict("Jennie-O Basted Frozen Turkey Breast (4-9 lb)", "9 lb", 2.69, soldByLb: true))
        XCTAssertNil(conflict("JENNIE-O OVEN READY Boneless Turkey Breast - 2.75 lb.", "2.75 lb", 8.99))
        XCTAssertNil(conflict("Pumpkin (average weight 15-20lbs)", "15 lb", 6.89))
    }

    func testTurkeyFlourIsNotTurkey() {
        for q in ["turkey", "whole turkey", "fresh turkey"] {
            XCTAssertLessThan(Match.relevance(query: q, name: "Lehi Roller Mills Turkey Flour, 25 lbs"), Match.relevant, q)
        }
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey", name: "Butterball Frozen Whole Turkey"), Match.relevant)
        XCTAssertGreaterThanOrEqual(Match.relevance(query: "turkey flour", name: "Lehi Roller Mills Turkey Flour, 25 lbs"), Match.relevant)
    }
}

/// A cut of meat named after a drink is sold by weight: Jennie-O's "Tequila Lime Flavor Turkey Breast
/// Tenderloin, 24 OZ" read as 24 fl oz (18 Nov 2026). Port of test/qa-meat-not-liquid-2026-11-18.test.js.
final class MeatNotLiquidTests: XCTestCase {
    private func dim(_ name: String, _ size: String) -> Dim? { Units.coerceLiquid(Units.parseSize(size), name: name)?.dim }

    func testMeatNamedAfterADrinkIsSoldByWeight() {
        XCTAssertEqual(dim("Jennie-O Tequila Lime Boneless Turkey Tenderloin", "24 oz"), .weight)
        XCTAssertEqual(dim("BULK FOODS Milk Chocolate Pecan Caramel Patties", "8 oz"), .weight)
        XCTAssertEqual(dim("Oscar Mayer Chopped Ham & Water Product Sliced Deli Sandwich Lunch Meat", "16 oz"), .weight)
    }

    func testDrinksBrothAndCreamAreStillLiquids() {
        XCTAssertEqual(dim("Swanson Turkey Broth", "32 oz"), .volume)
        XCTAssertEqual(dim("Organic Heavy Cream, 16 OZ", "16 oz"), .volume)
    }
}

/// Thanksgiving core list, 18 Nov 2026, second pass. A whole bird or breast with no weight range in its
/// name, sold "each" below what the kind sells for by the pound, is priced per pound (Dillons in Wichita, Cub in Minneapolis,
/// Smart & Final in Phoenix and Los Angeles); and one store's "each" rows no longer turn the comparison
/// away from the other stores (C-Town in Hartford). Port of
/// test/qa-turkey-breast-per-lb-and-dim-2026-11-18.test.js.
final class TurkeyBreastPerLbAndDimTests: XCTestCase {
    private var seq = 0
    private func make(_ store: String, _ name: String, _ size: String, _ price: Double, soldBy: SoldBy = .each, category: String? = "Turkey Breast") -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, soldBy: soldBy, url: URL(string: "https://x/products/\(seq)-turkey"), category: category))!
    }

    func testAnUnrangedBirdOrBreastBelowWhatTheKindSellsForIsPricedPerLb() {
        for (name, size, price, category) in [
            ("Butterball All Natural Fresh Bone-In Turkey Breast", "6 lb", 2.99, "Turkey Breast"),
            ("Festive Frozen Turkey Breast", "4.5 lb", 1.99, "Frozen Turkey Breast"),
            ("Double L Ranch Meats Turkey Breast Random Cuts", "4 lb", 2.39, "Turkey Breast"),
            ("Shady Brook Farms Turkey Breast", "8 lb", 1.99, "Turkey Breast"),
            ("Butterball Fresh Gluten-free All Natural Premium Young Turkey", "10 lb", 1.97, "Whole Turkey"),
        ] {
            let p = make("x", name, size, price, category: category)
            XCTAssertEqual(p.sizeConflict?.name, "priced per lb", name)
            XCTAssertEqual(p.price, price)
            XCTAssertNil(p.unitPrice(.weight), "\(name): no unit price")
        }
    }

    func testRealPackagePricesPartsAndPetFoodStand() {
        for (name, size, price, category) in [
            ("Kroger Frozen Whole Turkey", "14 lb", 9.66, "Whole Turkey"),
            ("Honeysuckle White Frozen Whole Turkey", "12 lb", 4.44, "Whole Turkey"),
            ("Kirkwood Bone-In Turkey Breast", "6 lb", 5.94, "Turkey Breast"),
            ("Kirkwood USDA Fresh Ground Turkey 85% Lean 15% Fat", "48 oz", 9.95, "Ground Turkey"),
            ("Butterball Boneless Turkey Breast Roast", "48 oz", 9.99, "Frozen Turkey Breast"),
            ("Honeysuckle White Frozen Bone-In Turkey Breast", "4.5 lb", 8.96, "Frozen Turkey Breast"),
            ("Stahl-meyer Turkey Frankfurters", "48 oz", 2.89, "Hot Dogs"),
            ("Tony's Fresh Market Turkey Drumsticks", "3.43 lb", 3.29, "Turkey Drumstick"),
            ("Hearty Turkey Breast Recipe Dog Food", "5 lb", 4.49, "Dry Dog Food"),
            ("Butterball Frozen Whole Turkey", "12 lb", 11.88, "Frozen Whole Turkey"),
        ] {
            let p = make("x", name, size, price, category: category)
            XCTAssertNil(p.sizeConflict, name)
            XCTAssertNotNil(p.unitPrice(.weight), "\(name): priced per lb")
        }
    }

    func testOneStoresEachRowsDoNotTurnTheComparisonAwayFromTheOtherStores() {
        let roast = "Butterball Frozen Boneless Turkey Breast Roast with Gravy Packet"
        var results: [String: [Product]] = [
            "aldi": [make("aldi", "Kirkwood Bone-In Turkey Breasts", "per lb", 1.99, soldBy: .lb), make("aldi", "Butterball Boneless Turkey Breast Roast", "48 oz", 12.99)],
            "keyfood": [make("keyfood", "Shady Brook Farms Fresh Turkey Breast", "per lb", 3.19, soldBy: .lb)],
            "stopandshop": [make("stopandshop", "SB Turkey Breast", "1 lb", 7.99)],
            "bjs": [make("bjs", "Butterball Frozen Turkey Breast", "per lb", 3.79, soldBy: .lb), make("bjs", "Butterball Boneless Turkey Breast Roast", "76 oz", 25.39)],
            "bigy": [make("bigy", "Butterball Frozen Turkey Breast", "1 lb", 3.79), make("bigy", roast, "48 oz", 16.49)],
            "shoprite": [make("shoprite", roast, "48 oz", 17.01)],
            "stewleonards": [make("stewleonards", roast, "48 oz", 14.99)],
        ]
        results["ctown"] = ["Fr Turkey Breast", "Turkey Breast", "Shady Brook Farms Turkey Breast Family Pack", "White Turkey Breast", "Turkey Breast BO", "Frozen Turkey Breast",
                            "Turkey Breast Bone In", "Fresh Turkey Breast", "Turkey Breast Thin Sliced", "Turkey Breast Cutlets", "Split Turkey Breast", "Turkey Breast Roast",
                            "Boneless Turkey Breast", "Turkey Breast Tenders", "Young Turkey Breast", "Turkey Breast Fillets", "Skinless Turkey Breast", "Whole Turkey Breast",
                            "Turkey Breast Half"].map { make("ctown", $0, "each", 1.09) }
        let best = Compare.bestPerStore(query: "turkey breast", results: results)
        XCTAssertEqual(best.dim, .weight)
        XCTAssertGreaterThanOrEqual(best.stores.count, 7)
        XCTAssertEqual(best.stores["aldi"]?.product.name, "Kirkwood Bone-In Turkey Breasts")
        let cheapest = best.stores.min { $0.value.perBase < $1.value.perBase }
        XCTAssertEqual(cheapest?.key, "aldi")
    }

    func testTheItemsDecideWhenTheStoresAreCloseAndForOneStoreAlone() {
        // Dinner rolls sell both ways: three stores by weight against two by the roll is not twice as many.
        var rolls: [Product] = []
        for (store, n) in [("a", 6), ("b", 2)] { for i in 0..<n { rolls.append(make(store, "Dinner Rolls \(i)", "12 ct", 2.99 + Double(i), category: "Dinner Rolls")) } }
        for store in ["c", "d", "e"] { rolls.append(make(store, "Dinner Rolls", "12 oz", 2.99, category: "Dinner Rolls")) }
        XCTAssertEqual(Compare.dominantDim(rolls), .count)
        // One store's own list is compared the way most of its rows are.
        var one: [Product] = (0..<5).map { make("a", "Dinner Rolls \($0)", "12 ct", 2.99, category: "Dinner Rolls") }
        one.append(make("a", "Dinner Rolls", "12 oz", 2.99, category: "Dinner Rolls"))
        XCTAssertEqual(Compare.dominantDim(one), .count)
        XCTAssertNil(Compare.dominantDim([]))
    }
}

/// Albuquerque, 18 Nov 2026: Smith's "Butterball Fresh Premium Young Turkey" by the pound at $0.10 was
/// the city's best whole turkey, "90% less than the next-best store". A price per pound of 10c or less
/// is a placeholder, flagged whatever the others cost. Port of test/qa-per-lb-placeholder-2026-11-18.test.js.
final class PerLbPlaceholderTests: XCTestCase {
    private var seq = 0
    private func lb(_ store: String, _ name: String, _ price: Double, estEach: Double? = nil, category: String? = "Whole Turkey") -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: "1 each", price: price, soldBy: .lb, estEach: estEach, url: URL(string: "https://x/products/\(seq)-per-lb"), category: category))!
    }
    private func each(_ store: String, _ name: String, _ size: String, _ price: Double, category: String? = nil) -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: URL(string: "https://x/products/\(seq)-each"), category: category))!
    }

    private func albuquerque() -> [String: [Product]] {
        [
            "smiths": [
                lb("smiths", "Butterball Fresh Premium Young Turkey", 0.1, estEach: 1.3),
                lb("smiths", "Butterball Turkey, Young, Premium", 0.1, estEach: 1.8),
                lb("smiths", "Butterball Whole Fresh Turkey", 1.99),
                lb("smiths", "Kroger Tender and Juicy Whole Frozen Turkey (10-14 lb)", 0.99, category: "Frozen Whole Turkey"),
            ],
            "marketstreet": [lb("marketstreet", "Honeysuckle White Frozen Whole Turkey 16-20 lb", 0.99, category: "Frozen Whole Turkey")],
            "costco": [lb("costco", "Fresh Tom Turkey", 1.23)],
            "sprouts": [lb("sprouts", "Sprouts Fresh Whole Turkey", 2.49)],
        ]
    }

    func testATurkeyAtTenCentsAPoundIsAPlaceholderNeverTheBestPrice() {
        XCTAssertEqual(Compare.perLbPlaceholder, 0.1)
        for q in ["whole turkey", "fresh turkey", "turkey"] {
            let best = Compare.bestPerStore(query: q, results: albuquerque())
            let cheapest = best.stores.values.min { $0.perBase < $1.perBase }
            XCTAssertGreaterThanOrEqual(cheapest?.product.price ?? 0, 0.99, q)
            XCTAssertGreaterThanOrEqual(best.stores["smiths"]?.product.price ?? 0, 0.99, "\(q): Smith's answer is a real price")
        }
        var rows = albuquerque()["smiths"]!
        Compare.flagImplausible(&rows, dim: .weight)
        XCTAssertEqual(rows[0].implausible?.placeholder, true)
        XCTAssertEqual(rows[1].implausible?.placeholder, true)
        XCTAssertEqual(rows[0].implausible?.direction, "low")
        XCTAssertNil(rows[2].implausible)
    }

    func testAPlaceholderIsFlaggedWithNothingToCompareItWithAndByThePieceToo() {
        let two = ["smiths": [lb("smiths", "Butterball Fresh Premium Young Turkey", 0.1), lb("smiths", "Butterball Whole Fresh Turkey", 1.99)]]
        XCTAssertEqual(Compare.bestPerStore(query: "whole turkey", results: two).stores["smiths"]?.product.price, 1.99)
        let peppers: [String: [Product]] = [
            "naturalgrocers": [lb("naturalgrocers", "Green Bell Pepper", 0.09, estEach: 0.03, category: "Green Bell Peppers")],
            "kroger": [each("kroger", "Green Bell Pepper", "1 each", 0.89, category: "Green Bell Peppers")],
            "aldi": [each("aldi", "Green Bell Peppers", "3 ct", 2.29, category: "Green Bell Peppers")],
        ]
        XCTAssertNil(Compare.bestPerStore(query: "green bell pepper", results: peppers).stores["naturalgrocers"], "the placeholder is not a store answer")
    }

    func testRealPricesByThePoundStandAndThePlaceholderDoesNotMoveTheirMedian() {
        let birds: [String: [Product]] = [
            "giant": [lb("giant", "Shady Brook Farms Young Turkey All Natural Frozen", 0.37)], "aldi": [lb("aldi", "Butterball Frozen Whole Turkey", 0.79)],
            "publix": [lb("publix", "Publix Whole Turkey", 0.65)], "wholefoods": [lb("wholefoods", "Whole Turkey: 12-14 lbs", 3.49)], "sprouts": [lb("sprouts", "Sprouts Fresh Whole Turkey", 2.49)],
        ]
        let b = Compare.bestPerStore(query: "whole turkey", results: birds)
        XCTAssertEqual(b.stores.min { $0.value.perBase < $1.value.perBase }?.key, "giant")
        var cabbage = [lb("x", "Cabbage", 0.11, category: "Cabbage")]
        Compare.flagImplausible(&cabbage, dim: .weight)
        XCTAssertNil(cabbage[0].implausible, "eleven cents a pound is not ten")
        var rows = [lb("a", "Whole Turkey", 0.1), lb("b", "Whole Turkey", 1), lb("c", "Whole Turkey", 1), lb("d", "Whole Turkey", 1), lb("e", "Whole Turkey", 1)]
        Compare.flagImplausible(&rows, dim: .weight)
        XCTAssertEqual(rows.map { $0.implausible != nil }, [true, false, false, false, false])
        XCTAssertEqual(rows[0].implausible?.ratio, 0.1)
    }
}

/// Every cached Thanksgiving answer re-scored (1,107 answers, 18-19 Nov 2026): label phrases that hid the
/// store brand (Kroger's "Tender and Juicy" $0.99/lb turkey, ALDI's "Real Chicken Broth Stuffing Mix",
/// "Vitamin D" milk, "Bone In"), the trade's alternate names, and look-alikes that won (tater tots as
/// butter, gravy granules, turnover shells, table cream). Port of test/qa-rescore-matcher-2026-11-19.test.js.
final class RescoreMatcherTests: XCTestCase {
    private func yes(_ q: String, _ name: String, _ category: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(Match.relevance(query: q, name: name, category: category), Match.relevant, "\"\(q)\" should find \"\(name)\"", file: file, line: line)
    }
    private func no(_ q: String, _ name: String, _ category: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(Match.relevance(query: q, name: name, category: category), Match.relevant, "\"\(q)\" should not find \"\(name)\"", file: file, line: line)
    }

    func testALabelPhraseDoesNotHideTheStoreBrand() {
        for q in ["whole turkey", "frozen turkey", "turkey"] { yes(q, "Kroger® Tender and Juicy Whole Frozen Turkey (10-14 lb) - Limit 5 at sale retail", "Frozen Whole Turkey") }
        yes("turkey", "Jennie-O Tender & Juicy Young Turkey", "Whole Turkey")
        yes("whole turkey", "Jennie-O 16/20 Pound Ts Frozen Broth Basted Turkey", "Frozen Whole Turkey")
        yes("evaporated milk", "Carnation Evaporated Milk Vitamin D", "Evaporated Milk")
        yes("evaporated milk", "Carnation Vitamin D Added Evaporated Milk", "Evaporated Milk")
        yes("milk", "Kroger Vitamin D Whole Milk", "Milk")
        yes("milk", "Great Value Whole Vitamin D Milk, Gallon, 128 fl oz", "Milk")
        yes("stuffing mix", "Chef's Cupboard Real Chicken Broth Stuffing Mix", "Boxed Stuffing")
        yes("stuffing mix", "Chef's Cupboard Cornbread Flavor Stuffing Mix", "Boxed Stuffing")
        yes("stuffing mix", "Kroger® Chicken Flavored Stuffing Mix", "Boxed Stuffing")
        yes("gravy", "Food Lion Gravy, Beef Flavored, Homestyle", "Gravies")
        yes("gravy", "Great Value Homestyle Beef Flavored Gravy", "Gravies")
        yes("pie crust", "Baker's Corner Graham Cracker Crust", "Pie Crusts")
        yes("pie crust", "Bettergoods All Butter Pie Crusts", "Frozen Pie Crusts")
        yes("pie crust", "Jus-Rol Rich and Buttery Pie Crust", "Pie Dough")
        yes("dinner rolls", "All Butter Dinner Rolls, 24-count", "Dinner Rolls")
        yes("pecans", "Pecan Pieces Dry Toasted Unsalted", "Nuts")
        yes("turkey breast", "Jennie-O Bone In Turkey Breast", "Turkey Breast")
        yes("chicken thighs", "Bone In Skin On Chicken Thighs", "Chicken Thighs")
    }

    func testTheTradesOtherNameIsTheProduct() {
        yes("whole berry cranberry sauce", "Ocean Spray Whole Cranberry Sauce, Canned Side Dish", "Canned Cranberries")
        yes("whole berry cranberry sauce", "Meijer Canned Cranberry Sauce Whole 14 oz", "Canned Cranberries")
        yes("french fried onions", "Kirkland Signature Crispy Fried Onions", "Crispy Fried Onions")
        yes("french fried onions", "Essential Everyday Fried Onions, Crispy", "Crispy Fried Onions")
        yes("dinner rolls", "Nature's Grain Brown & Serve Roll", "Rolls")
        yes("pumpkin pie", "Publix Bakery Pie, Pumpkin", "Pumpkin Pie")
        yes("pumpkin pie", "Table Talk Pie, Pumpkin", "Pies")
    }

    func testLookAlikesThatWonOrBackedAClaimAreRefused() {
        no("butter", "Kinder's Garlic Butter Restaurant-Style Crispy Tots", "Frozen Tater Tots")
        no("butter", "Bauducco All Butter Panettone", "Panettone")
        no("butter", "Fig Butter", "Nut Butters & Fruit Spreads")
        no("gravy", "Bisto Gravy Granules for Beef", "Gravy Mix")
        no("pie crust", "Kikuet Plantillas Turnover Shells", "Frozen Pie Crusts")
        no("heavy cream", "Lucerne Cream, Table", "Heavy Creams")
        no("heavy cream", "Nestle Table Cream", "Heavy Creams")
        no("celery", "Celery Cabbage", "Napa Cabbage")
        no("brown sugar", "Zulka Sugar, Pure Cane", "Brown Sugars")
        no("brown sugar", "Piloncillo", "Brown Sugars")
        no("turkey breast", "Bravo Pavo Especias", "Turkey Breast")
        no("pecans", "Give & Go Pecan Crostatas", "Pecans")
        no("pecans", "The Fresh Market Pecan-Crusted Cod", "Fish")
        no("pecans", "Collin Street Bakery Pecan Fruitcake", "Pecans")
        no("pecans", "DeLallo Orange Pecan Biscotti", "Biscotti")
        no("pecans", "Bazzini Pecan Supreme", "Trail Mix")
    }

    func testTheWordsStillDoTheirWorkWhereTheyNameAnotherProduct() {
        no("turkey", "Perdue Turkey Tenders", "Turkey")
        no("turkey", "Swanson Turkey Broth", "Broth")
        no("stuffing mix", "Swanson Chicken Broth", "Broth")
        no("milk", "Nature Made Vitamin D3 1000 IU Softgels", "Vitamins")
        no("gravy", "McCormick Brown Gravy Mix", "Gravy Mix")
        yes("gravy", "Heinz HomeStyle Turkey Gravy", "Gravies")
        no("pie crust", "Mrs. Smith's Original Flaky Crust Dutch Apple Pie", "Frozen Pies")
        yes("pie crust", "Pillsbury Pie Crusts", "Pie Dough")
        no("pecans", "Dry Roasted Pecans, Salted", "Snack Nuts")
        yes("pecans", "Fisher Pecan Halves", "Pecans")
        no("heavy cream", "Wellsley Farms Light Cream", "Heavy Creams")
        yes("heavy cream", "Horizon Organic Heavy Whipping Cream", "Heavy Creams")
        no("pumpkin pie", "Pie Pumpkin", "Pumpkins")
        no("french fried onions", "Crispy Fried Onion Rings", "Frozen Appetizers")
        no("jellied cranberry sauce", "Ocean Spray Whole Cranberry Sauce", "Canned Cranberries")
        yes("brown sugar", "Domino Light Brown Sugar, Pure Cane", "Brown Sugars")
        yes("butter", "Land O Lakes Salted Butter", "Salted Butter")
        no("steak", "Bone-In Butt Pork Shoulder Steak", "Pork")
        no("stuffing mix", "Pepperidge Farm Corn Bread Classic Stuffing", "Boxed Stuffing")
    }
}

/// Every cached Thanksgiving answer re-scored (18-19 Nov 2026): the size defects. "N count, M oz" stated
/// as M is a pack only at a warehouse club (Meijer's pie crusts, Dierbergs' rolls); butter sticks, a #10
/// can and Costco's roll names; gravy and rolls are solids; a produce word in a packaged food, a carton
/// grade and a bag are not one loose piece. Port of test/qa-rescore-sizing-2026-11-19.test.js.
final class RescoreSizingTests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, category: String? = nil, url: String? = nil) -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: url.flatMap { URL(string: $0) }, category: category))!
    }
    private func perLb(_ p: Product) -> Double? { p.unitPrice(.weight).map { ($0.perBase * 1600).rounded() / 100 } }

    func testAtASupermarketNCountMOzStatedAsMIsOnePackage() {
        let crust = row("meijer", "Meijer Ready-to-Bake Pie Crusts 2 Count 15 oz", "15 oz", 3.99, category: "Pie Crusts", url: "https://www.instacart.com/products/20604919-meijer-ready-to-bake-pie-crusts-2-ct")
        XCTAssertEqual(crust.base, 15)
        XCTAssertEqual(perLb(crust), 4.26)
        XCTAssertNil(crust.sizeConflict)
        XCTAssertEqual(row("dierbergs", "Dierbergs Bakehouse Bread Split Top Dinner Rolls 16 ct - 20 oz", "20 oz", 4.49).base, 20)
        XCTAssertEqual(row("meijer", "Fresh From Meijer French Dinner Rolls 10 ct 14.1 oz", "14.1 oz", 4.99).base, 14.1)
        XCTAssertEqual(row("walmart", "Keebler Ready Crust Mini Graham Cracker Pie Crusts, Premade Pie Crusts For Baking And No-Bake, 6 ct, 4 oz", "4 oz", 2.97).base, 4)
        XCTAssertEqual(row("kroger", "Butterball Frozen Turkey Burgers, Original Seasoned, 1/3 lb Patties, 6 Count/2 lbs", "32 oz", 12.99).base, 32)
    }

    func testAClubStatesOneUnitADrinkIsPerCanAndAStatedTotalIsThePack() {
        XCTAssertEqual(row("costco", "Artesano the Original Bakery Bread, 2-count, 20 oz", "20 oz", 7.08).base, 40)
        XCTAssertEqual(row("bjs", "Wellsley Farms Blueberry Muffins, 6 ct./6 oz.", "6 oz", 9.79).base, 36)
        XCTAssertEqual(row("bjs", "Gorton's Pub Style Whole Fish Fillets, Wild Caught Cod, Frozen, 10 Count, 32.5 Ounce Package", "32.5 oz", 25.39).base, 32.5)
        let cider = row("aldi", "Wicked Grove Pumpkin Hard Cider - 6 Count, 12 fl oz Cans", "12 fl oz", 7.99)
        XCTAssertEqual(cider.dim, .volume)
        XCTAssertEqual(cider.base, 72)
        XCTAssertEqual(row("samsclub", "Hormel Chili with Beans 6-Pack, 5.63 LB", "15 oz", 8.98).base, 90)
    }

    func testButterSticksANumberTenCanAndCostcosRollNames() {
        let half = row("meijer", "Meijer Salted Butter Sticks 8 oz 2 ct", "8 oz", 2.69, category: "Salted Butter")
        XCTAssertEqual(half.base, 8)
        XCTAssertEqual(perLb(half), 5.38)
        let can = row("smartfinal", "Ocean Spray Whole Cranberry Sauce, Canned Side Dish, #10 Can, 117oz", "117 oz", 11.99)
        XCTAssertEqual(can.base, 117)
        let hawaiian = row("costco", "King's Hawaiian, Hawaiian Sweet Rolls, 16-count, 2-pack", "each", 8.32)
        XCTAssertEqual(hawaiian.dim, .count)
        XCTAssertEqual(hawaiian.base, 32)
        let sixty = row("costco", "Kirkland Signature Dinner Rolls, 7.5 lbs, 60-count", "each", 11.99)
        XCTAssertEqual(sixty.base, 120)
        XCTAssertEqual(perLb(sixty), 1.6)
        // Real packs keep the pack reading.
        XCTAssertEqual(row("x", "Kerrygold Pure Irish Butter Sticks, Salted, 4 oz, 4 ct", "4 ct", 4.99).base, 16)
        XCTAssertEqual(row("costco", "Kerrygold Pure Irish Butter, Salted, 8 oz, 4-count", "each", 13.99).base, 32)
        XCTAssertEqual(row("x", "Chobani Greek Yogurt Cups, 5.3 oz, 12 Count", "12 ct", 9.98).base, 63.6)
        XCTAssertEqual(row("costco", "Kirkland Signature Organic Sugar, 10 lbs, 2-count", "each", 15.99).base, 320)
    }

    func testGravyRollsAndCroutonsAreSoldByWeight() {
        let gravy = row("traderjoes", "Turkey Gravy", "17.6 Oz", 1.69, category: "Dressing & Seasoning")
        XCTAssertEqual(gravy.dim, .weight)
        XCTAssertEqual(perLb(gravy), 1.54)
        XCTAssertEqual(row("rosauers", "Franz Milk Rolls", "14 oz", 3.39, category: "Dinner Rolls").dim, .weight)
        XCTAssertEqual(row("naturalgrocers", "Olivia's Croutons Cornbread Dressing", "12 oz", 8.99, category: "Boxed Stuffing").dim, .weight)
        XCTAssertEqual(row("x", "Hidden Valley Ranch Dressing", "16 oz", 3.99, category: "Salad Dressings").dim, .volume)
        XCTAssertEqual(row("x", "Whole Milk", "64 oz", 2.99, category: "Milk").dim, .volume)
    }

    func testAProduceWordInAPackagedFoodACartonGradeAndABagAreNotOneLoosePiece() {
        for (name, size, price) in [("Simple Truth Organic® Crispy French Fried Onions", "1 each", 3.99), ("The Fresh Market Avocado Rolls", "6 ct", 3.99),
                                    ("Cub White Onion Dinner Rolls", "12 ct", 3.99), ("Best Choice Garlic Dinner Rolls", "6 ct", 2.79),
                                    ("Russet Potato 80 ct", "1 each", 7.99), ("Sweet Potato (Yam)", "1 each", 6.98)] {
            XCTAssertNil(row("x", name, size, price).unitPrice(.weight), "\(name): no price per pound")
        }
        let jumbo = row("traderjoes", "Jumbo Yellow Onions", "1 Each", 0.99, category: "Veggies")
        XCTAssertEqual(jumbo.unitPrice(.weight)?.est, true)
        XCTAssertEqual(perLb(jumbo), 1.1)
        // One loose piece is still estimated.
        XCTAssertEqual(perLb(row("x", "Yellow Onion", "1 each", 0.89)), 1.78)
        XCTAssertEqual(perLb(row("foodlion", "Sweet Potato (Yam)", "1 each", 0.29)), 0.48)
        XCTAssertEqual(perLb(row("x", "Hass Avocados, 4 ct", "4 ct", 5.99)), 3.74)
    }

    func testASlugInTheTradesOtherWordIsTheSameProduct() {
        XCTAssertNil(ProductFactory.slugProductConflict(name: "Orange Sweet Potatoes", url: URL(string: "https://www.instacart.com/products/3256-yams-jewel-per-lb?retailerSlug=sprouts")))
        XCTAssertNil(ProductFactory.slugProductConflict(name: "Marie Callender's Deep Dish Pie Crusts", url: URL(string: "https://www.instacart.com/products/77-marie-callenders-frozen-pie-shell-16-oz")))
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "KRO TURKEY STUFFING MIX", url: URL(string: "https://x/products/19275341-kroger-sugar-cinnamon-mini-pretzel-20-oz")))
        XCTAssertNotNil(ProductFactory.slugProductConflict(name: "Russet Potatoes", url: URL(string: "https://x/products/1-yams-jewel-per-lb")))
    }
}

/// The adversarial review of the 19 Nov fixes ran both code trees over every cached item and row. These
/// are the holes it found: the pie aisle alone is not a pie, "Delights" in a maker's name, the vitamin
/// label, roll butter, club piece counts under 100 lb, drinks stated in oz, sauces named after bread,
/// turkey floors set too low, a two-store dimension flip, and a placeholder as a card price. Ports of the
/// REVIEW tests in test/qa-rescore-*-2026-11-19.test.js and the 18 Nov files.
final class ReviewOfRescoreFixesTests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, category: String? = nil, soldBy: SoldBy = .each, memberPrice: Double? = nil) -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, memberPrice: memberPrice, memberLabel: memberPrice == nil ? nil : "Card price", soldBy: soldBy, url: URL(string: "https://x/products/\(seq)-row"), category: category))!
    }
    private func score(_ q: String, _ name: String, _ category: String, brand: String? = nil) -> Double { Match.relevance(query: q, name: name, brand: brand, category: category) }

    func testTheMatcherReviewFindings() {
        for (name, cat) in [("PIE PUMPKIN", "Pumpkin Pie"), ("Organic Pie Pumpkin", "Pumpkin Pie"), ("Painted Pie Pumpkin", "Pumpkin Pie"), ("Festal Golden Pie Pumpkin", "Pie Fillings")] {
            XCTAssertLessThan(score("pumpkin pie", name, cat), Match.relevant, name)
        }
        XCTAssertGreaterThanOrEqual(score("pumpkin pie", "Fresh From Meijer Pie Pumpkin 8 in", "Pumpkin Pie"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("pumpkin pie", "Publix Bakery Pie, Pumpkin", "Pumpkin Pie"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("pecans", "Northwest Delights Organic Pecans", "Pecans", brand: "Northwest Delights"), Match.relevant)
        XCTAssertLessThan(score("pecans", "Thompson's Bakery Pecan Delights", "Pecans"), Match.relevant)
        XCTAssertLessThan(score("milk", "Weis Quality Evaporated Vitamin D Milk", "Evaporated Milk"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("vitamin", "Spring Valley Vitamin D 25 mcg Softgels", "Vitamin D"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("milk", "Horizon Organic Whole Milk Vitamins A & D", "Milk"), Match.relevant)
        XCTAssertLessThan(score("rolls", "Minerva Dairy Amish Roll Butter, Sea Salt, 2 lb", "Butter"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("butter", "Minerva Dairy Amish Roll Butter, Sea Salt, 2 lb", "Butter"), Match.relevant)
    }

    func testAMakersNameIsNotALookAlikeWhenTheAisleIsTheOneSearched() {
        for (q, name, cat, brand) in [
            ("turkey", "Stew Leonard's 14-16 Lb Fresh Turkey", "Whole Turkey", "Stew Leonard's"),
            ("butter", "Hotel Bar Salted Butter", "Salted Butter", "Hotel Bar"),
            ("butter", "Danish Creamery Butter, Premium, Sea Salted, 4 Sticks", "Salted Butter", "Danish Creamery"),
            ("milk", "Turkey Hill Whole Milk", "Plain Milk", "Turkey Hill"),
            ("dinner rolls", "Wonder Bread Dinner Rolls, Classic, Extra Soft", "Dinner Rolls", "Wonder Bread"),
            ("gravy", "Le Sauce & Co. Gourmet Roasted Chicken Gravy", "Gravies", "Le Sauce & Co."),
            ("heavy cream", "C.F. Burger Creamery Heavy Whipping Cream", "Heavy Whipping Cream", "C.F. Burger Creamery"),
            ("baby food", "Happy Tot Organics Stage 4 Super Foods Baby Food Pouch, 4.22 oz", "Baby Food", "Happy Tot"),
        ] { XCTAssertGreaterThanOrEqual(score(q, name, cat, brand: brand), Match.relevant, name) }
        for (q, name, cat, brand) in [
            ("milk", "Twrl Milk Tea Brown Sugar Chewy Cafe-Style Boba", "Bottled Milk Tea", "Twrl Milk Tea"),
            ("milk", "Meyenberg Goat Milk Certified Humane, Easy to Digest, 100% Pure", "Plain Milk", "Meyenberg Goat Milk"),
            ("marshmallows", "Kellogg's Rice Krispies Treats Crispy Marshmallow Squares, Original", "Other Packaged Treats", "Kellogg's Rice Krispies Treats"),
            ("butter", "Stew Leonard's Broccoli with Garlic Butter Steam Bag", "Frozen Broccoli", "Stew Leonard's"),
            ("onions", "Badia Spices Onion, Flakes", "Dried Onion", "Badia Spices"),
            ("pecans", "Mary Sue Candies Pecan Nougat Egg", "Pecans", "Mary Sue Candies"),
            ("butter", "Kinder's Garlic Butter Restaurant-Style Crispy Tots", "Frozen Tater Tots", "Kinder's"),
        ] { XCTAssertLessThan(score(q, name, cat, brand: brand), Match.relevant, name) }
    }

    func testTheSizingReviewFindings() {
        XCTAssertEqual(row("costco", "Nature's Own Butter Hamburger Buns, 32 oz, 16-count", "each", 5.46).base, 32)
        XCTAssertEqual(row("costco", "Orion Bungo Choco Mochi, 36.83 oz, 36-count", "36.83 oz", 12.4).base, 36.83)
        XCTAssertEqual(row("costco", "Butter, Salted, Block, 1 lb, 30-count", "each", 64.68).base, 480)
        XCTAssertEqual(row("costco", "Golden Fry Crispy French Fries, 5 lbs, 6-count", "each", 24.99).base, 480)
        let broth = row("x", "Swanson Chicken Broth 6 Pack 14.5 oz", "14.5 oz", 6.99)
        XCTAssertEqual(broth.dim, .volume)
        XCTAssertEqual(broth.base, 87)
        XCTAssertEqual(row("x", "StarKist Chunk Light Tuna in Water 4 ct 5 oz Cans", "5 oz", 5.49).base, 20)
        XCTAssertEqual(row("99ranch", "Flying Horse Spring Roll Sweet Chili Sauce", "32 oz", 4.79, category: "Chili Sauces").dim, .volume)
        XCTAssertEqual(row("keyfood", "Michael’s of Brooklyn Home Style Gravy Sauce", "32 oz", 6.99, category: "Tomato Based Sauces").dim, .volume)
        XCTAssertEqual(row("safeway", "International Delight Cinnabon Classic Cinnamon Roll Coffee Creamer", "32 oz", 4.99, category: "Coffee Creamers").dim, .volume)
        XCTAssertEqual(row("x", "Heinz HomeStyle Turkey Gravy", "12 oz", 2.49, category: "Gravies & Sauces").dim, .weight)
        // Turkey floors at the cheapest real per-pound prices: one price step up is still a price per pound.
        XCTAssertEqual(row("dillons", "Butterball All Natural Fresh Bone-In Turkey Breast", "6 lb", 4.99, category: "Turkey Breast").sizeConflict?.name, "priced per lb")
        XCTAssertEqual(row("walmart", "Butterball Fresh Gluten-free All Natural Premium Young Turkey", "10 lb", 2.99, category: "Whole Turkey").sizeConflict?.name, "priced per lb")
        XCTAssertNil(row("x", "Honeysuckle White Frozen Whole Turkey", "12 lb", 4.44, category: "Whole Turkey").sizeConflict)
        XCTAssertNil(row("x", "Kirkwood Bone-In Turkey Breast", "6 lb", 5.94, category: "Turkey Breast").sizeConflict)
    }

    func testTheComparisonReviewFindings() {
        // Two stores against one is not enough to turn the comparison; three are.
        func rows(_ store: String, _ size: String, _ n: Int) -> [Product] { (0..<n).map { row(store, "Dinner Rolls \($0)", size, 2.99 + Double($0), category: "Dinner Rolls") } }
        XCTAssertEqual(Compare.dominantDim(rows("a", "12 ct", 8) + rows("b", "12 oz", 1) + rows("c", "12 oz", 1)), .count)
        XCTAssertEqual(Compare.dominantDim(rows("a", "12 ct", 8) + rows("b", "12 oz", 1) + rows("c", "12 oz", 1) + rows("d", "12 oz", 1)), .weight)
        // A placeholder as a card price, or as a pound for a dime.
        var card = [row("smiths", "Butterball Fresh Premium Young Turkey", "per lb", 1.99, category: "Whole Turkey", soldBy: .lb, memberPrice: 0.1), row("smiths", "Butterball Whole Fresh Turkey", "per lb", 1.99, category: "Whole Turkey", soldBy: .lb)]
        Compare.flagImplausible(&card, dim: .weight)
        XCTAssertEqual(card[0].implausible?.placeholder, true)
        XCTAssertNil(card[1].implausible)
        var noCard = card.map { p -> Product in var q = p; q.implausible = nil; return q }
        Compare.flagImplausible(&noCard, dim: .weight, prefs: PricePrefs(cardPrices: false))
        XCTAssertNil(noCard[0].implausible)
        var pound = [row("smiths", "Butterball Fresh Premium Young Turkey", "1 lb", 0.1, category: "Whole Turkey")]
        Compare.flagImplausible(&pound, dim: .weight)
        XCTAssertEqual(pound[0].implausible?.placeholder, true)
        var lime = [row("x", "Limes", "1 each", 0.1, category: "Limes")]
        Compare.flagImplausible(&lime, dim: .count)
        XCTAssertNil(lime[0].implausible)
    }
}

/// Ports of test/qa-backlog-sizes-2026-11-20.test.js: the open size groups from the 18-19 Nov review of
/// every cached Thanksgiving answer, fixed on 20 Nov 2026.
final class BacklogSizesTests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, category: String? = nil, url: String? = nil) -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: url.flatMap { URL(string: $0) }, category: category))!
    }
    private func slug(_ s: String, _ store: String = "walmart") -> String { seq += 1; return "https://www.instacart.com/products/\(seq)-\(s)?retailerSlug=\(store)" }
    private func perLb(_ p: Product) -> Double? { p.unitPrice(.weight).map { ($0.perBase * 1600).rounded() / 100 } }

    func testACountStatedPieCrustIsPricedByTheWeightItsSlugStates() {
        let walmart = row("walmart", "Great Value 2 Pack 9 Inch Deep Dish Pie Crusts", "2 ct", 1.36, category: "Pie Crusts", url: slug("great-value-deep-dish-pie-crusts-16-oz"))
        XCTAssertEqual(walmart.dim, .count)
        XCTAssertEqual(walmart.unitPrice(.count)?.perBase, 0.68)
        XCTAssertEqual(perLb(walmart), 1.36)
        XCTAssertEqual(walmart.unitPrice(.weight)?.est, true)
        XCTAssertEqual(walmart.unitPrice(.weight)?.slug, true)
        XCTAssertEqual(walmart.size, "2 ct · 16 oz")
        XCTAssertEqual(perLb(row("aldi", "Bake House Creations Pie Crusts - 2 Count", "2 ct", 1.88, url: "https://www.aldi.us/store/aldi/products/31794298-bake-house-creations-pie-crust-14-1-oz")), 2.13)
        let costco = row("costco", "Pillsbury 9\" Pie Crusts, 8-count", "each", 8.7, url: slug("pillsbury-pie-crusts-8-count-56-400-oz", "costco"))
        XCTAssertEqual(costco.size, "8 ct · 56.4 oz")
        XCTAssertEqual(perLb(costco), 2.47)
    }

    func testAWeightStatedDozenOfRollsIsPricedPerRollByItsSlugCount() {
        let rolls = row("walmart", "Great Value Brown'n Serve Enriched Dinner Rolls", "12 oz", 1.05, url: slug("great-value-enriched-brown-n-serve-dinner-rolls-12-ct"))
        XCTAssertEqual(rolls.dim, .weight)
        XCTAssertEqual(((rolls.unitPrice(.count)?.perBase ?? 0) * 1000).rounded() / 1000, 0.088)
        XCTAssertEqual(rolls.unitPrice(.count)?.slug, true)
        XCTAssertEqual(rolls.size, "12 oz · 12 ct")
    }

    func testTheSlugSettlesNothingWhenUnclearAPackATurkeyProduceOrAConflict() {
        XCTAssertNil(ProductFactory.slugMeasure(URL(string: "https://www.instacart.com/products/1-hen-turkey-3-5-lb"), name: "x", category: nil))
        XCTAssertNil(ProductFactory.slugMeasure(URL(string: "https://www.instacart.com/products/1-crusts-12-oz-16-oz"), name: "x", category: nil))
        XCTAssertEqual(ProductFactory.slugMeasure(URL(string: "https://www.instacart.com/products/1-crusts-12-oz-12-0-oz"), name: "x", category: nil)?.base, 12)
        XCTAssertNil(ProductFactory.slugPieces(URL(string: "https://www.instacart.com/products/1-rolls-4-pk")))
        XCTAssertNil(ProductFactory.slugPieces(URL(string: "https://www.instacart.com/products/1-rolls-1-ct")))
        XCTAssertEqual(ProductFactory.slugPieces(URL(string: "https://www.instacart.com/products/1-rolls-12-ct")), 12)
        XCTAssertNil(row("foodcity", "Butterball Frozen Whole Turkey", "1 each", 24.99, url: slug("butterball-frozen-whole-turkey-12-lb")).unitPrice(.weight)?.slug)
        XCTAssertNil(row("kroger", "Yellow Onion", "1 each", 0.89, url: slug("yellow-onion-1-lb")).unitPrice(.weight)?.slug)
        let crust = row("kroger", "Kroger Deep Dish Pie Crust", "16 oz", 2.79, url: slug("kroger-deep-dish-pie-crust-16-oz"))
        XCTAssertEqual(crust.size, "16 oz")
        XCTAssertEqual(Set(crust.unit.keys), ["weight"])
        let mixed = row("kingsoopers", "KRO TURKEY STUFFING MIX", "2 ct", 1.09, url: slug("kroger-sugar-cinnamon-mini-pretzel-20-oz"))
        XCTAssertNotNil(mixed.sizeConflict)
        XCTAssertTrue(mixed.unit.isEmpty)
    }

    func testTheSlugFigureWinsPieCrustAsAnEstimateThatClaimsNoPercent() {
        let tj = row("traderjoes", "Pie Crusts", "22 oz", 4.49)
        let kroger = row("kroger", "Kroger Deep Dish Pie Crust", "16 oz", 2.99)
        let pills = row("target", "Pillsbury Refrigerated Pie Crusts", "14.1 oz", 3.99)
        let walmart = row("walmart", "Great Value 2 Pack 9 Inch Deep Dish Pie Crusts", "2 ct", 1.36, url: slug("great-value-deep-dish-pie-crusts-16-oz"))
        let best = Compare.bestPerStore(query: "pie crust", results: ["traderjoes": [tj], "kroger": [kroger], "target": [pills], "walmart": [walmart]])
        XCTAssertEqual(best.dim, .weight)
        XCTAssertEqual(best.stores["walmart"]?.product.name, walmart.name)
        XCTAssertEqual(best.stores["walmart"]?.est, true)
        let rows = Compare.standings(best.stores)
        XCTAssertEqual(rows.first?.storeId, "walmart")
        if let a = best.stores[rows[0].storeId], let b = best.stores[rows[1].storeId] {
            let claim = Compare.savingsClaim(best: a.product, perBase: a.perBase, est: a.est, runnerUp: b.product, perBase: b.perBase, est: b.est)
            XCTAssertNotEqual(claim?.kind, "exact")
        } else { XCTFail("two stores ranked") }
    }

    func testSlugFiguresNeverChooseTheDimension() {
        let items = [
            row("a", "Crusts 2 ct", "2 ct", 1.5, url: slug("crusts-16-oz")),
            row("b", "Crusts 2 ct", "2 ct", 1.6, url: slug("crusts-16-oz")),
            row("c", "Crusts 2 ct", "2 ct", 1.7, url: slug("crusts-16-oz")),
            row("d", "Crusts", "14.1 oz", 3.5),
            row("e", "Crusts", "15 oz", 3.6),
        ]
        XCTAssertEqual(Compare.dominantDim(items), .count)
    }

    func testABagOfCeleryHeartsIsOnePackageWhateverItCounts() {
        let bjs = row("bjs", "Foxy Organic Organic Celery Hearts", "4 each", 2.59, url: slug("foxy-organic-organic-celery-hearts", "bjs"))
        XCTAssertEqual(bjs.base, 1)
        XCTAssertEqual(bjs.unitPrice(.count)?.perBase, 2.59)
        XCTAssertEqual(bjs.size, "1 pack · 4 each")
        XCTAssertEqual(bjs.sizeSource, "derived")
        XCTAssertNil(row("bravo", "Superior Celery Hearts", "20 oz", 2.18, url: slug("superior-celery-hearts-2-ct")).unitPrice(.count))
        XCTAssertEqual(row("aldi", "Celery", "1 each", 0.95).unitPrice(.count)?.perBase, 0.95)
    }

    func testACannedSolidStatedInFluidOuncesIsItsNetWeight() {
        let kroger = row("kroger", "Kroger Pumpkin, 29oz", "29 fl oz", 2.99, category: "Canned Pumpkin")
        XCTAssertEqual(kroger.dim, .weight)
        XCTAssertEqual(perLb(kroger), 1.65)
        XCTAssertEqual(row("vons", "O Organics Pumpkin, 100% Pure, Solid Pack", "15 fl oz", 2.99).dim, .weight)
        let soup = row("costco", "Campbell's, Cream of Mushroom Soup, 10.5 fl oz, 12-Count", "each", 12.43, category: "Canned Soup")
        XCTAssertEqual(soup.dim, .weight)
        XCTAssertEqual(soup.base, 126)
        XCTAssertEqual(perLb(soup), 1.58)
        XCTAssertEqual(row("safeway", "O Organics Green Beans, No Salt Added, Cut", "14.5 fl oz", 1.99, category: "Canned Green Beans").dim, .weight)
    }

    func testDrinksDessertsAndOtherThingsWithThoseWordsStayByVolume() {
        func vol(_ name: String, _ size: String, _ category: String) -> Dim? { row("x", name, size, 4.99, category: category).dim }
        XCTAssertEqual(vol("REBBL Protein, Spiced Pumpkin Pie", "12 fl oz", "Protein Drinks"), .volume)
        XCTAssertEqual(vol("Hood Pumpkin Eggnog", "32 fl oz", "Eggnog"), .volume)
        XCTAssertEqual(vol("Wegmans Pumpkin Pie Ice Cream, Limited Edition", "48 fl oz", "Ice Cream Tubs"), .volume)
        XCTAssertEqual(vol("Nestle Nestle Lite Cream", "7.6 fl oz", "Condensed Milk"), .volume)
        XCTAssertEqual(vol("Decoart Crafter's Acrylic Paint - Pure Pumpkin", "2 fl oz", "Acrylic Paint"), .volume)
        XCTAssertEqual(vol("Blue Point Mother Pumpkin", "12 fl oz", "Other Ales"), .volume)
        XCTAssertEqual(vol("W2GO Pumpkin Bisque", "24 fl oz", "Prepared Soups"), .volume)
        XCTAssertEqual(Units.coerceSolid(Units.parseSize("348 ml"), name: "Ocean Spray Whole Cranberry Sauce Canned Cranberries")?.unit, "ml")
    }

    func testCreamNamedBackwardsOrPlainlyAndABareQuartAreVolumes() {
        XCTAssertEqual(row("wholefoods", "Cream Heavy Whipping", "32 oz", 12.99).dim, .volume)
        XCTAssertEqual(row("bashas", "Danzeisen Dairy Cream", "16 oz", 5.99).dim, .volume)
        let weis = row("weis", "Dairy Star Heavy Whipping Cream", "qt", 6.69)
        XCTAssertEqual(weis.dim, .volume)
        XCTAssertEqual(weis.base, 32)
        XCTAssertEqual(Units.parseSize("gal")?.base, Units.parseSize("1 gal")?.base)
        XCTAssertEqual(row("x", "Philadelphia Dairy Cream Cheese", "8 oz", 2.99).dim, .weight)
        XCTAssertEqual(Units.parseSize("lb")?.perWeight, true)
    }

    func testAWholeTurkeyStatedAtAFewOuncesHasNoUnitPrice() {
        let fairway = row("fairway", "Maplecrest 10-12 Natural Turkey", "18 oz", 2.21, category: "Whole Turkey")
        XCTAssertNotNil(fairway.sizeConflict)
        XCTAssertTrue(fairway.unit.isEmpty)
        XCTAssertNotNil(row("weis", "Weis Young Turkey", "20 oz", 10.39).sizeConflict)
    }

    func testOnePoundIsAPricePerPoundAndABreastOrGroundTurkeyMayWeighAPound() {
        let hen = row("stopandshop", "Shady Brook Farms® Hen Turkey Frozen", "1 lb", 0.59, category: "Frozen Whole Turkey")
        XCTAssertNil(hen.sizeConflict)
        XCTAssertEqual(perLb(hen), 0.59)
        XCTAssertNil(row("x", "Boneless Turkey Breast Roast", "2 lb", 9.99).sizeConflict)
        XCTAssertNil(row("x", "Jennie-O Lean Ground Turkey", "16 oz", 4.99).sizeConflict)
    }

    func testAOneCountSweetPotatoUnderAPerLbSlugGetsNoPerPieceEstimate() {
        XCTAssertNil(row("kroger", "Sweet Potato", "1 ct", 0.99, url: slug("golden-sweet-potatoes-yams-per-lb", "kroger")).unitPrice(.weight))
        XCTAssertEqual(row("kroger", "Sweet Potato", "1 ct", 0.99).unitPrice(.weight)?.est, true)
    }

    func testABagOfRollsStatedOneEachHasNoPricePerRoll() {
        XCTAssertNil(row("naturalgrocers", "Natural Grocers Brand Products Organic Hawaiian Rolls", "1 each", 6.29).unitPrice(.count))
        XCTAssertEqual(row("x", "King's Hawaiian Original Hawaiian Sweet Rolls", "12 ct", 3.99).unitPrice(.count)?.perBase, 3.99 / 12)
        XCTAssertEqual(row("x", "Bounty Paper Towels Double Rolls", "1 each", 2.99).unitPrice(.count)?.perBase, 2.99)
    }
}

/// Ports of test/qa-backlog-matcher-2026-11-20.test.js.
final class BacklogMatcherTests: XCTestCase {
    private func score(_ q: String, _ name: String, _ category: String, dim: Dim? = .weight, base: Double? = 15, soldBy: SoldBy = .each) -> Double {
        Match.relevance(query: q, name: name, category: category, dim: dim, base: base, soldBy: soldBy)
    }
    private func yes(_ q: String, _ name: String, _ category: String, dim: Dim? = .weight, base: Double? = 15, soldBy: SoldBy = .each, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(score(q, name, category, dim: dim, base: base, soldBy: soldBy), Match.relevant, "\"\(q)\" should find \"\(name)\"", file: file, line: line)
    }
    private func no(_ q: String, _ name: String, _ category: String, dim: Dim? = .weight, base: Double? = 15, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(score(q, name, category, dim: dim, base: base), Match.relevant, "\"\(q)\" should not find \"\(name)\"", file: file, line: line)
    }

    func testASecondFruitOrAnotherSauceIsNotCranberrySauce() {
        no("cranberry sauce", "Sa Strawberry Cranberry Sauce", "Canned Cranberries", base: 16)
        no("cranberry sauce", "Ocean Spray Cran Raspberry Cranberry Sauce", "Canned Cranberries", base: 14)
        no("cranberry sauce", "Stonewall Kitchen Horseradish Sauce, Cranberry", "Horseradish Sauce", base: 12)
        no("cranberry sauce", "Bell-View Cranberry Horseradish Sauce", "Horseradish Sauce", base: 16)
        no("cranberry sauce", "B.Bob's Foods Cranberry Chipotle Sauce", "Other Sauces", base: 14.75)
        no("cranberry sauce", "Mott's Apple Sauce, Cranberry Raspberry", "Fruit Juice Blends", dim: .volume, base: 15.6)
        no("cranberry sauce", "Ocean Spray Crushed Cranberry Orange Fruit Dipping Sauce", "Fruit Juice Blends", base: 12)
    }

    func testPlainWholeBerryAndJelliedCranberrySauceAndOtherFlavouredSauces() {
        yes("cranberry sauce", "Super A Cranberry Sauce", "Canned Cranberries", base: 16)
        yes("cranberry sauce", "Ocean Spray Whole Berry Cranberry Sauce", "Cranberry Sauce", base: 14)
        yes("cranberry sauce", "Ocean Spray Jellied Cranberry Sauce", "Canned Fruit", base: 14)
        yes("hot sauce", "Mango Habanero Hot Sauce", "Hot Sauce", dim: .volume, base: 5)
        yes("bbq sauce", "Sweet Baby Ray's Honey Barbecue Sauce", "BBQ Sauce", base: 18)
    }

    func testCandyPiesPorridgeAndPaintAreNotCannedPumpkin() {
        no("canned pumpkin", "Zachary Pumpkins, Mello Creme", "Gummy Candies", base: 16)
        no("canned pumpkin", "Table Talk Pie, Pumpkin", "Pumpkin Pie", base: 22)
        no("canned pumpkin", "Table Talk Pies Inc. Classic Pumpkin 8-inch Pie", "", base: 22)
        no("canned pumpkin", "Jinga Pumpkin Porridge", "Quick Oats", base: 17.6)
        no("canned pumpkin", "99 Pumpkin Energy Sticks", "Snack Bites", base: 6.35)
        no("canned pumpkin", "Pumpkin Croquette", "", base: 15.51)
        no("canned pumpkin", "Pumpkin Tree Fruit & Vegetable Puree, Organic, Apple, Carrot & Pumpkin", "Baby Food Purees", base: 4)
        no("canned pumpkin", "Noosa Pumpkin Yoghurt, 8 oz", "Traditional Yogurt", base: 8)
        no("canned pumpkin", "Market District Pie Pumpkin", "Pumpkin Pie", base: 24)
    }

    func testEveryCanOfPumpkinStillAnswers() {
        yes("canned pumpkin", "Libby's 100% Pure Pumpkin", "Canned Pumpkin & Pie Filling")
        yes("canned pumpkin", "Great Value Pumpkin", "Canned Vegetables")
        yes("canned pumpkin", "Weis Quality 100% Pure Pumpkin", "Pie Filling")
        yes("canned pumpkin", "Festal Golden Pie Pumpkin", "Pie Fillings")
        yes("pumpkin puree", "Farmer's Market Foods Organic Pumpkin Puree", "")
    }

    func testAnotherBeanOrABlendOfVegetablesIsNotGreenBeans() {
        no("green beans", "Goya Green Lima Beans", "Canned Lima Beans")
        no("green beans", "Asian Taste Green Mung Bean", "Dried Mung Beans", base: 14)
        no("green beans", "Nature's Black Bean Inside Green", "Dried Black Beans", base: 64)
        no("green beans", "Green Valley Pinto Beans", "Canned Pinto Beans")
        no("green beans", "Sultan Premium Green Fava Beans", "Other Frozen Vegetables", base: 14)
        no("green beans", "Member's Mark Mixed Vegetables A Blend Of Carrots Corn Green Beans And Peas", "Frozen Mixed Vegetables", base: 72)
        no("green beans", "Eat Smart Green Beans & Carrots", "Green Beans", base: 12)
        no("green beans", "Glory Foods Seasoned Southern Style Green Beans With Potatoes", "Green Beans", base: 27)
    }

    func testGreenBeansByAnyNameSeasonedOrNotAndEveryBeanForBeans() {
        yes("green beans", "Del Monte BLUE LAKE Cut Green Beans, Canned Vegetables", "Canned Green Beans", base: 14.5)
        yes("green beans", "Birds Eye Steamfresh Cut Green Beans, Frozen Vegetables", "Frozen Green Beans", base: 10)
        yes("green beans", "Organic Snap Green Beans", "Fresh Vegetables", base: nil, soldBy: .lb)
        yes("green beans", "Green Beans with Cracked Pepper & Sea Salt", "", base: 12)
        yes("green beans", "Glory Foods Reduced Sodium Southern Style Green Beans with Garlic, Onion & Sea Salt", "Canned Green Beans", base: 14.5)
        yes("green beans", "String Beans with Garlic", "Green Beans", base: 12)
        yes("beans", "Goya Black Beans", "Canned Beans", base: 15.5)
        yes("black beans", "Goya Black Beans", "Canned Beans", base: 15.5)
        yes("lima beans", "Goya Green Lima Beans", "Canned Lima Beans")
    }

    func testFarinaFiledUnderHeavyCreamIsNotCream() {
        no("heavy cream", "Sa Farina Cream", "Heavy Cream", dim: .volume, base: 28)
        yes("heavy cream", "White Rose Heavy Cream", "Heavy Cream", dim: .volume, base: 8)
    }
}

/// Ports of the club butter tests in test/qa-backlog-sizes-2026-11-20.test.js.
final class BacklogClubButterTests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, category: String? = nil, url: String? = nil) -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: url.flatMap { URL(string: $0) }, category: category))!
    }
    private func slug(_ s: String, _ store: String) -> String { seq += 1; return "https://www.instacart.com/products/\(seq)-\(s)?retailerSlug=\(store)" }
    private func perLb(_ p: Product) -> Double? { p.unitPrice(.weight).map { ($0.perBase * 1600).rounded() / 100 } }

    func testAClubStatesOneBoxOrOnePoundUnderASlugThatWeighsThePack() {
        let sams = row("samsclub", "Member’s Mark Salted Sweet Cream Butter Sticks", "16 oz", 11.88, category: "Salted Butter", url: slug("member-s-mark-salted-sweet-cream-butter-sticks-4-lb", "sams-club"))
        XCTAssertEqual(sams.base, 64)
        XCTAssertEqual(perLb(sams), 2.97)
        XCTAssertEqual(sams.size, "4 × 16 oz")
        XCTAssertEqual(sams.sizeSource, "derived")
        XCTAssertEqual(perLb(row("bjs", "Kerrygold Unsalted Pure Irish Butter", "4 oz", 17.19, category: "Unsalted Butter", url: slug("kerrygold-unsalted-pure-irish-butter-24-oz", "bjs"))), 11.46)
        let wellsley = row("bjs", "Wellsley Farms All Natural Salted Butter", "4 ct", 11.49, category: "Salted Butter", url: slug("wellsley-farms-all-natural-salted-butter-1lb", "bjs"))
        XCTAssertEqual(wellsley.base, 64)
        XCTAssertEqual(perLb(wellsley), 2.87)
    }

    func testTheSameShapesOutsideAClubOrTheButterAisleAreLeftAsTheyWere() {
        let lucerne = row("jewel", "Lucerne Salted Butter", "4 ea", 4.99, category: "Salted Butter", url: slug("lucerne-butter-sweet-cream-salted-16-oz", "jewel-osco"))
        XCTAssertEqual(lucerne.base, 16)
        XCTAssertEqual(perLb(lucerne), 4.99)
        let choc = row("costco", "Ghirardelli Premium Chocolate Assortment Squares, 21.4 oz Bag", "21.4 oz", 15.91, category: "Chocolate Candies", url: slug("ghirardelli-premium-chocolate-assortment-squares-214-oz", "costco"))
        XCTAssertEqual(choc.base, 21.4)
        XCTAssertNil(ProductFactory.slugMeasure(URL(string: "https://www.instacart.com/products/1-crusts-141-oz"), name: "x", category: nil))
        XCTAssertEqual(ProductFactory.slugMeasure(URL(string: "https://www.instacart.com/products/1-crusts-14-1-oz"), name: "x", category: nil)?.base, 14.1)
    }
}

/// Ports of test/qa-backlog-review-2026-11-20.test.js: what the review of the 20 Nov fixes found.
final class BacklogReviewTests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, category: String? = nil, url: String? = nil, member: Double? = nil, memberLabel: String? = nil) -> Product {
        seq += 1
        var input = ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: url.flatMap { URL(string: $0) }, category: category)
        input.memberPrice = member
        input.memberLabel = memberLabel
        return ProductFactory.make(input)!
    }
    private func slug(_ s: String, _ store: String = "x") -> String { seq += 1; return "https://www.instacart.com/products/\(seq)-\(s)?retailerSlug=\(store)" }
    private func measure(_ u: String) -> ParsedSize? { ProductFactory.slugMeasure(URL(string: u), name: "x", category: nil) }
    private func pieces(_ u: String) -> Int? { ProductFactory.slugPieces(URL(string: u)) }
    private func score(_ q: String, _ name: String, _ category: String, dim: Dim = .volume, base: Double = 5) -> Double {
        Match.relevance(query: q, name: name, category: category, dim: dim, base: base)
    }

    func testTheProductIdAndAnASINAreNotTheSlugsSize() {
        let brioche = row("lundsbyerlys", "L&B Brioche Dinner Rolls", "8 ct", 4.99, url: "https://www.instacart.com/products/57858643-l-b-brioche-dinner-rolls-8-ct?retailerSlug=lunds")
        XCTAssertEqual(brioche.size, "8 ct")
        XCTAssertNil(brioche.unitPrice(.volume))
        XCTAssertNil(measure("https://www.instacart.com/products/75764907-lb-marshmallow-crispy-bar"))
        XCTAssertNil(measure("https://www.wholefoodsmarket.com/product/mini-pecan-tart-3ct-b0fd3mlq6l"))
        XCTAssertEqual(measure("https://www.instacart.com/products/25403082-great-value-deep-dish-pie-crusts-16-oz")?.base, 16)
    }

    func testDroppedDecimalsUpToAndPerPoundSlugsSettleNothing() {
        XCTAssertNil(measure("https://www.instacart.com/products/1-true-goodness-organic-dark-brown-sugar-15-lb"))
        XCTAssertNil(measure("https://www.instacart.com/products/1-okra-15-lbs"))
        XCTAssertNil(measure("https://www.instacart.com/products/1-fresh-grown-large-pumpkins-up-to-19-pound-each"))
        XCTAssertEqual(measure("https://www.instacart.com/products/1-potatoes-5-lb")?.base, 80)
        let ham = row("samsclub", "Member's Mark Uncured Boneless Quarter Sliced Ham", "1 each", 5.81, url: slug("member-s-mark-ham-priced-per-pound-2232lb", "sams-club"))
        XCTAssertNil(ham.unitPrice(.weight))
        XCTAssertEqual(ham.size, "1 ea")
    }

    func testRangesDecimalsPacksAndRestatedOuncesAreNotPieces() {
        XCTAssertNil(pieces("https://www.instacart.com/products/1-shrimp-31-to-40-count-raw-tail-off-2-lb"))
        XCTAssertNil(pieces("https://www.instacart.com/products/1-shrimp-16-20-ct"))
        XCTAssertNil(pieces("https://www.instacart.com/products/1-freshness-guaranteed-apple-pie-3-50-ct"))
        XCTAssertNil(pieces("https://www.instacart.com/products/1-rolls-12-ct-2-pack"))
        XCTAssertNil(row("hannaford", "Smiling Hill Farm Pure-Natural Heavy Cream", "1 pt", 5.99, url: slug("smiling-hill-farm-cream-heavy-16-each")).unitPrice(.count))
        let grassland = row("walmart", "Grassland rBST-free, Salted Sweet Cream Butter", "16 oz", 4.96, url: slug("grassland-butter-salted-16-ea"))
        XCTAssertNil(grassland.unitPrice(.count))
        XCTAssertEqual(grassland.size, "16 oz")
    }

    func testTheRowsOwnCountOrWeightWinsOverTheCataloguesSlug() {
        XCTAssertNil(row("meijer", "Fresh From Meijer French Dinner Rolls 10 ct 14.1 oz", "14.1 oz", 4.99, url: slug("fresh-from-meijer-french-dinner-rolls-8-ct")).unitPrice(.count))
        XCTAssertNil(row("aldi", "Barissimo Milk Chocolate Hot Cocoa Mix - 8 Count", "11 oz", 2.79, url: slug("barissimo-milk-chocolate-hot-cocoa-mix-10-ct")).unitPrice(.count))
        XCTAssertNil(row("costco", "La Boulangerie Smoked Ham & Swiss Cheese Pockets, 25.4 oz", "4 ct", 16.78, url: slug("la-boulangerie-ham-swiss-pocket-8-count-25-4-oz", "costco")).unitPrice(.count))
        XCTAssertNil(row("x", "Cut Green Beans", "6 ct", 5.49, url: slug("cut-green-beans-15-oz-6-ct")).unitPrice(.weight))
        XCTAssertNil(row("bjs", "Goya Green Pigeon Peas", "8 pack, /15 oz", 9.99, url: slug("goya-green-pigeon-peas-15-oz", "bjs")).unitPrice(.weight)?.slug)
    }

    func testASlugFigureFarUnderTheStatedOnesIsFlaggedInACountAnswerToo() {
        let stated = [("Rhodes Bake-N-Serv Dinner Rolls", "36 ct", 5.12), ("King's Hawaiian Rolls", "12 ct", 3.99), ("Bakery Dinner Rolls", "12 ct", 3.49), ("Pepperidge Farm Rolls", "12 ct", 3.79)]
            .enumerated().map { i, r in row("s\(i)", r.0, r.1, r.2) }
        let wrong = row("w", "Dinner Rolls", "12 oz", 1.98, url: slug("dinner-rolls-120-ct"))
        let walmart = row("walmart", "Great Value Brown'n Serve Enriched Dinner Rolls", "12 oz", 1.05, url: slug("great-value-enriched-brown-n-serve-dinner-rolls-12-ct"))
        var items = stated + [wrong, walmart]
        Compare.flagImplausible(&items, dim: .count)
        XCTAssertEqual(items[4].implausible?.unconfirmed, true)
        XCTAssertNil(items[5].implausible)
        for i in 0..<4 { XCTAssertNil(items[i].implausible) }
    }

    func testASlugFigureTakesTheMemberPriceTheRowShows() {
        let muffins = row("wholefoods", "Organic Grains English Muffins 6 Count", "13.2 oz", 5.41, url: slug("organic-grains-english-muffins-6-ct"), member: 4.87, memberLabel: "Prime")
        XCTAssertEqual(((Compare.unitFor(muffins, dim: .count, prefs: PricePrefs(prime: true))?.perBase ?? 0) * 1000).rounded() / 1000, 0.812)
        XCTAssertEqual(((Compare.unitFor(muffins, dim: .count, prefs: PricePrefs())?.perBase ?? 0) * 1000).rounded() / 1000, 0.902)
    }

    func testABakerySingleUnderAPluralNameKeepsItsPricePerRoll() {
        XCTAssertEqual(row("bashas", "Bolillos Rolls", "1 each", 0.49).unitPrice(.count)?.perBase, 0.49)
        XCTAssertEqual(row("bashas", "Kaiser Rolls", "1 each", 0.89).unitPrice(.count)?.perBase, 0.89)
        XCTAssertNil(row("naturalgrocers", "Natural Grocers Brand Products Organic Hawaiian Rolls", "1 each", 6.29).unitPrice(.count))
        XCTAssertEqual(row("jewel", "Turkey Dinner With Pie & Rolls", "1 each", 86.99).unitPrice(.count)?.perBase, 86.99)
    }

    func testWhippedToppingsAndCreamsNamedByTheAisleStayByWeight() {
        XCTAssertEqual(row("bjs", "Reddi-wip Original Whipped Dairy Cream Topping", "30 oz", 12.39).dim, .weight)
        XCTAssertEqual(row("x", "So Delicious Non-Dairy Cream Topping", "9 oz", 3.99).dim, .weight)
        XCTAssertEqual(row("x", "Devon Cream Company Double Cream", "6 oz", 5.99, category: "Heavy Creams").dim, .weight)
        XCTAssertEqual(row("wholefoods", "Cream Heavy Whipping", "32 oz", 12.99).dim, .volume)
    }

    func testSeasoningsGibletsSubsAndA102PoundListingAreNotWholeBirdsUnder4Lb() {
        XCTAssertNil(row("x", "Whole Turkey Seasoning", "3 oz", 4.99, category: "Spices").sizeConflict)
        XCTAssertNil(row("x", "Whole Turkey Brining Blend", "24 oz", 9.99).sizeConflict)
        XCTAssertNil(row("x", "Turkey Gizzards", "1.5 lb", 3.49, category: "Whole Turkey").sizeConflict)
        XCTAssertNil(row("shoprite", "Store Prepared Signature Turkey & Cheese, Whole Sub - Sold Cold", "18 oz", 12.47, category: "Prepared Sandwiches and Wraps").sizeConflict)
        XCTAssertNil(row("x", "Honeysuckle White Whole Turkey", "1.02 lb", 1.29, category: "Whole Turkey").sizeConflict)
        XCTAssertNotNil(row("fairway", "Maplecrest 10-12 Natural Turkey", "18 oz", 2.21, category: "Whole Turkey").sizeConflict)
    }

    func testADrinkCanIsNotACannedSolidAndAPackingMediumIsNotADrink() {
        XCTAssertEqual(row("x", "Monster Pumpkin Energy Can", "16 fl oz", 2.99, category: "Energy Drinks").dim, .volume)
        XCTAssertEqual(row("x", "Starbucks Pumpkin Cream Cold Brew Can", "11 fl oz", 3.49, category: "Cold Brew").dim, .volume)
        XCTAssertEqual(row("x", "Cutwater Pumpkin Pie Martini Cans", "12 fl oz", 3.99, category: "Canned Cocktails").dim, .volume)
        XCTAssertEqual(row("x", "Bruce's Yams Cut Sweet Potatoes in Syrup", "29 fl oz", 3.29, category: "Canned Sweet Potatoes").dim, .weight)
    }

    func testAOneCountSweetPotatoUnderAPerLbSlugHasNoPricePerPieceEither() {
        XCTAssertTrue(row("kroger", "Sweet Potato", "1 ct", 0.99, url: slug("golden-sweet-potatoes-yams-per-lb", "kroger")).unit.isEmpty)
    }

    func testTheSauceBeanAndFarinaRulesStayInsideTheirSearches() {
        XCTAssertGreaterThanOrEqual(score("habanero sauce", "Trader Joe's Habanero Hot Sauce", "Salsa & Hot Sauce"), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("sweet and sour sauce", "Kikkoman Dipping Sauce, Sweet & Sour", "Sweet and Sour Sauces", base: 12), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("bbq sauce", "Horsetooth Hot Sauce BBQ Sauce, Hot Mess", "Barbecue Sauces", base: 12), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("chocolate sauce", "Hershey's Mocha Chocolate Sauce", "Dessert Toppings", dim: .weight, base: 15), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("refried beans", "Goya Traditional Refried Pinto Beans", "Canned Refried Beans", dim: .weight, base: 16), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("cannellini beans", "S&W Cannellini White Kidney Beans", "Canned Cannelini Beans", dim: .weight, base: 15.5), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("red beans", "Goya Premium Red Kidney Beans", "Canned Kidney Beans", dim: .weight, base: 15.5), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("flour", "Antimo Caputo Pizzeria Farina 00 Flour", "Flour", dim: .weight, base: 35), Match.relevant)
        XCTAssertGreaterThanOrEqual(score("hot cereal", "Bob's Red Mill Creamy Wheat Farina Hot Cereal", "Hot Cereal", dim: .weight, base: 24), Match.relevant)
        XCTAssertLessThan(score("heavy cream", "Sa Farina Cream", "Heavy Cream", base: 28), Match.relevant)
        XCTAssertLessThan(score("green beans", "Del Monte Cut Green Beans & Peas", "Canned Vegetables", dim: .weight, base: 14.5), Match.relevant)
        XCTAssertLessThan(score("green beans", "Goya Green Lima Beans", "Canned Lima Beans", dim: .weight, base: 15), Match.relevant)
    }

    func testAProductNamedFoodWithTheSearchedThingIsTheFood() {
        func s(_ q: String, _ name: String, _ category: String) -> Double { score(q, name, category, dim: .weight, base: 16) }
        XCTAssertLessThan(s("butter", "Sweet Corn With Butter", "Prepared Vegetables"), Match.relevant)
        XCTAssertLessThan(s("butter", "Brussels Sprouts Halves With Butter Sea Salt & Black Pepper Steam Bag", "Green Brussels Sprouts"), Match.relevant)
        XCTAssertLessThan(s("cheese", "Pickwell Farms Broccoli with Cheese", "Frozen Broccoli"), Match.relevant)
        XCTAssertLessThan(s("marshmallows", "Corona Sweet Cocoa With Marshmallows", "Hot Cocoa Mix"), Match.relevant)
        XCTAssertLessThan(s("pecans", "Blondie With Pecans", ""), Match.relevant)
        XCTAssertLessThan(s("brown sugar", "AGV Okinawa Brown Eight Treasures Deluxe Congee With Brown Sugar", "Other Oats"), Match.relevant)
        XCTAssertGreaterThanOrEqual(s("gravy", "Heinz Brown with Onions Gravy", "Gravies"), Match.relevant)
        XCTAssertGreaterThanOrEqual(s("butter", "Kerrygold Pure Irish Butter", "Butter"), Match.relevant)
        XCTAssertGreaterThanOrEqual(s("green beans", "String Beans with Garlic", "Green Beans"), Match.relevant)
    }
}

/// QA round of 22 Nov - 2 Dec 2026: what the live site and a fresh run of the Thanksgiving core list
/// showed, and the backlog reports verified against the cached answers. Mirrors
/// test/qa-backlog-2026-12-02.test.js.
final class Backlog1202Tests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, basis: PriceBasis = .shelf, url: String? = nil, category: String? = nil) -> Product {
        seq += 1
        return ProductFactory.make(ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: url.flatMap { URL(string: $0) }, category: category, priceBasis: basis))!
    }
    /// One side of a claim: the price per base unit, its basis, and whether it is an estimate and a slug figure.
    private struct Side { var perBase: Double; var basis: PriceBasis = .shelf; var est = false; var slug = false }
    private func kind(_ a: Side, _ b: Side) -> String? {
        let p = row("a", "Pie Crusts", "16 oz", 1, basis: a.basis), q = row("b", "Pie Crusts", "16 oz", 1, basis: b.basis)
        return Compare.savingsClaim(best: p, perBase: a.perBase, est: a.est, slug: a.slug, runnerUp: q, perBase: b.perBase, est: b.est, slug: b.slug)?.kind
    }
    private func slugFigure(_ v: Double, _ basis: PriceBasis = .shelf) -> Side { Side(perBase: v, basis: basis, est: true, slug: true) }

    // MARK: a figure read from a listing's slug is "est.", not a rough estimate

    /// app.cartworth.app, ZIP 60618, "pie crust", 22 Nov 2026: Woodman's 7.93¢/oz est. was "About the
    /// same as ALDI (estimated price), so no saving is claimed", and ALDI's 13.3¢ row was "≈ same".
    func testTwoSlugPricedPieCrustsFortyPercentApartAreNotAboutTheSame() {
        let results: [String: [Product]] = [
            "woodmans": [row("woodmans", "Food Club 9 Inch Regular Pie Crusts", "2 each", 1.19, url: "https://shopwoodmans.com/store/woodmans-food-markets/products/34114300-food-club-frozen-pie-shells-15-oz")],
            "aldi": [row("aldi", "Bake House Creations Pie Crusts - 2 Count", "2 ct", 1.88, url: "https://www.aldi.us/store/aldi/products/31794298-bake-house-creations-pie-crust-14-1-oz")],
            "traderjoes": [row("traderjoes", "Pie Crusts", "22 oz", 4.49)],
            "marianos": [row("marianos", "Kroger Pie Crusts", "14.1 oz", 2.45, basis: .online)],
            "jewelosco": [row("jewelosco", "Pillsbury Refrigerated Pie Crusts", "14.1 oz", 4.13, basis: .online)],
        ]
        let best = Compare.bestPerStore(query: "pie crust", results: results)
        XCTAssertEqual(best.dim, .weight)
        let rows = Compare.standings(best.stores)
        XCTAssertEqual(rows.prefix(2).map(\.storeId), ["woodmans", "aldi"])
        XCTAssertEqual(rows.prefix(2).map(\.verdict), ["best", "dearer"])
        // No spread is drawn around a slug figure either.
        XCTAssertEqual(rows[0].low, rows[0].perBase)
        XCTAssertEqual(rows[0].high, rows[0].perBase)
        guard let w = best.stores["woodmans"], let a = best.stores["aldi"] else { return XCTFail("no pick") }
        XCTAssertTrue(w.est && w.slug && a.est && a.slug)
        let claim = Compare.savingsClaim(best: w.product, perBase: w.perBase, est: w.est, slug: w.slug, runnerUp: a.product, perBase: a.perBase, est: a.est, slug: a.slug)
        XCTAssertEqual(claim?.kind, "ahead")
        XCTAssertEqual(claim?.text, "Less than the next-best store, {store} (estimated price)")
        // The search screen's rows (Comparer, not in the Linux build) are checked in
        // SearchScreenGuardTests.testDEFECTSlugPricedRowsCarryTheirFlagToTheSavingsLineAndChart.
    }

    func testASlugFigureIsSaidInWordsFromOnePercentAndNeverAsANumber() {
        // Same basis: as two stated prices would be "exact", without the figure.
        let p = row("walmart", "Pie Crusts", "16 oz", 1), q = row("traderjoes", "Pie Crusts", "22 oz", 1)
        let c = Compare.savingsClaim(best: p, perBase: 1.36 / 16, est: true, slug: true, runnerUp: q, perBase: 3.27 / 16, est: false)
        XCTAssertEqual(c?.kind, "ahead")
        XCTAssertEqual(c?.text, "Less than the next-best store, {store} (shelf price)")
        XCTAssertNil(c?.pct)
        // Under 1% the two are the same price.
        XCTAssertEqual(kind(slugFigure(0.1), slugFigure(0.1004)), "close")
        // Across bases only the basis's own spread counts.
        XCTAssertEqual(kind(slugFigure(2.13 / 16), Side(perBase: 2.99 / 16, basis: .online)), "ahead")
        XCTAssertEqual(kind(slugFigure(2.13 / 16), Side(perBase: 2.45 / 16, basis: .online)), "close")
        XCTAssertEqual(kind(slugFigure(0.0875, .national), slugFigure(0.14, .online)), "ahead")
        XCTAssertEqual(kind(slugFigure(0.0875, .national), slugFigure(0.12, .online)), "close")
    }

    func testATypicalWeightEstimateKeepsItsThirtyPercent() {
        XCTAssertEqual(kind(Side(perBase: 0.8 / 16), Side(perBase: 1.1 / 16, est: true)), "close")
        XCTAssertEqual(kind(Side(perBase: 0.8 / 16, est: true), Side(perBase: 1.1 / 16, est: true)), "close")
        XCTAssertEqual(kind(Side(perBase: 0.5 / 16), Side(perBase: 1.1 / 16, est: true)), "ahead")
        XCTAssertEqual(kind(Side(perBase: 0.25), Side(perBase: 0.3)), "exact")
        XCTAssertTrue(Compare.isClose(winner: 0.05, .shelf, false, to: 0.06875, .shelf, true))
    }

    // MARK: a package price alone on both shelves (flagLoneBargains)

    private func item(_ store: String, _ name: String, _ size: String, _ price: Double, category: String, soldBy: SoldBy = .each,
                      regular: Double? = nil, onSale: Bool = false, member: Double? = nil, packText: String? = nil, url: String? = nil) -> Product {
        seq += 1
        let link = url ?? (soldBy == .lb ? "https://x/products/\(seq)-per-lb" : "https://x/products/\(seq)-x")
        var input = ProductInput(storeId: store, id: "\(seq)", name: name, sizeText: size, price: price, url: URL(string: link), category: category)
        input.soldBy = soldBy
        input.regularPrice = regular
        input.onSale = onSale
        input.memberPrice = member
        input.packText = packText
        return ProductFactory.make(input)!
    }
    /// Detroit 48202, "celery": Kroger's "Celery Sticks", stated 1 lb, at 29c beside its own $2.89-$3.99.
    private func detroit(price: Double = 0.29, regular: Double? = nil, onSale: Bool = false, member: Double? = nil, krogerRows: Int = 6, stores: [String] = ["aldi", "meijer", "walmart", "costco"]) -> [String: [Product]] {
        let c = "Celery"
        let kroger = [
            item("kroger", "Celery Sticks", "1 lb", price, category: c, regular: regular, onSale: onSale, member: member),
            item("kroger", "Kroger Celery Hearts", "16 oz", 3.99, category: c),
            item("kroger", "Organic Celery", "16 oz", 2.99, category: c),
            item("kroger", "Private Selection Long Celery Sticks", "16 oz", 3.39, category: c),
            item("kroger", "Fresh Cut In Store Diced Celery", "10 oz", 3.99, category: c),
            item("kroger", "DANDY Celery Stick 4in 8oz", "8 oz", 2.89, category: c),
        ]
        let others: [String: Product] = [
            "aldi": item("aldi", "Celery, each", "1 lb container", 0.95, category: c),
            "meijer": item("meijer", "Celery Hearts", "16 oz", 2.49, category: c),
            "walmart": item("walmart", "Marketside Celery Sticks", "16 oz", 2.97, category: c),
            "costco": item("costco", "Organic Celery Sticks, 2.5 lbs", "2.5 lb", 7.45, category: c),
        ]
        var out: [String: [Product]] = ["kroger": Array(kroger.prefix(krogerRows))]
        for s in stores { out[s] = [others[s]!] }
        return out
    }
    /// The pool's flags, as the comparison sets them (every row here is a real match), and the winner.
    private func judge(_ q: String, _ results: [String: [Product]], dim: Dim = .weight) -> (flagged: [Product], top: String?, best: (dim: Dim?, stores: [String: Compare.Best])) {
        var pool = results.keys.sorted().flatMap { results[$0]! }
        Compare.flagImplausible(&pool, dim: dim)
        let best = Compare.bestPerStore(query: q, results: results)
        return (pool, Compare.standings(best.stores).first?.storeId, best)
    }

    func testAPoundOfCelerySticksAt29cAloneOnBothShelvesIsNotTheBestPrice() {
        let r = judge("celery", detroit())
        let sticks = r.flagged.first { $0.name == "Celery Sticks" }
        XCTAssertEqual(sticks?.implausible?.lone, true)
        XCTAssertEqual(sticks?.implausible?.unconfirmed, true)
        XCTAssertEqual(sticks?.implausible?.direction, "low")
        XCTAssertEqual(r.top, "aldi")
        XCTAssertEqual(r.best.stores["kroger"]?.product.name, "Organic Celery", "Kroger's answer is its next row")
    }

    func testAMarkedDownRowStands() {
        XCTAssertEqual(judge("celery", detroit(regular: 2.99)).top, "kroger")
        XCTAssertEqual(judge("celery", detroit(onSale: true)).top, "kroger")
        XCTAssertEqual(judge("celery", detroit(price: 2.49, member: 0.29)).top, "kroger")
        XCTAssertNil(judge("celery", detroit(regular: 2.99)).flagged.first { $0.name == "Celery Sticks" }?.implausible)
    }

    func testACheapPackAnotherStoreComesNearStandsAndSoDoesAPricePerPound() {
        let r = "Russet Potatoes"
        let potatoes: [String: [Product]] = [
            "albertsons": [
                item("albertsons", "Farmer's Promise Russet Potatoes 10lb", "10 lb", 1.99, category: r),
                item("albertsons", "Signature Farms Potatoes, Russet", "5 lb", 3.99, category: r),
                item("albertsons", "O Organics Russet Potatoes", "3 lb", 4.99, category: r),
                item("albertsons", "Russet Potatoes Bag", "5 lb", 4.49, category: r),
                item("albertsons", "Green Giant Russet Potatoes", "5 lb", 4.99, category: r),
            ],
            "safeway": [item("safeway", "Russet Potato Bag", "10 lb", 2.49, category: r)],
            "walmart": [item("walmart", "Russet Potatoes", "5 lb", 2.47, category: r)],
            "aldi": [item("aldi", "Baking Potatoes", "5 lb", 1.99, category: r)],
        ]
        let p = judge("russet potatoes", potatoes)
        XCTAssertEqual(p.top, "albertsons")
        XCTAssertNil(p.flagged.first { $0.price == 1.99 && $0.storeId == "albertsons" }?.implausible)
        let t = "Whole Turkey"
        let birds: [String: [Product]] = [
            "giant": [item("giant", "Shady Brook Farms Young Turkey Frozen", "per lb", 0.49, category: t, soldBy: .lb),
                      item("giant", "Butterball Whole Turkey", "per lb", 1.99, category: t, soldBy: .lb),
                      item("giant", "Nature's Promise Young Turkey Fresh", "per lb", 2.49, category: t, soldBy: .lb),
                      item("giant", "Butterball Fresh Whole Turkey", "per lb", 2.29, category: t, soldBy: .lb),
                      item("giant", "Plainville Farms Young Turkey", "per lb", 2.99, category: t, soldBy: .lb)],
            "safeway": [item("safeway", "Signature Farms Whole Turkey", "per lb", 0.99, category: t, soldBy: .lb)],
            "walmart": [item("walmart", "Butterball Frozen Whole Turkey", "per lb", 0.97, category: t, soldBy: .lb)],
            "costco": [item("costco", "Fresh Tom Turkey", "per lb", 1.23, category: t, soldBy: .lb)],
        ]
        let b = judge("whole turkey", birds)
        XCTAssertEqual(b.top, "giant")
        XCTAssertNil(b.flagged.first { $0.price == 0.49 }?.implausible)
    }

    func testTooShortAShelfTooFewStoresOrARowInsideTheBoundsIsNotJudged() {
        XCTAssertEqual(judge("celery", detroit(krogerRows: 4)).top, "kroger")
        XCTAssertEqual(judge("celery", detroit(stores: ["aldi", "meijer"])).top, "kroger")
        XCTAssertNil(judge("celery", detroit(price: 1.19)).flagged.first { $0.name == "Celery Sticks" }?.implausible)
        let near = judge("celery", detroit(price: 0.69))
        XCTAssertEqual(near.top, "kroger")
        XCTAssertNil(near.flagged.first { $0.name == "Celery Sticks" }?.implausible)
    }

    // MARK: Kroger's "Tender & Juicy" bird is frozen

    private func birdScore(_ q: String, _ name: String, brand: String, category: String) -> Double {
        Match.relevance(query: q, name: name, brand: brand, category: category, soldBy: .lb)
    }

    func testKrogersTenderAndJuicyBirdDoesNotAnswerAFreshTurkey() {
        let name = "Kroger® Tender & Juicy Premium Young Turkey (20-24 lbs) - Limit 5 at sale retail"
        for q in ["fresh turkey", "fresh whole turkey", "fresh young turkey"] {
            XCTAssertLessThan(birdScore(q, name, brand: "Kroger", category: "Whole Turkey"), Match.relevant, q)
            XCTAssertLessThan(birdScore(q, name, brand: "Kroger", category: "Frozen Whole Turkey"), Match.relevant, q)
        }
        for q in ["turkey", "whole turkey"] { XCTAssertGreaterThanOrEqual(birdScore(q, name, brand: "Kroger", category: "Whole Turkey"), Match.relevant, q) }
        XCTAssertGreaterThanOrEqual(birdScore("frozen turkey", name, brand: "Kroger", category: "Frozen Whole Turkey"), Match.relevant)
        for (n, b) in [("Kroger® Fresh Young Turkey (10-14 lb)", "Kroger"), ("Jennie-O Whole Fresh Turkey (16-20 lb)", "Jennie-O"),
                       ("Butterball Premium Tender and Juicy Young Turkey", "Butterball"), ("JENNIE-O Tender & Juicy Young Turkey", "JENNIE-O")] {
            XCTAssertGreaterThanOrEqual(Match.relevance(query: "fresh turkey", name: n, brand: b, category: "Whole Turkey"), Match.relevant, n)
        }
    }

    // MARK: a club's case of pound boxes of butter, by Instacart's pack line

    private func perLb(_ p: Product) -> Double? { p.unitPrice(.weight).map { ($0.perBase * 1600).rounded() / 100 } }

    func testSamsClubButterOneBoxStatedFourByThePackLineIsFourPounds() {
        let unsalted = item("samsclub", "Member's Mark Unsalted Sweet Cream Butter", "16 oz", 12.37, category: "Unsalted Butter", packText: "4 x 16 oz",
                            url: "https://www.instacart.com/products/20558479-daily-chef-sweet-cream-butter?retailerSlug=sams-club")
        XCTAssertEqual(unsalted.base, 64)
        XCTAssertNil(unsalted.sizeConflict)
        XCTAssertEqual(perLb(unsalted), 3.09)
        let salted = item("samsclub", "Member's Mark Salted Sweet Cream Butter", "16 oz", 11.88, category: "Salted Butter", packText: "4 x 16 oz",
                          url: "https://www.instacart.com/products/20207069-member-s-mark-salted-sweet-cream-butter-1-lb?retailerSlug=sams-club")
        XCTAssertEqual(salted.base, 64)
        XCTAssertEqual(perLb(salted), 2.97)
        let lol = item("bjs", "Land O Lakes Salted Butter", "16 oz", 15.29, category: "Salted Butter", packText: "3 x 16 oz",
                       url: "https://www.instacart.com/products/1-land-o-lakes-salted-butter-16-oz?retailerSlug=bjs")
        XCTAssertEqual(lol.base, 48)
        XCTAssertEqual(perLb(lol), 5.1)
    }

    func testSticksOtherAislesSupermarketsAndLongLinesStayInConflict() {
        let conflicted = [
            item("samsclub", "Member's Mark Salted Butter Sticks", "4 oz", 11.64, category: "Salted Butter", packText: "4 x 4 oz", url: "https://www.instacart.com/products/19543779-member-s-mark-salted-butter-sticks?retailerSlug=sams-club"),
            item("samsclub", "Member's Mark Western Style Butter Sticks", "4 oz", 11.64, category: "Salted Butter", packText: "16 x 4 oz", url: "https://www.instacart.com/products/19535067-member-s-mark-western-butter-sticks?retailerSlug=sams-club"),
            item("fredmeyer", "Kroger Salted Butter Sticks", "16 oz", 3.89, category: "Salted Butter", packText: "8 x 16 oz", url: "https://www.instacart.com/products/1-kroger-salted-butter-sticks?retailerSlug=fred-meyer"),
            item("samsclub", "Member's Mark Creamy Peanut Butter Spread", "80 oz", 14.98, category: "Peanut Butter", packText: "2 x 80 oz", url: "https://www.instacart.com/products/1-member-s-mark-creamy-peanut-butter?retailerSlug=sams-club"),
            item("samsclub", "Member's Mark Salted Sweet Cream Butter", "16 oz", 11.88, category: "Salted Butter", packText: "8 x 16 oz", url: "https://www.instacart.com/products/1-member-s-mark-salted-butter?retailerSlug=sams-club"),
        ]
        for p in conflicted {
            XCTAssertNotNil(p.sizeConflict, "\(p.storeId) \(p.name)")
            XCTAssertNil(p.unitPrice(.weight), p.name)
        }
        let noLine = item("samsclub", "Member's Mark Salted Sweet Cream Butter Sticks", "16 oz", 12.37, category: "Salted Butter",
                          url: "https://www.instacart.com/products/18017584-member-s-mark-salted-sweet-cream-butter-sticks-each?retailerSlug=sams-club")
        XCTAssertEqual(noLine.base, 16)
        XCTAssertEqual(perLb(noLine), 12.37)
    }

    // MARK: "1 per lb" is a price per pound

    func testOnePerLbIsAPricePerPound() {
        for t in ["1 per lb", "1 per pound", "per lb", "priced per lb"] { XCTAssertEqual(Units.parseSize(t)?.perWeight, true, t) }
        let sticks = row("stopandshop", "Store Brand Loose Celery Sticks", "1 per lb", 1.19, category: "Celery")
        XCTAssertEqual(sticks.unitPrice(.weight)?.perBase, 1.19 / 16)
        XCTAssertEqual(sticks.unitPrice(.weight)?.est, false)
        let bird = row("stopandshop", "Nature's Promise 10-16 Lb Young Turkey", "1 per lb", 2.99, category: "Whole Turkey")
        XCTAssertNil(bird.sizeConflict)
        XCTAssertEqual(bird.unitPrice(.weight)?.perBase, 2.99 / 16)
        XCTAssertEqual(Units.parseSize("1 lb")?.base, 16)
        XCTAssertEqual(Units.parseSize("1 lb")?.perWeight, false)
        XCTAssertEqual(Units.parseSize("1 each")?.dim, .count)
        XCTAssertEqual(Units.parseSize("1 ct")?.dim, .count)
        XCTAssertNotEqual(Units.parseSize("2 per pack")?.perWeight, true)
    }
}

/// The winter occasion lists priced live in six metros, 29 Dec 2026: New Year's, Lunar New Year, Big Game Sunday and
/// Valentine's Day (ops/coverage/qa-2026-12-29.md). The same rows as the web's four test files of that day.
final class WinterListsTests: XCTestCase {
    private var seq = 0
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, brand: String? = nil, category: String? = nil, soldBy: SoldBy = .each, estPkg: Double? = nil, basis: PriceBasis = .shelf, pack: String? = nil, url: String? = nil) -> Product {
        seq += 1
        var input = ProductInput(storeId: store, id: "\(seq)", name: name, brand: brand, sizeText: size, price: price, soldBy: soldBy, estPkg: estPkg, url: url.flatMap { URL(string: $0) }, category: category, priceBasis: basis)
        input.packText = pack
        return ProductFactory.make(input)!
    }
    private func answer(_ q: String, _ rows: [Product]) -> (dim: Dim?, stores: [String: Compare.Best], order: [String]) {
        let r = Compare.bestPerStore(query: q, results: Dictionary(grouping: rows, by: \.storeId))
        return (r.dim, r.stores, Compare.standings(r.stores).map(\.storeId))
    }
    private func flagged(_ rows: [Product], _ dim: Dim) -> [Product] {
        var items = rows
        Compare.flagImplausible(&items, dim: dim, prefs: PricePrefs())
        return items
    }
    private func score(_ q: String, _ name: String, _ category: String, _ brand: String, _ oz: Double?) -> Double {
        Match.relevance(query: q, name: name, brand: brand, category: category, dim: oz == nil ? nil : .weight, base: oz)
    }
    private func yes(_ q: String, _ name: String, _ category: String = "", _ brand: String = "", oz: Double? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(score(q, name, category, brand, oz), Match.relevant, "\"\(name)\" should answer \"\(q)\"", file: file, line: line)
    }
    private func no(_ q: String, _ name: String, _ category: String = "", _ brand: String = "", oz: Double? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(score(q, name, category, brand, oz), Match.relevant, "\"\(name)\" should not answer \"\(q)\"", file: file, line: line)
    }

    // MARK: The independent review, 29 Dec 2026: searches next to the lists' own

    func testFreshMozzarellaSaysFreshOrItsShape() {
        no("fresh mozzarella", "Happy Farms Mozzarella Cheese Block", "Mozzarella", "Happy Farms")
        no("fresh mozzarella", "Galbani Mozzarella Cheese, 32 oz", "Mozzarella", "Lactalis Retail Dairy Inc")
        no("fresh mozzarella", "Fresh Thyme Market Shredded Whole Milk Mozzarella Cheese", "Mozzarella", "Fresh Thyme Market")
        no("fresh mozzarella", "The Fresh Market Mozzarella Low-moisture Part-skim Shredded Cheese", "Mozzarella", "The Fresh Market")
        yes("fresh mozzarella", "Kirkland Signature Fresh Mozzarella, 18 oz, 2-count", "Mozzarella", "Kirkland Signature")
        yes("fresh mozzarella", "BelGioioso Fresh Mozzarella Cheese, Ball", "Mozzarella", "Belgioioso")
        yes("fresh mozzarella", "Stew Leonard's Mozzarella Knots", "Mozzarella", "Stew Leonard's")
        yes("mozzarella", "Happy Farms Mozzarella Cheese Block", "Mozzarella", "Happy Farms")
    }
    func testABlendOrATrayOfCheesesIsNotTheOneAskedFor() {
        no("cheddar", "Kirkland Signature Cheddar Jack Cheese, 2.5 lbs, 2-count", "Cheese Blend", "Pacific Cheese")
        no("provolone cheese", "Member’s Mark 3 Cheese Blend Low-moisture Part-skim Mozzarella Not Smoked Provolone & Mild Cheddar Cheeses", "Cheese Blend", "Member’S Mark")
        no("shredded parmesan", "Shredded Parmesan Cheese Alternative", "Slices, Shreds, Crumbles", "Trader Joe’s")
        yes("cheese", "Kirkland Signature Cheddar Jack Cheese, 2.5 lbs, 2-count", "Cheese Blend", "Pacific Cheese")
        yes("shredded cheese", "Kraft Mexican Style Cheddar Jack Shredded Cheese", "Cheese Blend", "Kraft")
        yes("colby jack", "Great Value Colby & Monterey Jack Deli Style Sliced Cheese", "Cheese Blend", "Great Value")
    }
    func testBreadedMozzarellaSticksAreNotCheeseNorIsCheeseCrackerJack() {
        no("cheese", "Member’s Mark Battered Mozzarella Sticks", "Frozen Mozzarella Sticks", "Member’S Mark")
        no("mozzarella", "Farm Rich Breaded Mozzarella Cheese Sticks", "Frozen Mozzarella Sticks", "Farm Rich")
        yes("mozzarella sticks", "Farm Rich Breaded Mozzarella Cheese Sticks", "Frozen Mozzarella Sticks", "Farm Rich")
        no("cracker jack", "Cabot Colby Jack Cheese Cracker Cuts, 7 oz", "Cheese Blend", "Cabot")
        no("cracker jack", "Cheez-It Cheddar Jack Letters Baked Snack Crackers, Lunch Snacks, Family Size", "Crackers", "Cheez-It")
        yes("cracker jack", "Cracker Jack Popcorn & Peanuts, Coated, Original Caramel", "Popcorn", "Cracker Jack")
    }
    func testWhiteZinfandelIsPinkRiceWineIsForCookingAndOneJuiceIsNotAnother() {
        no("white wine", "Zinful White Zinfandel", "White Zinfandel", "Zinful")
        yes("white zinfandel", "Zinful White Zinfandel", "White Zinfandel", "Zinful")
        yes("wine", "Zinful White Zinfandel", "White Zinfandel", "Zinful")
        yes("white wine", "Chateau Ste. Michelle Vintage Select Riesling Washington White Wine", "Riesling", "Chateau Ste. Michelle")
        yes("rice wine", "Morita Organic Cooking Rice Wine", "Cooking Wine", "Morita")
        no("lemons", "Bowl & Basket Mandarin Oranges In White Grape & Lemon Juice", "Mandarines", "Bowl & Basket")
        no("apple juice", "Ocean Spray Cranberry Cider", "Apple Juice and Cider", "Ocean Spray")
        yes("cranberry juice", "Ocean Spray Cranberry Juice Cocktail", "Cranberry Juice", "Ocean Spray")
    }
    // MARK: end of the review's matcher tests
    // MARK: the review's price tests
    func testReviewATwelvePackNoCheaperThanABigBottleIsNotASizeTypedWrong() {
        let cans = ["a", "b", "c", "d", "e", "f"].enumerated().flatMap { i, s in [row(s, "Prebiotic Soda \(s)", "12 fl oz", 1.79 + Double(i) / 10, category: "Other Soda"), row(s, "Probiotic Soda \(s)", "12 fl oz", 1.89 + Double(i) / 10, category: "Other Soda")] }
        let bottles = [row("kroger", "Big K Orange Soda", "2 L", 1.09, category: "Other Soda"), row("publix", "Publix Lemon Lime Soda", "2 L", 1.11, category: "Other Soda")]
        func pack(_ price: Double) -> Product { row("aldi", "Summit Cola, 12-Pack", "12 fl oz", price, category: "Cola", pack: "12 x 12 fl oz", url: "https://www.aldi.us/store/aldi/products/18648441-summit-cola-12-fl-oz") }
        XCTAssertEqual(answer("soda", cans + bottles + [pack(3.25)]).stores["aldi"]?.product.price, 3.25)
        // The price of one can on the listing of twelve stays out: the bottles are dearer, so they do not vouch for it.
        XCTAssertNil(answer("soda", cans + bottles + [pack(1.59)]).stores["aldi"])
    }
    func testReviewOneCatalogueEntryUnderTwoNamesDoesNotVouchForItself() {
        func cream(_ store: String, _ name: String, _ size: String, _ price: Double, _ url: String? = nil) -> Product { row(store, name, size, price, category: "Heavy Creams", url: url) }
        let url = "https://www.instacart.com/products/123-darigold-heavy-whipping-cream"
        let r = answer("heavy cream", [cream("qfc", "Darigold Heavy Whipping Cream", "1 gal", 5.99, url), cream("fredmeyer", "Darigold 40% Heavy Whipping Cream", "1 gal", 5.79, url),
                                       cream("safeway", "Lucerne Heavy Whipping Cream", "16 fl oz", 4.99), cream("safeway", "Organic Valley Heavy Whipping Cream", "16 fl oz", 7.49),
                                       cream("pcc", "Organic Valley Heavy Whipping Cream", "16 fl oz", 7.99), cream("aldi", "Friendly Farms Heavy Whipping Cream", "16 fl oz", 4.75)])
        XCTAssertNil(r.stores["fredmeyer"])
        XCTAssertNil(r.stores["qfc"])
        XCTAssertEqual(r.order.first, "aldi")
    }
    func testReviewTheGramsOfProteinAreNotTheWeightOfABar() {
        func bar(_ name: String, _ size: String, _ pack: String) -> Product { row("kroger", name, size, 8.99, category: "Energy Bars", pack: pack) }
        XCTAssertEqual(bar("CLIF BAR Crunchy Peanut Butter 11g Protein Energy Bars, 6 Pack", "2.4 oz", "6 x 2.4 oz").size, "6 × 2.4 oz")
        XCTAssertEqual(bar("Acme 10g Plant Protein Bars, 5 Pack", "1.76 oz", "5 x 1.76 oz").size, "5 × 1.76 oz")
        XCTAssertEqual(bar("RXBAR 52g Protein Bars, 12 Pack", "624 g", "12 x 624 g").base ?? 0, 22.01, accuracy: 0.01)
        // Ketchup and mayonnaise "with … sauce" stay liquids.
        XCTAssertEqual(row("x", "Ketchup with Sriracha Sauce", "14 oz", 2.49, category: "Ketchup").dim, .volume)
        XCTAssertEqual(row("x", "Mayonnaise with Hot Sauce", "12 oz", 2.49, category: "Mayonnaise").dim, .volume)
    }
    // MARK: end of the review's price tests

    // MARK: New Year's and Lunar New Year

    func testTheTomatoAndShrimpDrinkIsNotAShrimpCocktail() {
        no("shrimp cocktail", "Camaronazo Tomato & Shrimp Cocktail, Spicy", "Vegetable Juice", "Camaronazo")
        no("shrimp cocktail", "Camaronazo Tomato & Shrimp Cocktail, Chelada Lime", "Other Cocktail Mixers", "Camaronazo")
        no("shrimp cocktail", "Camaronazo Cocktail, From Concentrate, Spicy, Tomato & Shrimp", "Bloody Mary Mixers", "Camaronazo")
        yes("clam juice", "Bar Harbor Clam Juice", "Clam Juice", "Bar Harbor")
    }
    func testAShrimpRingAndCookedShrimpWithItsSauceIsAShrimpCocktail() {
        yes("shrimp cocktail", "Fremont Fish Market Cooked Shrimp Ring with Cocktail Sauce", "Frozen Whole Shrimp", "Fremont Fish Market")
        yes("shrimp cocktail", "Kroger® Medium Shrimp Small Tray with Cocktail Sauce", "Prepared Shrimp", "Kroger")
        yes("shrimp cocktail", "CenSea 31 40 Large Shrimp Ring with Sauce", "Frozen Whole Shrimp", "Censea")
        yes("shrimp cocktail", "Aqua Star Cooked Shrimp & Cocktail Sauce", "Prepared Shrimp", "Aqua Star")
        yes("shrimp cocktail", "Frederik's by Meijer Cooked Shrimp Ring 31-37 16 oz", "Frozen Whole Shrimp", "Frederik's By Meijer")
        yes("cocktail shrimp", "Specially Selected Cooked Cocktail Shrimp Ring", "Frozen Shrimp", "Specially Selected")
    }
    func testRawBreadedOrImitationShrimpAndAJarOfSauceAreNotAShrimpCocktail() {
        no("shrimp cocktail", "Raw Shrimp Ring, Uncooked", "Frozen Whole Shrimp")
        no("shrimp cocktail", "SeaPak Breaded Butterfly Shrimp with Cocktail Sauce", "Frozen Breaded Shrimp")
        no("shrimp cocktail", "Louis Kemp Surimi Shrimp Shapes with Cocktail Sauce", "Imitation Crab")
        no("shrimp cocktail", "Heinz Zesty Cocktail Sauce", "Cocktail Sauce")
        yes("cocktail sauce", "Heinz Zesty Cocktail Sauce", "Cocktail Sauce")
    }
    func testAWineCoolerAFlavouredSparkletiniAndAFluteAreNotSparklingWine() {
        no("sparkling wine", "Matua Cooler Sauvignon Blanc Sparkling White Wine, New Zealand, 4-Pack Aluminum Can", "Wine-Based Cocktails", "Matua")
        no("sparkling wine", "Verdi Raspberry Sparkletini", "Sparkling Wine", "Verdi")
        no("sparkling wine", "Mainstays Champagne Flute", "Champagne Glasses", "Mainstays")
        no("champagne", "Better Homes & Gardens Flared Champagne Flute - Clear", "Champagne Glasses")
        no("sparkling wine", "Tropi-Cola Sparkling Cola Champagne Soda", "Other Soda", "Tropi-Cola")
        yes("champagne flutes", "Mainstays Champagne Flute", "Champagne Glasses", "Mainstays")
    }
    func testABottleTheStoreFilesUnderChampagneOrSparklingRoseIsSparklingWine() {
        yes("sparkling wine", "House Wine Rose Bubbles", "Sparkling Rose", "House Wine")
        yes("sparkling wine", "Scandi Brut", "Champagne", "Scandi")
        yes("sparkling wine", "Champagne Laurent-Perrier La Cuvée", "Champagne", "Champagne Laurent-Perrier")
        yes("sparkling wine", "Cook's California Champagne Extra Dry White Sparkling Wine Bottle", "Sparkling Wine", "Cook's")
    }
    func testStillWineAndSparklingWaterDoNotAnswerSparklingWine() {
        no("sparkling wine", "Barefoot Cabernet Sauvignon Red Wine", "Cabernet Sauvignon", "Barefoot")
        no("sparkling wine", "Spindrift Unsweetened Strawberry Lemonade Sparkling Water", "Sparkling Water", "Spindrift")
        yes("mimosa", "Soleil Mimosa Classic Orange", "Wine-Based Cocktails")
    }
    func testSaltinesRitzAndButterCrackersAreCrackersWhateverTheirLabelAdds() {
        yes("crackers", "Premium Original Saltine Crackers, Lunch Snacks 16 oz", "Crackers", "Premium")
        yes("crackers", "Ritz Original Crackers, Snacks For Kids And Adults, Lunch Snacks 13.7 oz", "Crackers", "Ritz")
        yes("crackers", "Carr's Original Table Water Crackers, Baked Snack Crackers", "Crackers", "Carr's")
        yes("crackers", "All-American Sweet Butter Snack Crackers", "Crackers")
        yes("crackers", "Annie's Cheddar Squares Organic Cheese Crackers", "Crackers", "Annie's")
    }
    func testCheeseCutForCrackersIsCheeseControlItIsStillFoundByName() {
        no("crackers", "Cabot Colby Jack Cheese Cracker Cuts, 7 oz", "Cheese Blend", "Cabot")
        no("crackers", "Cracker Barrel Extra Sharp Cheddar Cheese Cracker Cuts Tray (24ct)", "Cheddar", "Cracker Barrel")
        yes("cracker barrel cheese", "Cracker Barrel Extra Sharp Cheddar Cheese", "Cheddar", "Cracker Barrel")
        yes("cheese", "Cabot Colby Jack Cheese Cracker Cuts, 7 oz", "Cheese Blend", "Cabot")
        yes("cheese", "Tillamook Cracker Cut Tray, 19.5 oz", "Cheese Party Trays", "Tillamook")
    }
    func testBlackEyedPeasAreBeansAndComeSeasoned() {
        yes("black-eyed peas", "Stater Bros. Blackeye Peas Beans", "Canned Black Eyed Peas", "Stater Bros.")
        yes("black-eyed peas", "Iberia Black Eyed Beans", "Dried Black Eyed Peas", "Iberia")
        yes("black-eyed peas", "Luck's Blackeye Peas Seasoned with Pork", "Canned Black Eyed Peas", "Luck's")
        no("black-eyed peas", "Goya Black Beans", "Canned Black Beans", "Goya")
        no("black-eyed peas", "Green Giant Sweet Peas", "Canned Peas", "Green Giant")
    }
    func testKrautIsNotACabbageAndADewDropCabbageIsOne() {
        no("cabbage", "Organic Red Beet & Cabbage Kraut", "", "Wildbrine")
        no("cabbage", "Jongga Sliced Cabbage Kimchi", "Kimchi")
        yes("cabbage", "Dew Drop Cabbage", "Veggies", "Trader Joe’s")
        yes("cabbage", "Green Cabbage", "Cabbage")
        yes("kimchi", "Jongga Sliced Cabbage Kimchi", "Kimchi")
    }
    func testNeufchatelIsCreamCheeseNotAStoresCheese() {
        no("cheese", "Neufchatel Cheese", "Cream and Creamy Cheeses", "Trader Joe’s")
        yes("cream cheese", "Neufchatel Cheese", "Cream and Creamy Cheeses", "Trader Joe’s")
        yes("neufchatel", "Neufchatel Cheese", "Cream and Creamy Cheeses", "Trader Joe’s")
    }
    func testACheeseNamedByItsVarietyAloneAnswersCheese() {
        yes("cheese", "Sharp Cheddar", "", "Hooks")
        yes("cheese", "First street FS SHARP CHEDDAR 2LB", "Cheddar", "First Street")
        yes("cheese", "Urban Meadow Shredded Mozzarella", "Mozzarella", "Urban Meadow")
        yes("cheese", "Member’s Mark Muenster Slice", "Muenster", "Member’s Mark")
        yes("cheddar cheese", "Tillamook Medium Cheddar Block 8 oz", "Cheddar", "Tillamook")
        yes("sliced cheese", "Wellsley Farms Sliced Provolone", "Provolone", "Wellsley Farms")
        yes("cheese", "Fresh Thyme Market Smoked Gouda Cheese", "Gouda", "Fresh Thyme Market")
    }
    func testACheeseFlavourACheeseDishAndAnotherCheeseDoNot() {
        no("cheese", "Smartfood White Cheddar", "Popcorn", "Smartfood")
        no("cheese", "Goldfish Baked Cheddar", "Crackers", "Goldfish")
        no("cheese", "Annie's Shells & White Cheddar", "Boxed Macaroni and Cheese", "Annie's")
        no("cheese", "Swiss Chard", "Leafy Greens")
        no("cheese", "Turkey & Swiss", "Deli Sandwiches")
        no("cream cheese", "Sharp Cheddar", "Cheddar")
        no("mozzarella cheese", "Sharp Cheddar", "Cheddar")
    }
    func testACheeseSnackAndACheeseMealAreNotCheese() {
        no("cheese", "Leslie's I Heart Cheese", "Other Snacks", "Leslie's")
        no("cheese", "Pulmuone Mozzarella Cheese Topokki", "Frozen Asian Meals", "Pulmuone")
        no("cheese", "Moon Cheese Oh My Gouda", "Cheese Crisps", "Moon Cheese")
        yes("cheese", "Sargento String Cheese Snacks", "Snack Cheese", "Sargento")
    }
    func testAVarietyIsAnsweredByCheeseThatSaysSo() {
        yes("cheddar", "Kraft Sharp Cheddar Cheese", "Cheddar", "Kraft")
        yes("mozzarella", "Great Value Low Moisture Part Skim Mozzarella Cheese", "Mozzarella", "Great Value")
        yes("gouda", "Smoked Gouda Cheese", "Gouda")
        yes("string cheese", "Frigo Cheese Heads String Cheese Snacks", "String Cheese", "Frigo")
        yes("mozzarella sticks", "Farm Rich Breaded Mozzarella Sticks", "Frozen Cheese Sticks", "Farm Rich")
    }
    func testADishMadeWithTheVarietyOrAnotherFormOfItIsNotThatCheese() {
        no("cheddar", "Reese's Premium Cheddar Cheese Croutons", "Croutons")
        no("mozzarella", "Pulmuone Mozzarella Cheese Topokki", "Frozen Asian Meals", "Pulmuone")
        no("fresh mozzarella", "Great Value Shredded Mozzarella Cheese", "Mozzarella", "Great Value")
        no("cheddar", "Goldfish Cheddar Cheese Crackers", "Crackers", "Goldfish")
    }
    func testGyozaAndPotstickerWrappersWrapsAndSkinsAreDumplingWrappers() {
        yes("dumpling wrappers", "Shirakiku Gyoza Wraps", "Frozen Dumpling and Wonton Wraps", "Shirakiku")
        yes("dumpling wrappers", "Nanka Seimen Golden Dragon Gyoza Skins", "Frozen Dumpling and Wonton Wraps")
        yes("dumpling wrappers", "Twin Dragon Premium Potstickers Gyoza Wrappers", "Wrapping Dough")
        yes("dumpling wrappers", "New Hong Kong Noodle Pot Sticker Wraps", "Wraps")
        yes("dumpling wrappers", "Haitai Dumpling Skin", "Frozen Dumplings")
        yes("wonton wrappers", "Nasoya Won Ton Wraps", "Wrapping Dough")
        yes("egg roll wrappers", "Melissa's Egg Roll Wraps", "Wrapping Dough")
    }
    func testAnotherWrapperOrTheFoodMadeWithOneIsNotADumplingWrapper() {
        yes("dumpling wrappers", "Wei-Chuan Dumpling Wrapper", "Frozen Dumpling and Wonton Wraps", "Wei-Chuan")
        no("dumpling wrappers", "Twin Dragon Egg Roll Wrappers", "Wrapping Dough")
        no("dumpling wrappers", "Blue Dragon Spring Roll Wrappers", "Wrapping Dough")
        no("dumpling wrappers", "Ajinomoto Chicken Hane Gyoza Dumplings", "Frozen Dumplings")
        no("dumpling wrappers", "Pulmuone Thin Wrap Kimchi Dumplings", "Frozen Dumplings")
    }
    func testAWrapperIsNotTheFoodMadeWithIt() {
        no("dumplings", "Wei-Chuan Dumpling Wrapper", "Frozen Dumplings", "Wei-Chuan")
        no("wontons", "Frieda's Wonton Wrappers", "Wrapping Dough")
        no("egg rolls", "Twin Dragon Egg Roll Wrappers", "Wrapping Dough")
        yes("gyoza", "Ajinomoto Gyoza", "Frozen Dumplings", "Ajinomoto")
    }
    func testTheBokChoyAisleDoesNotMakeANapaCabbageBokChoy() {
        no("bok choy", "Napa Cabbage", "Bok Choy")
        no("bok choy", "On Choy", "Bok Choy")
        no("bok choy", "Organic Girl Rebel Greens", "Bok Choy")
        yes("bok choy", "Bok Choy", "Bok Choy")
        yes("bok choy", "Baby Bok Choy", "Bok Choy")
        yes("bok choy", "MAIN PLU Bok Choy", "Bok Choy")
        yes("bok choy", "Taiwanese Bokchoy", "Bok Choy")
        yes("bok choy", "Taylor Farms Baby Bok-Choy", "Bok Choy")
        yes("bok choy", "Pak Choi", "Bok Choy")
        yes("pak choi", "Baby Bok Choy", "Bok Choy")
        yes("napa cabbage", "Napa Cabbage", "Bok Choy")
    }
    func testAPastaShapeAndANoodleBowlToEatFromAreNotNoodles() {
        no("noodles", "Creamette Mezze Penne", "Egg Noodles", "Creamette")
        no("noodles", "Over & Back Noodle Bowls with Chopsticks", "Bowls")
        yes("noodles", "Pad Thai Rice Noodle", "Rice Noodles")
        yes("noodles", "No Yolks Enriched Macaroni Product Extra Broad Noodles", "Egg Noodles", "No Yolks")
        yes("penne", "Creamette Mezze Penne", "Egg Noodles", "Creamette")
    }
    func testACanIsNotTheFruitAskedForAlone() {
        no("mandarins", "Geisha Mandarin Oranges", "Canned Oranges", "Geisha")
        yes("mandarins", "Wonderful Halos Mandarin Oranges", "Mandarins")
        yes("mandarins", "Satsuma", "Mandarins")
        yes("mandarin oranges", "Geisha Mandarin Oranges", "Canned Oranges", "Geisha")
        yes("whole tomatoes", "Cento Whole Peeled Tomatoes", "Canned Whole Tomatoes", "Cento")
    }
    func testCannedFruitIsAnsweredByWhatACanHolds() {
        yes("canned peaches", "Del Monte Sliced Peaches in Heavy Syrup", "Canned Peaches", "Del Monte")
        yes("canned tomatoes", "Hunt's Diced Tomatoes", "Canned Tomatoes", "Hunt's")
        yes("pineapple chunks", "Dole Pineapple Chunks in 100% Pineapple Juice", "Canned Pineapple", "Dole")
        yes("tuna", "Genova Yellowfin Tuna in Extra Virgin Olive Oil", "Canned Tuna", "Genova")
        no("olive oil", "Genova Yellowfin Tuna in Extra Virgin Olive Oil", "Canned Tuna", "Genova")
        no("pineapple juice", "Dole Pineapple Chunks in 100% Pineapple Juice", "Canned Pineapple", "Dole")
    }

    // MARK: Big Game Sunday

    func testAPizzaInFrozenPizzasAnswersFrozenPizzaWithoutTheWordFrozenInItsName() {
        yes("frozen pizza", "Mama Cozzi's Pizza Kitchen Pepperoni Rising Crust Pizza", "Frozen Pizzas", "Mama Cozzi's Pizza Kitchen")
        yes("frozen pizza", "Kirkland Signature Artisan Crust Pepperoni Pizza, 21.52 oz, 4-count", "Frozen Pizzas", "Kirkland Signature")
        yes("frozen pizza", "Great Value Rising Crust Supreme Pizza", "Frozen Pizzas", "Great Value")
        yes("frozen pizza", "Red Baron Deep Dish Singles Pepperoni Pizzas", "Frozen Pizzas", "Red Baron")
    }
    func testAPizzaIsNamedForItsToppingsAndCrust() {
        yes("frozen pizza", "Mama Cozzi's Pizza Kitchen Rising Crust Four Cheese Pizza", "Frozen Pizzas", "Mama Cozzi's Pizza Kitchen")
        yes("frozen pizza", "Jack's Original Thin Crust Sausage & Pepperoni Pizza", "Frozen Pizzas", "Jack's")
        yes("frozen pizza", "DiGiorno Cheese Stuffed Crust Pepperoni Pizza", "Frozen Pizzas", "DiGiorno")
        yes("pizza", "Stouffer's Cheese French Bread Pizza", "Frozen Pizzas", "Stouffer's")
        yes("frozen pizza", "DiGiorno Frozen Pizza - Pepperoni Pizza - Crispy Pan Pizza Crust", "Frozen Pizzas", "DiGiorno")
    }
    func testDoughCrustsPoppersPuffsAndPocketsAreNotAPizza() {
        no("frozen pizza", "Tiseo's Frozen Pizza Dough Frozen Pizza Dough", "Frozen Dough", "Tiseo's Frozen Pizza Dough")
        no("frozen pizza", "Annie's Frozen Uncured Pepperoni Pizza Poppers", "Frozen Pizza Snacks", "Annie's")
        no("frozen pizza", "Caulipower Cauliflower Pizza Crust", "Frozen Pizza Crusts", "Caulipower")
        no("frozen pizza", "Iltaco Four Cheese Pizza Puff", "Frozen Pizza Snacks", "Iltaco")
        no("pizza", "Hot Pockets Pepperoni Pizza - 4 Pack", "Frozen Pockets and Sandwiches", "Hot Pockets")
        no("frozen pizza", "Tuscan Kitchen Meatball Calzone", "Prepared Pizza", "Tuscan Kitchen")
        no("pizza crust", "Red Baron Four Cheese Pizza", "Frozen Pizzas", "Red Baron")
    }
    func testAGlutenAndGrainFreePizzaAPestoPizzaAndARicottaPizzaArePizzas() {
        yes("frozen pizza", "Against The Grain Gluten & Grain Free Margherita Pizza, Family Size, Nut Free", "Frozen Pizzas", "Against The Grain")
        yes("frozen pizza", "Sprouts Basil Pesto Chicken Pizza", "Frozen Pizzas", "Sprouts")
        yes("frozen pizza", "Natural Grocers Organic Spinach Ricotta Pizza", "Frozen Pizzas", "Natural Grocers")
    }
    func testCheeseSausageAndToppingsSoldForAPizzaAreNotAPizza() {
        no("pizza", "Galbani Shredded Pizza Cheese", "Shredded Cheese", "Galbani")
        no("pizza", "Kraft Shredded Pizza Cheese", "", "Kraft")
        no("pizza", "Al Fresco Pizza Chicken Sausage", "Chicken Sausage", "Al Fresco")
        no("pizza", "Hormel Pizza Bacon Topping", "Bacon", "Hormel")
        yes("frozen pizza", "Amy's Frozen Cheese Pizza, Hand Stretched Crust", "", "Amy's")
    }
    func testLunchablesPizzaIsFoundByItsOwnNameAndIsNoAnswerToPizza() {
        yes("lunchables pizza", "Lunchables Extra Cheesy Pizza and Pepperoni Pizza Variety Pack", "Snack Packs", "Lunchables")
        no("pizza", "Lunchables Extra Cheesy Pizza and Pepperoni Pizza Variety Pack", "Snack Packs", "Lunchables")
    }
    func testTheThingsAroundAPizzaStillAnswerTheirOwnSearch() {
        yes("pizza dough", "Tiseo's Frozen Pizza Dough", "Frozen Dough")
        yes("pizza crust", "Boboli Original Pizza Crust", "Pizza Crust", "Boboli")
        yes("pizza sauce", "Rao's Classic Pizza Sauce", "Pizza Sauce", "Rao's")
        yes("pizza rolls", "Totino's Pepperoni Pizza Rolls", "Frozen Pizza Snacks", "Totino's")
        yes("pizza puffs", "Iltaco Deluxe Pizza Puffs", "Frozen Pizza Snacks", "Iltaco")
    }
    func testAColaIsASodaWhereTheStoreFilesItAsOneAndSoAreCreamSodaAndCitrusDrop() {
        yes("soda", "Summit Cola, 2 Liter Bottle", "Cola", "Summit")
        yes("soda", "Pepsi, 12 fl oz, 36-count", "Cola", "Pepsi")
        yes("soda", "Summit Citrus Twist, 2 Liter Bottle", "Fruit Flavored Soda", "Summit")
        yes("soda", "Big K Soda, Citrus Drop", "Fruit Flavored Soda", "Big K")
        yes("soda", "Virgil's Cream Soda", "Cream Soda", "Virgil's")
        yes("soda", "Wahaha Vitamin A&D & Calcium Soft Drink", "Fruit Flavored Soda", "Wahaha")
        yes("diet soda", "Diet Coke, 12 fl oz, 35-count", "Cola", "Coca-Cola")
    }
    func testSodasFindsWhatSodaFinds() {
        yes("sodas", "Sam's Choice Cola Soda, Bottle", "Cola", "Sam's Choice")
        yes("sodas", "Summit Cola, 2 Liter Bottle", "Cola", "Summit")
        yes("diet sodas", "Diet Coke, 12 fl oz, 35-count", "Cola", "Coca-Cola")
        no("sodas", "French Market Sparkling Lemonade", "Sodas & Mixers", "Trader Joe's")
    }
    func testIceCreamAndBakingSodaToothpasteAreNotLetInWithCreamSoda() {
        no("soda", "Breyers Cream Soda Float Ice Cream", "Ice Cream", "Breyers")
        no("baking soda", "Arm & Hammer Baking Soda Cream Toothpaste", "Toothpaste", "Arm & Hammer")
    }
    func testBakingSodaSodaCrackersSeltzerAndLemonadeAreNotSoda() {
        no("soda", "Arm & Hammer Pure Baking Soda", "Baking Soda", "Arm & Hammer")
        no("soda", "Keebler Export Soda Crackers Tin", "Crackers", "Keebler")
        no("soda", "Polar Seltzer Sparkling Seltzer Water", "Sparkling Water", "Polar")
        no("soda", "French Market Sparkling Lemonade", "Sodas & Mixers", "Trader Joe's")
        no("baking soda", "Coca-Cola Cola", "Cola", "Coca-Cola")
        no("club soda", "Pepsi Cola", "Cola", "Pepsi")
    }
    func testIceGlazedWingsAreRawWings() {
        yes("chicken wings", "Great Value Chicken Party Wings, Flats & Drummettes, Ice Glazed", "Frozen Chicken Wings", "Great Value")
        no("chicken wings", "Jumbo BBQ Glazed Wings", "Chicken Wings")
    }

    // MARK: Valentine's Day

    func testAFoodFlavouredWithChocolateIsNotChocolate() {
        no("chocolate", "Dolce Mia Chocolate Dream Italian Dessert Collection, 12.7 oz, 6-count", "Other Bakery Desserts")
        no("chocolate", "Chocolate Brooklyn Babka", "Sweet Stuff", "Trader Joe's")
        no("chocolate", "Northgate Market Rosca De Chocolate", "Other Bakery Desserts")
        no("chocolate", "Chocolate Mascarpone", "Cream and Creamy Cheeses", "Trader Joe's")
        no("chocolate", "Dipped Chocolate Deli Pop", "Other Bakery Desserts")
        no("chocolate", "Oishi Chocolate Pillows", "Packaged Cookies")
        no("chocolate", "Dark Chocolate Mini Grahams")
        no("chocolate", "Organic Premium Hot Chocolate")
        no("chocolate", "Cortes Embajador Sweet Baking Chocolate", "Baking Bars")
    }
    func testChocolateCandyIsChocolate() {
        yes("chocolate", "Hershey's Milk Chocolate XL, Candy Bar, 4.4 oz (16 Pieces)", "Chocolate Candies", "Hershey's")
        yes("chocolate", "Hershey's Milk Chocolate Snack Size, Candy Bag, 10.35 oz", "Chocolate Candies", "Hershey's")
        yes("chocolate", "Dove PROMISES Holiday Gifts Milk Chocolate Candy Christmas", "Chocolate Candies", "Dove")
        yes("chocolate", "Hershey's NUGGETS Milk Chocolate Candy Share Pack, 9.2 oz", "Chocolate Candies", "Hershey's")
        yes("chocolate", "M&M's Milk Chocolate Candy, 62 oz Jar", "Chocolate Candies", "M&M's")
        yes("chocolate", "Lindt Lindor Assorted Chocolate Candy Truffles", "Chocolate Candies", "Lindt")
        yes("milk chocolate", "Hershey's Milk Chocolate Candy Bar", "Chocolate Candies", "Hershey's")
        yes("dark chocolate", "Lindt Excellence 85% Cocoa Dark Chocolate Candy Bar", "Chocolate Candies", "Lindt")
    }
    func testLongerChocolateSearchesAndStoreBrandChocolateAreUnchanged() {
        yes("chocolate", "Choceur Dark Chocolate", "Chocolate Candies", "Choceur")
        yes("chocolate", "Tony's Chocolonely Dark Chocolate", "Chocolate Candies")
        yes("chocolate", "Milk Chocolate Bar")
        yes("baking chocolate", "Cortes Embajador Sweet Baking Chocolate", "Baking Bars")
        yes("hot chocolate", "Organic Premium Hot Chocolate")
        yes("chocolate chips", "Semi-Sweet Chocolate Chips", "Chocolate Chips")
        yes("chocolate cake", "Chocolate Cake", "Bakery Cakes")
        no("chocolate milk", "Milkita Chocolate Milk Candy", "Chewy Candies")
    }
    func testAFrozenOrDriedBerryIsNotTheFreshFruit() {
        no("strawberries", "Great Value Whole Strawberries", "Frozen Strawberries", "Great Value")
        no("strawberries", "Member's Mark Sliced Strawberries", "Frozen Strawberries")
        no("strawberries", "Signature SELECT Strawberries & Bananas, Sliced", "Frozen Fruit Mixes")
        no("strawberries", "Karen's Naturals Organic Just Strawberries", "Dried Berries")
        no("blueberries", "Kirkland Signature Organic Blueberries, 3 lbs", "Frozen Blueberries")
        no("strawberries", "Sliced Strawberries", "", oz: 48)
    }
    func testFreshBerriesCutOrNotAndAnAskedForForm() {
        yes("strawberries", "Strawberries Package", "Strawberries")
        yes("strawberries", "Limited Edition Fresh Strawberries", "Strawberries")
        yes("strawberries", "Metropolitan Market Sliced Strawberries", "Strawberries", oz: 16)
        yes("frozen strawberries", "Great Value Whole Strawberries", "Frozen Strawberries", "Great Value")
        yes("dried cranberries", "Ocean Spray Craisins Dried Cranberries", "Dried Berries", "Ocean Spray")
        yes("raisins", "Sun-Maid Raisins", "Raisins", "Sun-Maid")
    }
    func testPreservesAndYoghurtAreNotStrawberries() {
        no("strawberries", "Strawberry Preserves made with Fresh Strawberries", "Nut Butters & Fruit Spreads", "Trader Joe's")
        no("strawberries", "Strawberry Rhubarb Yoghurt")
        no("strawberries", "Strawberry Soft Licorice")
        no("apricots", "Organic Apricot Preserves", "Nut Butters & Fruit Spreads", "Trader Joe's")
        yes("candy", "YumEarth Organic Gluten Free Licorice, Strawberry", "Licorice Candy")
        yes("strawberries", "Strawberries 1 Lb", "Fruits", "Trader Joe's")
        yes("strawberry preserves", "Smucker's Strawberry Preserves", "Fruit Preserves", "Smucker's")
    }
    func testAGlassALipstickACookingWineAndASauceAreNotWine() {
        no("wine", "Mainstays Cachet Stemless Glass", "Wine Glasses", "Mainstays")
        no("wine", "Revlon Lip Liner, Longwear, Wine 670", "Lip Liner", "Revlon")
        no("wine", "Wine Cooking Red")
        no("wine", "Red Wine Jus")
        yes("champagne flutes", "Mainstays Champagne Flute", "Champagne Glasses", "Mainstays")
        yes("wine glasses", "Mainstays Stemless Wine Glasses", "Wine Glasses", "Mainstays")
    }
    func testAWineNamedByItsGrapeIsWine() {
        yes("wine", "Kirkland Signature Cabernet Sauvignon, 3 L", "Cabernet Sauvignon", "Kirkland Signature")
        yes("wine", "Franzia Crisp White", "White Blend", "Franzia")
        yes("wine", "Charles Shaw Merlot", "Wine, Beer & Liquor", "Trader Joe's")
        // "Extra Dry" is how sweet it is, not dry goods.
        yes("wine", "Freixenet Cordon Negro Extra Dry Cava Sparkling White Wine", "Cava", "Freixenet")
        no("wine", "Goya Dry White Cooking Wine", "Cooking Wine", "Goya")
        no("wine", "Simpler Times Lager", "Wine, Beer & Liquor", "Trader Joe's")
        no("wine", "Welch's Concord Grape Juice", "Grape Juice", "Welch's")
    }
    func testAFishCutAFrozenDinnerAndJerkyAreNotSteak() {
        no("steak", "Fresh Catfish Steak", "Catfish Steaks")
        no("steak", "Buffalo Steak", "Buffalo")
        no("steak", "Shark Steak", "Shark")
        no("steak", "Night Hawk Steak 'N Taters", "Other Frozen Entrees")
        no("steak", "Jack Link's Extra Thick Cut Original Steak Strips", "Meat Jerky")
        yes("steak", "Beef Heel Steak", "Beef Steak")
        yes("steak", "Philly Gourmet Steaks, 100% Pure Beef, Sliced", "Frozen Steaks")
        yes("steak", "Great Range Bison Ribeye Steak", "Bison")
        yes("swordfish steak", "Swordfish Steak", "Swordfish Steaks")
        // A whole cut and cubes are not steaks, though the store files them beside the steaks.
        no("steak", "Kirkland Signature USDA Prime Beef Ribeye Whole Boneless", "Ribeye Steak", "Kirkland Signature")
        no("steak", "Beef Round Cubes", "Cubed Steak")
        yes("steak", "Tony's Fresh Market Delmonico Boneless Chuck", "Chuck Steak")
    }
    func testWhatAStoreFilesAwayFromItsFreshProduceIsNotTheFruit() {
        no("strawberries", "Fanta Strawberry Soda Bottle", "Fruit Flavored Soda", "Fanta")
        no("strawberries", "Mott's Strawberry Applesauce", "Applesauce", "Mott's")
        no("cherries", "Sprouts Cherry Turnovers", "Turnovers", "Sprouts")
        no("apples", "Apple AirTag (2nd generation), 4-pack", "Item Trackers", "Apple")
        no("oranges", "Dozen Orange Roses", "Fresh Cut Roses")
        no("lemons", "Bonne Maman Lemon Curd", "Fruit Curds", "Bonne Maman")
        no("limes", "Kikkoman Ponzu, Lime", "Other Sauces", "Kikkoman")
        // Fresh fruit answers from every fresh aisle, and from a store that names none.
        yes("apples", "Honeycrisp Apple", "Honeycrisp Apples")
        yes("apples", "Organic Gala Apples", "Fruits", "Trader Joe's")
        yes("tomatoes", "Tomatoes on the Vine", "Tomatoes on the Vine")
        yes("mandarins", "Sumo Citrus", "Mandarins")
        yes("mandarins", "Organic Satsuma", "Satsuma")
        yes("strawberries", "Organic Strawberries")
        yes("strawberries", "Organic Strawberries", "Unclassifiable")
        yes("strawberry soda", "Fanta Strawberry Soda Bottle", "Fruit Flavored Soda", "Fanta")
    }
    func testAFreshProduceAisleIsKnownByItsName() {
        for c in ["Strawberries", "Hass Avocado", "Veggies", "Fruits", "Sweet Potatoes", "Baby Carrots", "Fresh Vegetables", "Bananas", "Yellow Onions", "Scallions", "Tomatoes on the Vine", "Cilantro"] { XCTAssertTrue(Units.freshProduceAisle(c), c) }
        for c in ["Frozen Strawberries", "Canned Peaches", "Dried Berries", "Prepared Potatoes", "Boxed Potato Sides", "Apple Pie", "Potato Chips", "Fruit Flavored Soda", "Banana Milk", "Frozen Corn", "Item Trackers", "Fruit Snacks", "Peanuts", ""] { XCTAssertFalse(Units.freshProduceAisle(c), c) }
        XCTAssertFalse(Units.freshProduceAisle(nil))
    }
    func testASoupPacketIsNotAsparagus() {
        no("asparagus", "Maggi Sby Creamy Asparagus", "Instant Soup", "Maggi")
        yes("asparagus", "White Asparagus", "Asparagus")
    }
    func testAnAisleThatOnlyStartsWithChocolateIsAnotherFood() {
        no("chocolate", "Kroger Chocolate Pie", "Chocolate Pie")
        no("chocolate", "Chocolate Covered Pretzels", "Chocolate Covered Pretzels")
        no("chocolate", "Petit Chocolat Specialty Wine", "Chocolate Wine")
    }
    func testAPoundOfWholeStrawberriesFiledWithTheFreshOnesStaysATwoPoundBagAndAMixedBowlDoNot() {
        yes("strawberries", "Whole Strawberries", "Strawberries", oz: 16)
        no("strawberries", "Whole Strawberries", "", oz: 16)
        no("strawberries", "Western Beef Whole Strawberries", "Strawberries", "Western Beef", oz: 32)
        no("strawberries", "Strawberry, Tangerine & Grape Bowl", "Mixed Fruits")
        yes("strawberries", "Gelson's Sliced Strawberries", "Mixed Fruits", "Gelson's")
    }
    func testTheCrockeryRuleLeavesTheOtherThingsKeptWithWineGlasses() {
        yes("wine decanter", "Glass Wine Decanter", "Wine Glasses")
        yes("cocktail glasses", "Libbey Martini Glasses", "Cocktail Glasses")
    }
    func testAGrenacheRoseIsWine() {
        yes("wine", "Browne Family Vineyard, Grenache Rosé, Columbia Valley, 750 ml", "Grenache Rose")
    }
    func testACounterThatSellsMeatAndFishStillSellsSteak() {
        yes("steak", "Beef Ribeye Steak", "Meat & Seafood")
        no("steak", "Catfish Steak", "Meat & Seafood")
    }

    // MARK: sizes and prices

    func testShrimpSoldWithItsSauceIsWeighedNotPoured() {
        let tray = row("marianos", "Kroger® Medium Shrimp Small Tray with Cocktail Sauce", "11 oz", 5.99, brand: "Kroger", category: "Prepared Shrimp")
        XCTAssertEqual(tray.dim, .weight)
        XCTAssertEqual(tray.base, 11)
        // Kroger's own shrimp cocktail states fluid ounces in the shrimp case.
        let floz = row("kroger", "Kroger® Shrimp Cocktail with Cocktail Sauce", "7 fl oz", 6.99, brand: "Kroger", category: "Prepared Shrimp")
        XCTAssertEqual(floz.dim, .weight)
        XCTAssertEqual(floz.base, 7)
        // Any food served with a sauce, not only shrimp.
        for (store, name, size, price, category) in [("fredmeyer", "Dockside Classics Premium Crab Cakes with Cocktail Sauce 4 Count", "12 oz", 6.99, "Crab Cakes"),
                                                     ("freshthyme", "Niman Ranch Pulled Pork with Barbecue Sauce", "14 oz", 9.69, "Prepared Pulled Pork"),
                                                     ("kroger", "Chop House Sirloin Steak with Steakhouse Sauce", "10 oz", 12.99, "Sirloin Steaks"),
                                                     ("x", "Cooked Shrimp with Rémoulade Sauce", "12 oz", 9.99, "Prepared Shrimp")] {
            XCTAssertEqual(row(store, name, size, price, category: category).dim, .weight, name)
        }
        // A sauce, a marinade and the shrimp drink are still poured.
        for (size, name) in [("21 oz", "Soy Vay Veri Veri Teriyaki Marinade and Sauce"), ("12 oz", "Heinz Zesty Cocktail Sauce"), ("14.5 oz", "Hunt's Tomato Sauce")] {
            XCTAssertEqual(Units.coerceLiquid(Units.parseSize(size), name: name)?.dim, .volume, name)
        }
        XCTAssertEqual(row("caputos", "Camaronazo Tomato & Shrimp Cocktail, Spicy", "32 fl oz", 4.29, category: "Vegetable Juice").dim, .volume)
    }

    func testLosAngelessBestShrimpCocktailIsShrimpByThePound() {
        let a = answer("shrimp cocktail", [
            row("elsuper", "Camaronazo Cocktail, From Concentrate, Spicy, Tomato & Shrimp", "64 fl oz", 5.49, brand: "Camaronazo", category: "Bloody Mary Mixers"),
            row("northgate", "Small Shrimp Cocktail", "19.6 oz", 10.49, category: "Prepared Shrimp", basis: .online),
            row("aldi", "Fremont Fish Market Cooked Shrimp Ring with Cocktail Sauce", "16 oz", 8.99, brand: "Fremont Fish Market", category: "Frozen Whole Shrimp"),
            row("ralphs", "Kroger® Medium Shrimp Small Tray with Cocktail Sauce", "11 oz", 6.99, brand: "Kroger", category: "Prepared Shrimp", basis: .online),
        ])
        XCTAssertEqual(a.dim, .weight)
        XCTAssertEqual(a.order, ["northgate", "aldi", "ralphs"])
    }

    func testALinkThatNamesTheShrimpInSpanishNamesTheSameProduct() {
        let p = row("cermak", "LARGE COCKTAIL SHRIMP", "per lb", 10.19, category: "Prepared Shrimp", soldBy: .lb, url: "https://www.instacart.com/products/22128856-camaron-cocido-per-lb")
        XCTAssertNil(p.sizeConflict)
    }

    func testByWeightTwoCheapBigBagsDoNotVouchForEachOther() {
        let boxes = [("aldi", "Savoritz Sourdough Rosemary Crackers", "5 oz", 2.99), ("aldi", "Savoritz Cranberry & Sea Salt Artisan Crisps", "5.3 oz", 4.29), ("jewel", "Carr's Table Water Crackers", "4.25 oz", 3.99), ("marianos", "Kii Naturals Artisan Crisps", "5.3 oz", 5.49)]
            .map { row($0.0, $0.1, $0.2, $0.3, category: "Crackers") }
        let bag = row("superiorgrocers", "La Moderna Animalitos Animal Crackers", "1 kg", 2.19, category: "Packaged Cookies"), other = row("northgate", "Gamesa Animalitos Crackers", "1 kg", 2.29, category: "Packaged Cookies")
        let a = answer("crackers", boxes + [bag, other])
        XCTAssertEqual(a.dim, .weight)
        XCTAssertEqual(a.order.first, "aldi")
        XCTAssertEqual(flagged(boxes + [bag, other], .weight)[4].implausible?.sizeOutlier, true)
    }

    func testACountGradeIsNotASizeAndARangeStillIsOne() {
        for (text, amount, unit) in [("Cooked Shrimp Ring 31-37 16 oz", 16.0, "oz"), ("Cooked Shrimp 26-30 2 lb", 2.0, "lb"), ("Raw Shrimp 16-20 32 oz", 32.0, "oz")] {
            let p = Units.parseSize(text)
            XCTAssertEqual(p?.amount, amount, text)
            XCTAssertEqual(p?.unit, unit, text)
            XCTAssertEqual(p?.range, false, text)
        }
        let ring = row("meijer", "Frederik's by Meijer Cooked Shrimp Ring 31-37 16 oz", "16 oz", 9.99, category: "Frozen Whole Shrimp")
        XCTAssertNil(ring.sizeConflict)
        XCTAssertEqual(ring.base, 16)
        XCTAssertEqual(row("kowalskis", "Autumnwood Farm Homogenized Whole Milk", "1 Half Gallon", 5.89).base, 64)
        for (text, amount, range) in [("12-14 oz", 12.0, true), ("12 to 14 oz", 12.0, true), ("YOUNG TURKEY 10 16LB", 10.0, true), ("Turkey. 20 24 Pounds", 20.0, true), ("1 1/2 lb", 1.5, false)] {
            let p = Units.parseSize(text)
            XCTAssertEqual(p?.amount, amount, text)
            XCTAssertEqual(p?.range, range, text)
        }
    }

    func testKeyFoodsEightOunceCheddarIsNotAPricePerPound() {
        let perLb = row("keyfood", "Urban Meadow Extra Sharp Cheddar Cheese", "per lb", 1.99, brand: "Urban Meadow", category: "Cheddar", soldBy: .lb)
        let pack = row("keyfood", "Urban Meadow Extra Sharp Cheddar Cheese", "8 oz", 1.99, brand: "Urban Meadow", category: "Cheddar")
        let rows = [perLb, pack, row("aldi", "Happy Farms Colby Jack Cheese", "16 oz", 2.98, category: "Cheese Blend"), row("walmart", "Great Value Sharp Cheddar Cheese", "8 oz", 1.97, category: "Cheddar")]
        let a = answer("cheese", rows)
        XCTAssertEqual(a.stores["keyfood"]?.product.key, pack.key)
        XCTAssertEqual(a.order.first, "aldi")
        XCTAssertEqual(flagged(rows, .weight)[0].implausible?.packagePrice, true)
        XCTAssertNil(flagged(rows, .weight)[1].implausible)
        // A price per pound beside a package of another price, or with an estimated weight, stands.
        let beef = [row("keyfood", "Fresh Ground Beef 80% Lean", "per lb", 4.99, category: "Ground Beef", soldBy: .lb), row("keyfood", "Fresh Ground Beef 80% Lean", "12 oz", 5.49, category: "Ground Beef")]
        let ribeye = [row("keyfood", "Boneless Ribeye Steak", "per lb", 9.99, category: "Beef Steak", soldBy: .lb, estPkg: 8.4), row("keyfood", "Boneless Ribeye Steak", "13 oz", 9.99, category: "Beef Steak")]
        XCTAssertNil(flagged(beef, .weight)[0].implausible)
        XCTAssertNil(flagged(ribeye, .weight)[0].implausible)
    }

    func testAPackLineOverASizeThatIsAlreadyTheWholePack() {
        // Six packets that add up to the stated size are not counted six times.
        let schar = row("naturalgrocers", "Schar Table Crackers", "7.4 oz", 6.79, category: "Crackers", pack: "6 x 7.4 oz", url: "https://www.instacart.com/products/1-schar-table-crackers-gluten-free-6-pack-1-2-oz")
        XCTAssertEqual(schar.base, 7.4)
        XCTAssertNil(schar.sizeConflict)
        let spindrift = row("cermak", "Spindrift Unsweetened Strawberry Lemonade Sparkling Water", "96 fl oz", 10.19, category: "Sparkling Water", pack: "8 x 96 fl oz",
                            url: "https://www.instacart.com/products/24505983-spindrift-sparkling-water-strawberry-lemonade-8-pack-12-fl-oz?retailerSlug=cermak-fresh-market")
        XCTAssertEqual(spindrift.base, 96)
        XCTAssertNil(spindrift.sizeConflict)
        XCTAssertEqual(row("freshmarket", "Fever-Tree Pineapple Ginger Beer Soda, 4-pack, 6.76oz Bottle, 0.0% ABV", "27.2 fl oz", 7.89, pack: "4 x 27.2 fl oz").base, 27.2)
        XCTAssertEqual(row("groceryoutlet", "7UP Lime Lemon Soda, 7.5 fl oz mini cans, 10 pack", "75 fl oz", 6.49, pack: "10 x 75 fl oz").base, 75)
        // A line over the size of one package is still multiplied.
        XCTAssertEqual(row("samsclub", "Honey Maid Honey Graham Crackers, 4 Pack", "14.4 oz", 13.99, category: "Graham Crackers", pack: "4 x 14.4 oz", url: "https://www.instacart.com/products/1-honey-maid-graham-crackers-4-pack-14-4-oz").base, 57.6)
        XCTAssertEqual(row("groceryoutlet", "Matua Cooler Sauvignon Blanc Sparkling White Wine, New Zealand, 4-Pack Aluminum Can", "8.4 fl oz", 4.99, category: "Wine-Based Cocktails", pack: "4 x 8.4 fl oz",
                           url: "https://www.instacart.com/products/29803029-matua-sauvignon-blanc-kiwi-cooler-4-pack").base ?? 0, 33.6, accuracy: 1e-9)
        XCTAssertEqual(row("aldi", "Sprite Lemon Lime Soda, 12 Pack", "12 oz", 8.1, category: "Lemon & Lime Soda", pack: "12 x 12 oz").base, 144)
        XCTAssertEqual(row("x", "Coca-Cola Soda, 12 fl oz Cans, 12 Pack", "12 fl oz", 8.1, pack: "12 x 12 fl oz").base, 144)
    }

    func testAPackCountedTwiceIsNotAStoresPrice() {
        func at(_ store: String, _ name: String, _ size: String, _ price: Double, _ pack: String? = nil) -> Product { row(store, name, size, price, pack: pack) }
        let pack = at("sprouts", "Momofuku Sweet & Spicy Noodles 4 Pack", "14.11 oz", 11.49, "4 x 14.11 oz"), egg = at("sprouts", "Sprouts Organic Wide Egg Noodles", "16 oz", 3.49)
        XCTAssertEqual(pack.size, "4 × 14.11 oz")
        let rows = [pack, at("sprouts", "Momofuku Sweet & Spicy Noodles Single Packet", "3.53 oz", 3.99), egg]
        XCTAssertEqual(answer("noodles", rows).stores["sprouts"]?.product.id, egg.id)
        XCTAssertEqual(flagged(rows, .weight)[0].implausible?.packTotal, true)
        // One of the four weighs what the single weighs; a club's case of butter; two pounds for two half pounds.
        let right = at("samsclub", "Momofuku Sesame Miso Noodles 4 Pack", "3.62 oz", 11.49, "4 x 3.62 oz")
        XCTAssertEqual(answer("noodles", [right, at("samsclub", "Momofuku Sesame Miso Noodles Single Packet", "3.62 oz", 3.99)]).stores["samsclub"]?.product.id, right.id)
        let butter = at("samsclub", "Member's Mark Salted Sweet Cream Butter Sticks 4 Pack", "16 oz", 11.88, "4 x 16 oz")
        XCTAssertEqual(answer("butter", [butter, at("samsclub", "Member's Mark Salted Butter", "4 oz", 11.64)]).stores["samsclub"]?.product.id, butter.id)
        let two = at("samsclub", "Kraft Shredded Cheddar Cheese 2 Pack", "16 oz", 8.99, "2 x 16 oz")
        XCTAssertEqual(answer("shredded cheddar cheese", [two, at("samsclub", "Kraft Shredded Cheddar Cheese", "8 oz", 4.49)]).stores["samsclub"]?.product.id, two.id)
    }

    func testSalsaAndSourCreamInOuncesAreWeightsAndAHotSauceIsPoured() {
        for (name, size, category) in [("Salsa Autentica", "12 Oz", "Salsa & Hot Sauce"), ("Pico de Gallo Salsa Mild", "12 Oz", "Salsa & Hot Sauce"), ("Fresh Thyme Market Tequila Lime Salsa", "16 oz", "Salsas"),
                                       ("Straus Family Creamery Organic Sour Cream made with organic milk and enzymes", "8 oz", "Sour Cream"), ("Ludwig Dairy 18% Milk Fat Sour Cream", "8 oz", "Sour Cream")] {
            XCTAssertEqual(row("x", name, size, 2.49, category: category).dim, .weight, name)
        }
        for (name, size, category) in [("Sriracha Sauce", "18 Oz", "Salsa & Hot Sauce"), ("Salsa Huichol Hot Sauce", "6.5 oz", "Hot Sauces"), ("Hot Mama Salsa Hot Chili Oil", "9 oz", "Chili Oil"), ("Salsa Huichol Black", "6.4 fl oz", "Hot Sauces")] {
            XCTAssertEqual(row("x", name, size, 2.49, category: category).dim, .volume, name)
        }
        // Jewel's "16 fl oz" at $1.99 is the 8 oz tub: as 16 oz it would be half the true price.
        XCTAssertNil(row("jewel", "Lucerne Sour Cream", "16 fl oz", 1.99, category: "Sour Cream", url: "https://www.instacart.com/products/7218-lucerne-sour-cream-8-oz").unitPrice(.weight))
    }

    func testOneAvocadoIsOneAvocadoAndABagOfThemIsNot() {
        func perEach(_ store: String, _ name: String, _ size: String, _ price: Double, _ category: String? = "Hass Avocado") -> Double? { row(store, name, size, price, category: category).unitPrice(.count)?.perBase }
        XCTAssertEqual(perEach("x", "Hass Large Avocado", "1 avocado", 0.73), 0.73)
        XCTAssertEqual(perEach("wholefoods", "Medium Hass Avocado", "", 0.69, nil), 0.69)
        XCTAssertEqual(row("wholefoods", "Medium Hass Avocado", "", 0.69).sizeSource, "derived")
        XCTAssertNil(perEach("x", "Medium Hass Avocado", "", 0.69, nil))
        XCTAssertNil(perEach("wholefoods", "Hass Avocado Bag", "", 3.88, nil))
        XCTAssertNil(perEach("x", "Red Onions", "1 onion", 3.46, "Red Onions"))
        XCTAssertNil(perEach("bjs", "Hass Avocados", "each", 8.89))
        XCTAssertEqual(perEach("x", "Large Avocados, each", "each", 0.55), 0.55)
        XCTAssertEqual(perEach("x", "Avocado", "1 each", 5.99), 5.99)
        XCTAssertNotNil(perEach("x", "Large Avocado Hass Variety, 5-count", "each", 10.56))
    }

    func testTheOuncesAgainInTheSlugAreNotACount() {
        func size(_ name: String, _ stated: String, _ category: String, _ slug: String) -> String { row("x", name, stated, 3.99, category: category, url: "https://www.instacart.com/products/27574649-\(slug)").size }
        XCTAssertEqual(size("Calidad Round Yellow Corn Tortilla Chips, Jumbo Size, 24 Ounce Bag", "24 oz", "Tortilla Chips", "calidad-nachos-round-tortilla-chips-24-ct"), "24 oz")
        XCTAssertEqual(size("Meijer Flaky Butter Crescent Rolls 8 oz", "8 oz", "Pastry Doughs", "meijer-flaky-butter-flavored-crescent-rolls-8-ct"), "8 oz · 8 ct")
        XCTAssertEqual(size("Potato Chips Multipack, 18 Ounce", "18 oz", "Variety Pack Chips", "potato-chips-18-ct"), "18 oz · 18 ct")
        XCTAssertEqual(size("Flour Tortillas 10 oz", "10 oz", "Tortillas", "flour-tortillas-10-ct"), "10 oz · 10 ct")
    }

    func testKitchenToolsAndFlavouredSnacksAreNotTheFood() {
        no("avocados", "Avocado Slicer Green")
        no("cheese", "Cheese Slicer")
        yes("avocado slicer", "Avocado Slicer Green")
        yes("avocados", "Medium Hass Avocado")
        no("sour cream", "World's Puffiest Sour Cream & Onion Corn Puffs", "Chips, Crackers & Crunchy Bites")
        yes("sour cream chips", "Lay's Sour Cream & Onion Potato Chips", "Potato Chips")
        yes("sour cream", "Daisy Sour Cream", "Sour Cream")
        no("salsa", "Casa Mamita Salsa Con Queso", "Shelf Stable Queso Dip")
        yes("salsa con queso", "Casa Mamita Salsa Con Queso", "Shelf Stable Queso Dip")
    }

    func testABigPackageAnotherStoreSellsAsCheaplyIsNotASizeTypedWrong() {
        let bottles = [("vons", "Barefoot Red Wine", 9.99), ("ralphs", "Bogle Red Wine", 10.99), ("gelsons", "Meiomi Red Wine", 14.99), ("pavilions", "Decoy Red Wine", 15.99), ("aldi", "Winking Owl Red Wine", 10.99)]
            .map { row($0.0, $0.1, "750 ml", $0.2, category: "Red Blend") }
        let box = row("kroger", "Franzia Sunset Blush, Pink Wine, 5L", "5 L", 9.99, category: "Rose")
        XCTAssertEqual(answer("wine", bottles + [box, row("fiesta", "Carlo Rossi Sweet Red Wine", "4 L", 10.99, category: "Red Blend")]).order.first, "kroger")
        XCTAssertNotEqual(answer("wine", bottles + [box]).order.first, "kroger")
        // Two stores' own 2 litre bottles vouch for each other; one catalogue entry at two stores does not.
        func can(_ store: String, _ name: String, _ size: String, _ price: Double) -> Product { row(store, name, size, price, category: "Other Soda") }
        let cans = ["a", "b", "c", "d", "e", "f"].enumerated().flatMap { i, s in [can(s, "Prebiotic Soda \(s)", "12 fl oz", 1.79 + Double(i) / 10), can(s, "Probiotic Soda \(s)", "12 fl oz", 1.89 + Double(i) / 10)] }
        let bigK = can("kroger", "Big K Orange Soda", "2 L", 1.09)
        let two = answer("soda", cans + [bigK, can("publix", "Publix Lemon Lime Soda", "2 L", 1.11)])
        XCTAssertEqual(two.stores["kroger"]?.product.price, 1.09)
        XCTAssertEqual(two.stores["publix"]?.product.price, 1.11)
        XCTAssertNil(answer("soda", cans + [bigK]).stores["kroger"])
        XCTAssertNil(answer("soda", cans + [bigK, can("ralphs", "Big K Orange Soda", "2 L", 1.09)]).stores["kroger"])
    }
}

/// The last check of the winter lists' fixes (29 Dec 2026): what a saved watch finds. A product's Track button saves its name
/// and its measure, for good. Port of test/qa-saved-watches-2026-12-29.test.js.
final class SavedWatchTests: XCTestCase {
    private func row(_ store: String, _ name: String, _ size: String, _ price: Double, _ category: String?, brand: String? = nil) -> Product {
        ProductFactory.make(ProductInput(storeId: store, id: UUID().uuidString, name: name, brand: brand, sizeText: size, price: price, category: category, priceBasis: .shelf))!
    }
    private func watch(_ query: String, _ dim: Dim?, _ rows: [Product], include: [String] = [], exclude: [String] = []) -> (dim: Dim?, stores: [String: Compare.Best]) {
        Compare.bestForWatch(query: query, results: Dictionary(grouping: rows, by: \.storeId), dim: dim, include: include, exclude: exclude)
    }
    private func score(_ q: String, _ name: String, _ category: String? = nil, _ brand: String? = nil) -> Double { Match.relevance(query: q, name: name, brand: brand, category: category) }
    private func yes(_ q: String, _ name: String, _ category: String? = nil, _ brand: String? = nil, line: UInt = #line) { XCTAssertGreaterThanOrEqual(score(q, name, category, brand), Match.relevant, "\(q) <- \(name)", line: line) }
    private func no(_ q: String, _ name: String, _ category: String? = nil, _ brand: String? = nil, line: UInt = #line) { XCTAssertLessThan(score(q, name, category, brand), Match.relevant, "\(q) <- \(name)", line: line) }
    private var chunky: Product { row("traderjoes", "Organic Thick & Chunky Salsa", "16 Oz", 3.49, "Salsa & Hot Sauce") }

    func testAWatchSavedInFluidOuncesIsStillFoundAtTheSamePricePerOunce() {
        for (p, perOunce) in [(chunky, 3.49 / 16), (row("traderjoes", "Salsa Autentica", "12 Oz", 2.49, "Salsa & Hot Sauce"), 2.49 / 12),
                              (row("traderjoes", "Cocktail Shrimp with Cocktail Sauce", "14 Oz", 13.99, "Appetizers"), 13.99 / 14),
                              (row("marianos", "Kroger® Medium Shrimp Small Tray with Cocktail Sauce", "11 oz", 5.99, "Prepared Shrimp"), 5.99 / 11)] {
            XCTAssertEqual(p.dim, .weight, p.name)
            XCTAssertTrue(Compare.bestPerStore(query: p.name, results: [p.storeId: [p]], dim: .volume).stores.isEmpty, p.name)
            let w = watch(p.name, .volume, [p])
            XCTAssertEqual(w.dim, .weight, p.name)
            XCTAssertEqual(w.stores[p.storeId]?.perBase ?? 0, perOunce, accuracy: 0.0001, p.name)
        }
    }

    func testAWatchKeepsToItsMeasureWhileAStoreAnswersIt() {
        let jar = row("samsclub", "Best Foods Real Mayonnaise", "64 fl oz", 12.43, "Mayonnaise")
        let cheaper = row("groceryoutlet", "Simplygo Regular Mayonnaise", "30 oz", 2.99, "Mayonnaise")
        XCTAssertEqual(Array(watch("mayonnaise", .volume, [jar, cheaper]).stores.keys), ["samsclub"])
        XCTAssertEqual(Array(watch("mayonnaise", .volume, [cheaper]).stores.keys), ["groceryoutlet"])
        XCTAssertTrue(watch("salsa", .volume, [chunky], exclude: ["organic"]).stores.isEmpty)
        XCTAssertTrue(watch("salsa", .volume, [chunky], include: ["mild"]).stores.isEmpty)
        XCTAssertFalse(watch("salsa", .volume, [chunky], include: ["organic"]).stores.isEmpty)
    }

    func testAWatchIsNeverMovedToACountNorAwayFromAWeightOrACount() {
        let machine = row("costco", "Ninja Creami XL, 11-in-1 Ice Cream Maker with 3 XL Tubs", "1 each", 212.99, "Other Kitchen Appliances")
        XCTAssertEqual(machine.dim, .count)
        XCTAssertTrue(watch("ice cream", .volume, [machine]).stores.isEmpty)
        let milk = row("jewel", "Lucerne Whole Milk", "1 gal", 3.49, "Plain Milk")
        XCTAssertTrue(watch("milk", .weight, [milk]).stores.isEmpty)
        XCTAssertTrue(watch("milk", .count, [milk]).stores.isEmpty)
        XCTAssertTrue(watch("salsa", .count, [chunky]).stores.isEmpty)
        XCTAssertEqual(watch("milk", nil, [milk]).dim, .volume)
    }

    /// Shown, not saved: turning a quart watch into pounds kept its target of $10, and said it had been hit (found in review).
    func testAWatchAnsweredInTheOtherMeasureIsShownPerOunceWithItsTarget() {
        func shown(_ unit: String?, _ target: Double?, _ dim: Dim?, is expected: DisplayUnit?, _ expectedTarget: Double?, line: UInt = #line) {
            let s = Compare.watchShown(unit: unit, target: target, dim: dim)
            XCTAssertEqual(s.unit, expected, line: line)
            XCTAssertEqual(s.target, expectedTarget, line: line)
        }
        shown("gal", 45, .weight, is: .oz, 45 / 128)
        shown("qt", 10, .weight, is: .oz, 10 / 32)
        shown("floz", 0.3, .weight, is: .oz, 0.3)
        shown("lb", 5, .volume, is: .floz, 5 / 16)
        // In its own measure, or with nothing found today, it is what the shopper saved.
        shown("gal", 45, .volume, is: .gal, 45)
        shown("gal", 45, nil, is: .gal, 45)
        // No unit yet: the first of the measure, as before. And no price per ounce says anything about a price per dozen.
        shown(nil, nil, .weight, is: .oz, nil)
        shown(nil, 2, nil, is: nil, 2)
        shown("dozen", 3, .weight, is: .oz, nil)
    }

    func testTheEditFormSavesAConvertedUnitAndTargetOnlyWhenTheyAreChanged() {
        let quart = Compare.WatchForm(unit: "qt", target: 10, answered: .weight, measure: .volume)
        XCTAssertEqual(quart.unit, .oz)
        XCTAssertEqual(quart.target, "0.3125")
        XCTAssertEqual(quart.choices, [.oz, .lb, .kg])
        XCTAssertTrue(quart.keepsSaved(unit: .oz, target: "0.3125"))
        XCTAssertFalse(quart.keepsSaved(unit: .lb, target: "0.3125"))
        XCTAssertFalse(quart.keepsSaved(unit: .oz, target: "0.25"))
        XCTAssertEqual(Compare.WatchForm(unit: "gal", target: 45, answered: .weight, measure: .volume).target, "0.3516")
        // In its own measure what is in the form is what is saved, touched or not.
        let own = Compare.WatchForm(unit: "qt", target: 10, answered: .volume, measure: .volume)
        XCTAssertEqual(own.unit, .qt)
        XCTAssertEqual(own.target, "10.0")
        XCTAssertEqual(own.choices, DisplayUnit.units(for: .volume))
        XCTAssertTrue(own.keepsSaved(unit: .qt, target: "10.0"))
        XCTAssertFalse(own.keepsSaved(unit: .qt, target: "12"))
        // Pounds chosen on such a day, and no answer since: the unit it opens with is always one of its choices.
        let pounds = Compare.WatchForm(unit: "lb", target: 3.2, answered: nil, measure: .volume)
        XCTAssertEqual(pounds.unit, .floz)
        XCTAssertEqual(pounds.target, "0.2")
    }

    func testTheEditFormSavesNoUnitNobodyChose() {
        // Tracked from a product and first answered by weight: a new name saved pounds for good, under a card in ounces.
        let first = Compare.WatchForm(unit: nil, target: nil, answered: .weight, measure: .volume)
        XCTAssertEqual(first.unit, .oz)
        XCTAssertTrue(first.keepsSaved(unit: .oz, target: ""))
        XCTAssertFalse(first.keepsSaved(unit: .lb, target: ""))
        XCTAssertFalse(first.keepsSaved(unit: .oz, target: "0.25"))
        // Not checked yet: the everyday unit of its measure is offered.
        XCTAssertEqual(Compare.WatchForm(unit: nil, target: nil, answered: nil, measure: .weight).unit, .lb)
        XCTAssertEqual(Compare.WatchForm(unit: nil, target: nil, answered: nil, measure: .volume).unit, .gal)
        XCTAssertEqual(Compare.WatchForm(unit: nil, target: nil, answered: nil, measure: nil).unit, .lb)
        XCTAssertEqual(Compare.WatchForm(unit: nil, target: nil, answered: nil, measure: nil).choices, DisplayUnit.allCases)
    }

    func testAProductAnswersToItsOwnFullName() {
        yes("Smoked Turkey Breast", "Smoked Turkey Breast", "Deli Turkey")
        yes("Peas and Carrots", "Peas and Carrots", "Frozen Mixed Vegetables")
        yes("Fresh Thyme Peas and Carrots", "Peas and Carrots", "Frozen Mixed Vegetables", "Fresh Thyme")
        // A watch imported from the website's list has the first 100 characters of the name; the phone saves all of it.
        let chowder = "Member’s Mark Shrimp & Corn Chowder Generous Amounts Of Tender Shrimp And Corn With Sweet Red Peppers And Diced Potatoes In A Creamy Tomato Broth With Sauteed Onions And Garlic Seasoned With A Cajun Spice Blend"
        yes(String(chowder.prefix(100)), chowder, "Prepared Soups", "Member’S Mark")
        yes(chowder, chowder, "Prepared Soups", "Member’S Mark")
        no("turkey breast", "Smoked Turkey Breast", "Deli Turkey")
        no("sweet potatoes", "Sweet Potatoes", "Canned Yams")
        no("pumpkin spice latte", "Pumpkin Spice Latte", "Candles", "Yankee Candle")
        yes("pumpkin spice latte candle", "Pumpkin Spice Latte Candle", "Candles", "Yankee Candle")
        XCTAssertEqual(Match.relevance(query: "Smoked Turkey Breast", name: "Smoked Turkey Breast", category: "Deli Turkey", exclude: ["smoked"]), 0)
        XCTAssertEqual(Match.relevance(query: "Smoked Turkey Breast", name: "Smoked Turkey Breast", category: "Deli Turkey", include: ["organic"]), 0)
        XCTAssertLessThan(Match.relevance(query: "Smoked Turkey Breast", name: "Smoked Turkey Breast", category: "Deli Turkey", rank: 9, total: 10),
                          Match.relevance(query: "Smoked Turkey Breast", name: "Smoked Turkey Breast", category: "Deli Turkey", rank: 0, total: 10))
    }

    func testJarsAndWhiteChocolateAskedForByName() {
        yes("cocktail onions", "Mezzetta Cocktail Onions", "Pickled Vegetables", "Mezzetta")
        yes("cocktail onions", "Sacla’ Italia Cocktail Onions", "Pickled Onion", "Sacla")
        yes("sour cocktail onions", "Rouses Premium Sour Cocktail Onions", "Pickled Onion", "Rouses")
        yes("sushi ginger", "The Ginger People Sushi Ginger", "Pickled Ginger", "The Ginger People")
        yes("gari ginger", "Wel-Pac Sushi Ginger, Gari", "Pickled Ginger", "Wel-Pac")
        yes("preserved cabbage", "Fan Sao Guang Kohlrabi Preserved Cabbage", "Pickled Vegetables", "Fan Sao Guang")
        no("onions", "Mezzetta Cocktail Onions", "Pickled Vegetables", "Mezzetta")
        no("ginger", "The Ginger People Sushi Ginger", "Pickled Ginger", "The Ginger People")
        no("cabbage", "Fan Sao Guang Kohlrabi Preserved Cabbage", "Pickled Vegetables", "Fan Sao Guang")
        yes("tomato and shrimp cocktail", "Camaronazo Tomato & Shrimp Cocktail, Original", "Vegetable Juice", "Camaronazo")
        no("shrimp cocktail", "Camaronazo Tomato & Shrimp Cocktail, Original", "Vegetable Juice", "Camaronazo")
        yes("white chocolate", "Ghirardelli Premium White Chocolate Baking Bar", "Baking Bars", "Ghirardelli")
        yes("white chocolate", "Baker’s White Chocolate Premium Baking Bar", "Baking Bars", "Baker’s")
        no("chocolate", "Ghirardelli Premium White Chocolate Baking Bar", "Baking Bars", "Ghirardelli")
    }

    /// Never stopped the phone; it stopped the website, whose tables answered to the word.
    func testTheWordConstructorIsAWordLikeAnyOther() {
        XCTAssertEqual(score("constructor", "Lucerne Whole Milk", "Plain Milk"), 0)
        XCTAssertLessThan(score("milk", "Wooden Constructor Set", "Building Toys"), Match.relevant)
    }
}
