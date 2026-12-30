import Foundation

/// Membership / loyalty preferences that change which price counts.
struct PricePrefs: Hashable {
    var prime: Bool = false
    var cardPrices: Bool = true
}

enum Compare {
    static func usesMember(_ p: Product, _ prefs: PricePrefs) -> Bool {
        guard p.memberPrice != nil else { return false }
        if (p.memberLabel ?? "").lowercased().contains("prime") { return prefs.prime }
        return prefs.cardPrices
    }

    static func effectivePrice(_ p: Product, _ prefs: PricePrefs) -> Double {
        usesMember(p, prefs) ? (p.memberPrice ?? p.price) : p.price
    }

    /// Per-base-unit price in `dim`, honoring membership preferences. `slug` marks a figure read from
    /// the listing's slug: badged "est.", but not a rough estimate (see `relation`).
    static func unitFor(_ p: Product, dim: Dim, prefs: PricePrefs) -> (perBase: Double, est: Bool, member: Bool, slug: Bool)? {
        guard let u = p.unitPrice(dim) else { return nil }
        if usesMember(p, prefs), let mu = p.memberUnit, dim == p.dim {
            return (mu, u.est, true, false)
        }
        // A figure read from the slug is the shelf price over the slug's size; the member price the row
        // shows scales it the same way. Mirrors unitFor in shared/compare.js.
        if u.slug == true, usesMember(p, prefs), let mp = p.memberPrice, p.price > 0 {
            return (u.perBase * (mp / p.price), u.est, true, true)
        }
        return (u.perBase, u.est, false, u.slug == true)
    }

    /// Dimension most relevant items can be compared in.
    ///
    /// The tally is of items, so one store with a long list can outvote the rest: C-Town's Hartford
    /// store returned 19 turkey breasts stated only as "each", which made "turkey breast" a
    /// comparison by count that priced two stores and left ALDI's $1.99/lb out (18 Nov 2026). When
    /// another dimension gives at least twice as many stores a unit price that is not an estimate,
    /// that dimension is the answer. Port of `dominantDim` in shared/compare.js.
    static func dominantDim(_ items: [Product]) -> Dim? {
        var counts: [Dim: Int] = [:]
        var stores: [Dim: Set<String>] = [:]
        for p in items {
            if let d = p.dim, let u = p.unitPrice(d), !u.est { counts[d, default: 0] += 2 }
            for d in p.dims {
                // A figure read from the slug prices a row in the answer's dimension; it does not
                // choose it (ProductFactory.otherDimFromSlug). Mirrors shared/compare.js.
                if p.unitPrice(d)?.slug == true { continue }
                counts[d, default: 0] += 1
                if let u = p.unitPrice(d), !u.est { stores[d, default: []].insert(p.storeId) }
            }
        }
        // Ties go weight, then volume, then count — the order shared/compare.js's stable sort
        // resolves them in. `Dictionary.max` picks among equal values in hash order, which Swift
        // seeds per process: a two-item butter search (a 16 oz pack and a "4 ct" box) came out by
        // weight on some launches and by count on others, and a different dimension is a different
        // answer.
        var best: (Dim, Int)? = nil
        for d in [Dim.weight, .volume, .count] {
            let c = counts[d, default: 0]
            if c > 0 && (best == nil || c > best!.1) { best = (d, c) }
        }
        guard let chosen = best?.0 else { return nil }
        // The same order breaks ties here, so the widest dimension is the first of the largest.
        var widest = Dim.weight
        for d in [Dim.volume, .count] where (stores[d]?.count ?? 0) > (stores[widest]?.count ?? 0) { widest = d }
        // At least three stores as well as twice as many: two stray rows at two stores (a wine and a
        // protein drink for "pumpkin pie") must not outvote one store's real products.
        let wide = stores[widest]?.count ?? 0
        return wide >= 3 && wide >= 2 * max(1, stores[chosen]?.count ?? 0) ? widest : chosen
    }

    static func suggestUnit(_ dim: Dim, items: [Product], query: String) -> DisplayUnit {
        if dim == .weight && items.contains(where: { $0.soldBy == .lb }) { return .lb }
        let sizes = items.filter { $0.dim == dim }.compactMap { $0.base }
        return Units.defaultDisplayUnit(dim, sizes: sizes, query: query)
    }

    struct Scored: Identifiable, Hashable {
        var product: Product
        var score: Double
        var id: String { product.key }
    }

    static func score(query: String, _ items: [Product], include: [String] = [], exclude: [String] = []) -> [Scored] {
        items.map { p in
            Scored(product: p, score: Match.relevance(query: query, name: p.name, brand: p.brand, category: p.category, rank: p.rank, total: p.total, include: include, exclude: exclude, dim: p.dim, base: p.base, soldBy: p.soldBy))
        }
    }

    struct Best: Hashable {
        var product: Product
        var perBase: Double
        var est: Bool
        var member: Bool
        var score: Double
        /// The figure was read from the listing's slug (`unitFor`): "est." without an estimate's spread.
        var slug = false
    }

    /// How far a unit price may sit from its peers before we refuse to treat it as comparable.
    ///
    /// High side: a case priced as one unit lands 5.7x-6.7x above its peers, so 5x. Low side, the
    /// one that WINS, has two signals (mirrors flagImplausible in shared/compare.js; the two must
    /// not diverge):
    ///   1. below 1/30 of the median: flagged whatever its provenance. It must sit that far out
    ///      because a real 37c/lb doorbuster in a "turkey" search with a $9.98/lb median is at 1/27.
    ///   2. below 1/8: flagged unless the retailer stated the basis of the price itself (sizeSource
    ///      "perLb" or "stated") or a DIFFERENT product with a stated basis sits within 1.5x of it.
    ///      Every far-too-cheap price seen came from a size we inferred; on the repaired four-ZIP
    ///      pool the cheapest correct item sits at 0.116 of its median (Tony's drumsticks, stated
    ///      3.43 lb), and the "12 ct, 15 oz" rolls at 0.054 and 0.101 are caught by this even with
    ///      the parse bug put back. Round 1's 1/30-only floor let them take the headline.
    static let implausibleHigh = 5.0
    static let implausibleLow = 30.0
    static let unconfirmedLow = 8.0
    static let corroborates = 1.5

    private static func medianOf(_ values: [Double]) -> Double? {
        let v = values.filter { $0.isFinite && $0 > 0 }.sorted()
        guard !v.isEmpty else { return nil }
        return v.count % 2 == 1 ? v[(v.count - 1) / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
    }

    /// The retailer stated this unit price's basis itself. A figure in the other dimension read from
    /// the slug is one we worked out, whatever the stated size. Mirrors statedUnit in shared/compare.js.
    private static func statedUnit(_ p: Product, _ dim: Dim? = nil) -> Bool {
        if let dim, p.unitPrice(dim)?.slug == true { return false }
        return p.sizeSource == "perLb" || p.sizeSource == "stated"
    }

    private static func plainName(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// Mark results whose unit price cannot be right given the others for the same query.
    ///
    /// Flags rather than hides: the item still appears, carrying the flag, so the UI can say the
    /// price looks wrong. Needs at least four comparable results, because with three you cannot
    /// tell an outlier from a genuinely cheap store.
    /// A case size on a single piece ("Avocado", 40 ct, $1.09; applesauce stated 288 oz at $2.76): at
    /// least `sizeOutlier` times the typical size AND at least `sizeOutlierCheap` times cheaper per
    /// unit. A real bulk buy is big but only 2-5x cheaper. Runs in every dimension. Port of
    /// flagSizeOutliers in shared/compare.js.
    static let sizeOutlier = 4.0
    static let sizeOutlierCheap = 6.0
    /// ...unless another store sells another product in as big a package at about the same price: one mistyped size does
    /// not repeat in two stores' feeds (Kroger's 5 L Franzia at $13.99, Dallas's best wine price, and ALDI's at $11.98 in
    /// Los Angeles beside El Super's 4 L Carlo Rossi). The same name or number at two stores is one catalogue entry.
    /// Poured things only: by weight this also cleared a 1 kg bag of animal crackers for "crackers". A pack we counted
    /// ourselves, of an ordinary can, is vouched for only by a stated price as low as its own, so that it never wins by
    /// this (ALDI's twelve cans of Summit at $3.25 were marked in Atlanta). Port of bigElsewhere.
    private static func bigElsewhere(_ p: Product, _ perBase: Double, _ items: [Product], _ sized: [(Int, Double)], dim: Dim, medSize: Double) -> Bool {
        guard dim == .volume else { return false }
        let stated = statedUnit(p), pack = packOfUsual(p, medSize)
        guard stated || pack else { return false }
        return sized.contains { oi, ob in
            let o = items[oi]
            guard o.storeId != p.storeId, o.implausible == nil, statedUnit(o), !sameEntry(o, p), let b = o.base,
                  ob <= perBase * corroborates, perBase <= ob * corroborates else { return false }
            return (stated && b >= sizeOutlier * medSize) || (pack && ob <= perBase)
        }
    }
    private static let catalogueIdRx = Rx("/products/(\\d+)")
    private static func catalogueId(_ p: Product) -> String? { (catalogueIdRx.match(p.url?.absoluteString ?? "")?[1]) ?? nil }
    private static func sameEntry(_ a: Product, _ b: Product) -> Bool {
        if plainName(a.name) == plainName(b.name) { return true }
        guard let x = catalogueId(a), let y = catalogueId(b) else { return false }
        return x == y
    }
    private static func packOfUsual(_ p: Product, _ medSize: Double) -> Bool {
        guard let n = Int((packOfRx.match(p.size)?[1] ?? nil) ?? ""), n > 1, let b = p.base, b / Double(n) <= corroborates * medSize else { return false }
        return Rx("(?<![\\d.])\(n)[\\s-]*(?:packs?|pk|cans|bottles)\\b").test(p.name)
    }
    static func flagSizeOutliers(_ items: inout [Product], priced: [(Int, Double)], dim: Dim) {
        let sized = priced.filter { items[$0.0].dim == dim && (items[$0.0].base ?? 0) > 0 }
        guard sized.count >= 4, let medSize = medianOf(sized.map { items[$0.0].base! }), medSize > 0,
              let medPrice = medianOf(priced.map(\.1)), medPrice > 0 else { return }
        for (idx, perBase) in sized where items[idx].implausible == nil {
            if items[idx].base! >= sizeOutlier * medSize && perBase * sizeOutlierCheap <= medPrice && !bigElsewhere(items[idx], perBase, items, sized, dim: dim, medSize: medSize) {
                items[idx].implausible = ImplausiblePrice(ratio: (perBase / medPrice * 10).rounded() / 10, median: medPrice, direction: "low", sizeOutlier: true)
            }
        }
    }

    /// A figure read from the URL slug (`ProductFactory.otherDimFromSlug`), judged against the figures the
    /// stores stated, in every dimension, count included: under `slugLow` of the cheapest stated one it
    /// is flagged. A misread slug is ten times out (a dropped decimal, a case count); every right slug
    /// figure that is a store's cheapest row in the cache is at 0.38 of the cheapest stated figure or more
    /// (Walmart's pie crusts), while a median is pulled up by premium rows (the review of the change,
    /// 20 Nov 2026). Needs three stated rows. Port of flagSlugFigures in shared/compare.js.
    static let slugLow = 4.0
    static func flagSlugFigures(_ items: inout [Product], priced: [(Int, Double)], dim: Dim) {
        func isSlug(_ i: Int) -> Bool { items[i].unitPrice(dim)?.slug == true }
        let slugged = priced.filter { isSlug($0.0) && items[$0.0].implausible == nil }
        guard !slugged.isEmpty else { return }
        let stated = priced.filter { !isSlug($0.0) }.map(\.1)
        guard stated.count >= 3, let cheapest = stated.min(), let med = medianOf(stated) else { return }
        for (idx, perBase) in slugged where perBase * slugLow < cheapest {
            items[idx].implausible = ImplausiblePrice(ratio: (perBase / med * 10).rounded() / 10, median: med, direction: "low", unconfirmed: true)
        }
    }

    /// A package price read as a price per pound: Key Food (Queens) lists "Urban Meadow Extra Sharp Cheddar
    /// Cheese" twice, 8 oz at $1.99 and "per lb" at $1.99; the second is the package again, and it halved the
    /// store's price per pound (the New Year's list, 29 Dec 2026). A row sold by the pound for which the store
    /// gives no estimated weight is flagged when the same store lists the same name at the same price in a
    /// package that states less than a pound. Port of flagPackagePerLb in shared/compare.js.
    static let packageMaxOz = 15.0
    static func flagPackagePerLb(_ items: inout [Product], dim: Dim, prefs: PricePrefs) {
        guard dim == .weight else { return }
        for i in items.indices {
            let p = items[i]
            if p.soldBy != .lb || p.implausible != nil || (p.estPkg ?? 0) > 0 || p.unitPrice(.count)?.est == true || placeholderPerLb(p, prefs) { continue }
            let price = effectivePrice(p, prefs), own = plainName(p.name)
            guard let pack = items.first(where: { o in
                o.storeId == p.storeId && o.soldBy != .lb && o.sizeConflict == nil && o.dim == .weight && (o.base ?? 0) > 0 && (o.base ?? 0) < packageMaxOz
                    && !placeholderPerLb(o, prefs) && abs(effectivePrice(o, prefs) - price) < 0.005 && plainName(o.name) == own
            }), let u = unitFor(pack, dim: dim, prefs: prefs) else { continue }
            items[i].implausible = ImplausiblePrice(ratio: (price / 16 / u.perBase * 10).rounded() / 10, median: u.perBase, direction: "low", packagePrice: true)
        }
    }

    /// A pack counted twice: Sprouts' "Momofuku Sweet & Spicy Noodles 4 Pack" (14.11 oz, $11.49, with the line
    /// "4 x 14.11 oz") was priced as 56 oz, and was its "noodles" in four metros at a quarter of its price (the
    /// Lunar New Year run, 29 Dec 2026). The store sells the "Single Packet" too: when one of the pack weighs N
    /// times a single of the same line at the same store, and the pack costs about what N of them do, the stated
    /// size was already all N. Packs of three or more; flagged, not re-priced. Port of flagPackTotals in
    /// shared/compare.js.
    private static let nameRunRx = Rx("[a-z0-9'&]+", caseInsensitive: false)
    private static let twoLettersRx = Rx("[a-z]{2}", caseInsensitive: false)
    private static let packNoiseRx = Rx("^(?:packs?|packets?|single|count|ct|oz)$", caseInsensitive: false)
    private static let packOfRx = Rx("^(\\d+) × ")
    static func packNameWords(_ name: String) -> [String] {
        var seen = Set<String>()
        return nameRunRx.matches(name.lowercased()).compactMap { $0[0] }
            .filter { twoLettersRx.test($0) && !packNoiseRx.test($0) }
            .map { $0.hasSuffix("s") ? String($0.dropLast()) : $0 }
            .filter { seen.insert($0).inserted }
    }
    static func samePackLine(_ a: String, _ b: String) -> Bool {
        let x = packNameWords(a), y = packNameWords(b)
        return !x.isEmpty && x.first == y.first && x.filter { y.contains($0) }.count >= 2
    }
    static func flagPackTotals(_ items: inout [Product], priced: [(Int, Double)], dim: Dim) {
        for (idx, perBase) in priced {
            let p = items[idx]
            guard p.implausible == nil, p.sizeSource == "derived", p.dim == dim, let base = p.base, base > 0,
                  let n = Int((packOfRx.match(p.size)?[1] ?? nil) ?? ""), n >= 3 else { continue }
            let single = base / Double(n) / Double(n)
            guard let twin = priced.first(where: { oi, _ in
                let o = items[oi]
                return oi != idx && o.storeId == p.storeId && !o.size.contains(" × ")
                    && abs((o.base ?? 0) - single) <= 0.02 * single && samePackLine(o.name, p.name)
                    && p.price >= 0.5 * Double(n) * o.price && p.price <= 1.1 * Double(n) * o.price
            }) else { continue }
            items[idx].implausible = ImplausiblePrice(ratio: (perBase / twin.1 * 10).rounded() / 10, median: twin.1, direction: "low", packTotal: true)
        }
    }

    /// A price per pound that is a placeholder, not a price: Smith's "Butterball Fresh Premium Young
    /// Turkey" at $0.10/lb was Albuquerque's best whole turkey, "90% less than the next-best store"
    /// (18 Nov 2026). Of 35,389 cached rows sold by the pound, the three at 10c or less are all wrong
    /// and the next (25c onions) is real. Port of PER_LB_PLACEHOLDER in shared/compare.js.
    static let perLbPlaceholder = 0.1
    /// The price is the one the comparison will use (a card price counts), and a package of a pound or
    /// more at a dime is the same thing said as "1 lb".
    static func placeholderPerLb(_ p: Product, _ prefs: PricePrefs = PricePrefs()) -> Bool {
        let price = effectivePrice(p, prefs)
        guard price > 0, price <= perLbPlaceholder + 1e-9 else { return false }
        return p.soldBy == .lb || (p.dim == .weight && (p.base ?? 0) >= 16)
    }

    @discardableResult
    static func flagImplausible(_ items: inout [Product], dim: Dim, prefs: PricePrefs = PricePrefs()) -> [Product] {
        // The count dimension counts PACKAGES, so its median mixes a 50-sheet box of foil with a
        // single roll and a 2-pack of heavy duty. Distance from that median says nothing about
        // whether a price is right: it flagged six correct per-sheet foil prices as "price looks
        // wrong". Telling a shopper a correct price looks wrong is the mirror image of showing a
        // wrong one.
        let priced = items.enumerated().compactMap { idx, p -> (Int, Double)? in
            guard !placeholderPerLb(p, prefs), let u = unitFor(p, dim: dim, prefs: prefs), u.perBase.isFinite, u.perBase > 0 else { return nil }
            return (idx, u.perBase)
        }
        // Placeholders are flagged whatever the dimension and however few rows there are, and are
        // kept out of the median the others are judged by.
        if items.contains(where: { placeholderPerLb($0, prefs) }) {
            let typical = medianOf(priced.map(\.1)) ?? 0
            for idx in items.indices where placeholderPerLb(items[idx], prefs) {
                let u = unitFor(items[idx], dim: dim, prefs: prefs)
                let ratio = typical > 0 && u != nil ? (u!.perBase / typical * 10).rounded() / 10 : 0
                items[idx].implausible = ImplausiblePrice(ratio: ratio, median: typical, direction: "low", placeholder: true)
            }
        }
        flagPackagePerLb(&items, dim: dim, prefs: prefs)
        flagSlugFigures(&items, priced: priced, dim: dim)
        flagPackTotals(&items, priced: priced, dim: dim)
        if dim == .count {
            flagSizeOutliers(&items, priced: priced, dim: dim)
            return items
        }
        guard priced.count >= 4, let med = medianOf(priced.map(\.1)), med > 0 else { return items }
        let snapshot = items
        for (idx, perBase) in priced {
            let ratio = perBase / med
            func flag(unconfirmed: Bool) {
                items[idx].implausible = ImplausiblePrice(
                    ratio: (ratio * 10).rounded() / 10,
                    median: med,
                    direction: ratio > 1 ? "high" : "low",
                    unconfirmed: unconfirmed ? true : nil,
                )
            }
            if ratio >= implausibleHigh || ratio <= 1 / implausibleLow {
                flag(unconfirmed: false)
            } else if ratio <= 1 / unconfirmedLow && !statedUnit(snapshot[idx], dim) {
                let me = snapshot[idx]
                let vouched = priced.contains { oi, ob in
                    oi != idx && statedUnit(snapshot[oi], dim) && plainName(snapshot[oi].name) != plainName(me.name) && ob <= perBase * corroborates
                }
                if !vouched { flag(unconfirmed: true) }
            }
        }
        flagSizeOutliers(&items, priced: priced, dim: dim)
        flagLoneBargains(&items, priced: priced, dim: dim, prefs: prefs)
        return items
    }

    /// A package price alone on BOTH shelves: far under everything else its own store sells for the
    /// search, and far under every other store's cheapest. Kroger's "Celery Sticks", stated "1 lb",
    /// was 29c in Detroit and 39c in Indianapolis where the same store's next celery is $2.99/lb and
    /// the next store's 95c; Save-A-Lot's "White Onion", stated "3 lb", was 43c in Columbus beside
    /// its own $2.19-$3.62 bags (22 Nov 2026): a piece's price on a catalogue weight, which the ratio
    /// flags cannot see. A store's cheapest unflagged row is unconfirmed when it is a package (not a
    /// price per pound, not an estimate), shows no markdown (sale flag, regular price above it, card
    /// price in use), is at most `loneOwn` of the cheapest of at least `loneOwnMin` other products of
    /// its own store, and at most `loneOthers` of the cheapest of at least `loneStoresMin` other
    /// stores. Weight and volume only. Port of `flagLoneBargains` in shared/compare.js.
    static let loneOwn = 0.3
    static let loneOthers = 0.6
    static let loneOwnMin = 4
    static let loneStoresMin = 3
    private static func markedDown(_ p: Product, _ prefs: PricePrefs) -> Bool {
        if p.onSale == true { return true }
        if let r = p.regularPrice, r > 0, r > effectivePrice(p, prefs) + 0.004 { return true }
        return usesMember(p, prefs)
    }
    static func flagLoneBargains(_ items: inout [Product], priced: [(Int, Double)], dim: Dim, prefs: PricePrefs) {
        guard dim != .count else { return }
        // The rows still eligible, by store, in the order they came (the first of equal prices wins).
        var order: [String] = []
        var byStore: [String: [(Int, Double)]] = [:]
        for (idx, perBase) in priced {
            let p = items[idx]
            guard p.implausible == nil, p.sizeConflict == nil, !p.storeId.isEmpty else { continue }
            if byStore[p.storeId] == nil { order.append(p.storeId); byStore[p.storeId] = [] }
            byStore[p.storeId]!.append((idx, perBase))
        }
        guard order.count >= loneStoresMin + 1 else { return }
        var cheapest: [String: (Int, Double)] = [:]
        for id in order {
            var c = byStore[id]![0]
            for x in byStore[id]!.dropFirst() where x.1 < c.1 { c = x }
            cheapest[id] = c
        }
        var lone: [(idx: Int, perBase: Double, typical: Double)] = []
        for id in order {
            let (ci, cb) = cheapest[id]!
            let c = items[ci]
            if c.soldBy == .lb || c.sizeSource == "perLb" || unitFor(c, dim: dim, prefs: prefs)?.est == true || markedDown(c, prefs) { continue }
            let own = byStore[id]!.filter { $0.0 != ci && plainName(items[$0.0].name) != plainName(c.name) }.map(\.1)
            guard own.count >= loneOwnMin, let ownMin = own.min(), cb <= loneOwn * ownMin else { continue }
            let others = order.filter { $0 != id }.map { cheapest[$0]!.1 }
            guard let othersMin = others.min(), cb <= loneOthers * othersMin, let typical = medianOf(own) else { continue }
            lone.append((ci, cb, typical))
        }
        for l in lone {
            items[l.idx].implausible = ImplausiblePrice(ratio: (l.perBase / l.typical * 10).rounded() / 10, median: l.typical, direction: "low", unconfirmed: true, lone: true)
        }
    }

    /// The one population plausibility is judged against, on every screen and both platforms:
    /// the items that score as real matches (`Match.relevant`), whatever the Show control says.
    /// The Show control widens or narrows the LIST; it must not move the median, or the same
    /// price is "wrong" in one view and fine in another. Returns the products with flags set, in
    /// the order given. Mirrors judgePlausibility in shared/compare.js.
    static func judgePlausibility(_ scored: [Scored], dim: Dim?, prefs: PricePrefs = PricePrefs()) -> [Scored] {
        guard let dim else { return scored }
        let idx = scored.indices.filter { scored[$0].score >= Match.relevant }
        var pool = idx.map { scored[$0].product }
        flagImplausible(&pool, dim: dim, prefs: prefs)
        var out = scored
        for (k, i) in idx.enumerated() { out[i].product.implausible = pool[k].implausible }
        return out
    }

    /// May this row be a store's answer (its bar, the headline, the trip planner's pick)?
    static func headlineEligible(_ p: Product, score: Double?, answerFloor: Double = Match.relevant) -> Bool {
        if p.implausible != nil || p.sizeConflict != nil { return false }
        if let score, score < answerFloor { return false }
        return true
    }

    /// Cheapest relevant product per store in `dim` (or the dominant dimension).
    static func bestPerStore(query: String, results: [String: [Product]], dim: Dim? = nil, include: [String] = [], exclude: [String] = [], prefs: PricePrefs = PricePrefs(), minScore: Double = Match.relevant, inStockOnly: Bool = false) -> (dim: Dim?, stores: [String: Best]) {
        var scored: [String: [Scored]] = [:]
        var all: [Product] = []
        var pool: [Product] = []
        for (storeId, items) in results {
            let every = score(query: query, items, include: include, exclude: exclude)
            // The plausibility pool is every real match, NOT the caller's minScore: a stricter
            // answer threshold must not move the median the flags are judged by.
            pool += every.filter { $0.score >= Match.relevant }.map(\.product)
            let s = every.filter { $0.score >= minScore && (!inStockOnly || !$0.product.isOutOfStock) }
            scored[storeId] = s
            all += s.map(\.product)
        }
        guard let d = dim ?? dominantDim(all) else { return (nil, [:]) }
        flagImplausible(&pool, dim: d, prefs: prefs)
        let flagged = Dictionary(pool.compactMap { p in p.implausible.map { (p.key, $0) } }, uniquingKeysWith: { a, _ in a })
        for (storeId, items) in scored {
            scored[storeId] = items.map { s in
                var s = s
                if let f = flagged[s.product.key] { s.product.implausible = f }
                return s
            }
        }
        var out: [String: Best] = [:]
        for (storeId, items) in scored {
            var best: Best?
            for s in items {
                // A price we cannot believe must not become a store's headline number, and neither
                // may a row whose own two numbers disagree about how much is in the package.
                guard headlineEligible(s.product, score: s.score, answerFloor: minScore) else { continue }
                guard let u = unitFor(s.product, dim: d, prefs: prefs) else { continue }
                if best == nil || u.perBase < best!.perBase - 1e-9 || (abs(u.perBase - best!.perBase) < 1e-9 && s.score > best!.score) {
                    best = Best(product: s.product, perBase: u.perBase, est: u.est, member: u.member, score: s.score, slug: u.slug)
                }
            }
            if let best { out[storeId] = best }
        }
        return (d, out)
    }

    /// Best price per store for a saved watch, in the measure it was saved with. Salsa, sour cream and trays of shrimp with
    /// their sauce were read as fluid ounces until 29 Dec 2026 and are ounces of weight now, so a watch saved before that would
    /// find nothing: when a volume watch has no store left, its weight is tried. The figure per ounce is the same, and so its
    /// trend and its target stay true. No other way round: trying every measure turned an "ice cream" watch into an ice cream
    /// machine, by the piece, on a day when one store answered. Port of `bestForWatch` in shared/compare.js.
    static func bestForWatch(query: String, results: [String: [Product]], dim: Dim?, include: [String] = [], exclude: [String] = [], prefs: PricePrefs = PricePrefs()) -> (dim: Dim?, stores: [String: Best]) {
        let best = bestPerStore(query: query, results: results, dim: dim, include: include, exclude: exclude, prefs: prefs)
        guard dim == .volume, best.stores.isEmpty else { return best }
        let byWeight = bestPerStore(query: query, results: results, dim: .weight, include: include, exclude: exclude, prefs: prefs)
        return byWeight.stores.isEmpty ? best : byWeight
    }

    /// The unit and target a watch is shown with. What the shopper saved is never changed: on a day the answer comes in the other
    /// measure (bestForWatch) both are shown per ounce, because a target of $45 a gallon is 35 cents an ounce, not $45 a pound.
    /// Port of shared/compare.js watchShown.
    static func watchShown(unit saved: String?, target: Double?, dim: Dim?) -> (unit: DisplayUnit?, target: Double?) {
        let own = saved.flatMap(DisplayUnit.init(rawValue:))
        if let own, dim == nil || own.dim == dim { return (own, target) }
        let unit = dim.flatMap { DisplayUnit.units(for: $0).first }
        guard let own else { return (unit, target) }
        return (unit, own.dim == .count || dim == .count ? nil : target.map { $0 / own.factor })
    }

    /// What the edit form of a watch opens with: the unit and target on its card, and the units to choose from. They are saved
    /// only if the shopper changes them, for the card may show them converted (watchShown) or in a unit nobody chose yet: a quart
    /// watch opened and saved on such a day became pounds with its target still $10, and said it had been hit.
    struct WatchForm {
        let unit: DisplayUnit
        let target: String
        /// Only units of what was measured: butter "per gal" multiplied a per-ounce price by 128 into the card and the alert. As they
        /// were when the form opened, for a check can end in the other measure while it is open.
        let choices: [DisplayUnit]

        /// `answered`: what the last check measured; `measure`: the watch's own, before there is one.
        init(unit saved: String?, target: Double?, answered: Dim?, measure: Dim?) {
            let own = saved.flatMap(DisplayUnit.init(rawValue:)), dim = answered ?? measure
            let shown = Compare.watchShown(unit: saved, target: target, dim: dim)
            let converted = own != nil && shown.unit != own
            let units = dim.map { DisplayUnit.units(for: $0) } ?? DisplayUnit.allCases
            choices = units
            self.target = shown.target.map { String(converted ? ($0 * 10000).rounded() / 10000 : $0) } ?? ""
            unit = (own == nil && answered == nil ? nil : shown.unit) ?? [DisplayUnit.lb, .gal, .ct].first(where: units.contains) ?? .lb
        }

        /// Whether pressing Save leaves the watch's unit and target as they are.
        func keepsSaved(unit: DisplayUnit, target: String) -> Bool { unit == self.unit && target == self.target }
    }

    /// Real matches sold by the pound that the headline's dimension cannot rank, one per store,
    /// cheapest pound first: Bashas' pumpkin at 44c/lb and El Super's at 33c/lb lost the per-each
    /// headline to a $2.19 small pumpkin (the third Halloween run). A per-lb pumpkin has no honest
    /// per-pumpkin price, so the card names these instead of inventing one. Port of `perLbAside` in
    /// shared/compare.js.
    struct PerLbAside: Hashable {
        var storeId: String
        var product: Product
        var perLb: Double
    }

    /// The card's line: "Sold by the lb, so not ranked per each: El Super $0.33/lb, Bashas' $0.44/lb.
    /// Listed below." Same words as perLbLine in public/js/views/compare.js.
    static func perLbLine(_ perLb: [PerLbAside], unitLabel: String, storeName: (String) -> String) -> String {
        let named = perLb.prefix(3).map { "\(storeName($0.storeId)) \(String(format: "$%.2f", $0.perLb))/lb" }.joined(separator: ", ")
        let more = perLb.count > 3 ? " and \(perLb.count - 3) more" : ""
        return "Sold by the lb, so not ranked per \(unitLabel): \(named)\(more). Listed below."
    }

    static func perLbAside(_ rows: [(product: Product, score: Double)], dim: Dim?, prefs: PricePrefs = PricePrefs(), answerFloor: Double = Match.relevant) -> [PerLbAside] {
        guard let d = dim, d != .weight else { return [] }
        var best: [String: PerLbAside] = [:]
        for (p, score) in rows {
            if p.soldBy != .lb || p.unitPrice(d) != nil || p.implausible != nil || !(score >= answerFloor) { continue }
            let perLb = effectivePrice(p, prefs)
            if !(perLb > 0) { continue }
            if best[p.storeId] == nil || perLb < best[p.storeId]!.perLb { best[p.storeId] = PerLbAside(storeId: p.storeId, product: p, perLb: perLb) }
        }
        return best.values.sorted { $0.perLb != $1.perLb ? $0.perLb < $1.perLb : $0.storeId < $1.storeId }
    }

    /// A store's cheapest item that the unit comparison had to leave out, when it is cheaper at the
    /// register than the item shown as that store's best, or when the store has no comparable item
    /// at all (`hasBest` false). Jewel's pound of Lucerne, stated "4 each" at $4.99, was dropped
    /// without a word and Jewel's "best" butter was $7.99; where a weight cannot be established the
    /// item must still be named ("Cheaper item not comparable per lb: ..."), never hidden. Judged on
    /// the package price only, and never against a price per pound. Port of `excludedCheaper` in
    /// shared/compare.js — the two must agree on which item and which reason.
    struct Excluded: Hashable {
        var product: Product
        /// "count", "sizeConflict", "noSize" or "otherDim".
        var reason: String
        var hasBest: Bool
    }

    static func excludedCheaper(query: String, results: [String: [Product]], dim: Dim?, stores: [String: Best], include: [String] = [], exclude: [String] = [], prefs: PricePrefs = PricePrefs(), minScore: Double = Match.relevant, inStockOnly: Bool = false) -> [String: Excluded] {
        guard let d = dim else { return [:] }
        var out: [String: Excluded] = [:]
        for (storeId, items) in results {
            var cheapest: Product?
            for s in score(query: query, items, include: include, exclude: exclude) {
                let p = s.product
                if s.score < minScore || (inStockOnly && p.isOutOfStock) || p.soldBy == .lb || p.implausible != nil { continue }
                if unitFor(p, dim: d, prefs: prefs) != nil { continue }
                let price = effectivePrice(p, prefs)
                guard price > 0 else { continue }
                if cheapest == nil || price < effectivePrice(cheapest!, prefs) - 1e-9 { cheapest = p }
            }
            guard let c = cheapest else { continue }
            let shown = stores[storeId]?.product
            if let shown {
                let register = shown.soldBy == .lb ? (shown.estPkg ?? 0) : effectivePrice(shown, prefs)
                guard register > 0, effectivePrice(c, prefs) < register - 0.004 else { continue }
            }
            let reason = c.sizeConflict != nil ? "sizeConflict" : c.dim == .count ? "count" : c.dim == nil ? "noSize" : "otherDim"
            out[storeId] = Excluded(product: c, reason: reason, hasBest: shown != nil)
        }
        return out
    }

    // MARK: price bases and the savings line

    /// How far a listed price can sit from the shelf price at the shopper's own store, by basis.
    /// 'online' measured in round 2 against the same chains' printed weekly ads, same week: Instacart
    /// ran 0-20% above the shelf (median 13%), so up to 25% above is allowed (below 0.20); round 1's
    /// 0.15 covered 21 of 24 pairs. Mirrors BASIS_SPREAD in shared/compare.js.
    static func basisSpread(_ b: PriceBasis) -> (below: Double, above: Double) {
        switch b {
        case .shelf: return (0, 0)
        case .online: return (0.2, 0)
        case .national: return (0.25, 0.25)
        }
    }
    static let estSpread = 0.3

    private static func basisWord(_ b: PriceBasis) -> String {
        switch b {
        case .shelf: return "shelf price"
        case .online: return "online price"
        case .national: return "chain-wide price"
        }
    }

    /// The line under the best price. Port of `savingsClaim` in shared/compare.js — the rules, and
    /// the sentence, must be identical on both platforms:
    ///   - never against a flagged price (implausible or sizeConflict), on either side -> nil;
    ///   - an exact saving only between two prices of the SAME basis, neither estimated, >= 1%;
    ///   - across bases (or with an estimate) no number: "ahead" if the winner is cheaper even
    ///     at the far edge of each basis's spread, otherwise "close" and no saving claimed;
    ///   - a figure read from a listing's slug is an estimate in name only: no number is quoted for
    ///     it, but it carries no estimate spread. Against a price of the same basis it is "ahead"
    ///     from 1%, as two stated prices would be "exact", and "close" under that.
    /// `text` carries three placeholders the UI fills: {amount} (diffPerBase in the display unit,
    /// via `Money.unit`), {unit} (the display unit's label), {store} (the runner-up's short name).
    struct SavingsClaim: Hashable {
        var kind: String
        var storeId: String
        var basis: PriceBasis
        var pct: Int?
        var diffPerBase: Double?
        var text: String
    }

    /// `rough` is a typical-weight estimate. A figure read from a listing's slug is badged "est." too,
    /// but it is the listing's own size (right, or far out and flagged by `flagSlugFigures`), never
    /// 30% out, so it carries no estimate spread: given one, Woodman's 7.93¢/oz pie crusts were
    /// "about the same" as ALDI's 13.3¢ (Chicago, 22 Nov 2026). Mirrors claimSide's `rough`.
    private static func spread(_ b: PriceBasis, rough: Bool) -> (below: Double, above: Double) {
        let s = basisSpread(b)
        return (max(s.below, rough ? estSpread : 0), max(s.above, rough ? estSpread : 0))
    }

    /// How the dearer of two prices relates to the cheaper: "exact", "ahead", "close", or nil when
    /// `b` is not dearer. One rule for the savings line and for `standings`. Port of `relation` in
    /// shared/compare.js.
    private static func relation(_ a: Double, _ aBasis: PriceBasis, _ aEst: Bool, _ b: Double, _ bBasis: PriceBasis, _ bEst: Bool, aSlug: Bool = false, bSlug: Bool = false) -> String? {
        guard a > 0, b > a else { return nil }
        let aRough = aEst && !aSlug, bRough = bEst && !bSlug
        if aBasis == bBasis && !aRough && !bRough {
            let pct = Int(((1 - a / b) * 100).rounded())
            if !aEst && !bEst { return pct >= 1 ? "exact" : nil }
            // A slug figure on either side: the same comparison, said without a number.
            return pct >= 1 ? "ahead" : "close"
        }
        return a * (1 + spread(aBasis, rough: aRough).above) < b * (1 - spread(bBasis, rough: bRough).below) ? "ahead" : "close"
    }

    private static func bothWord(_ b: PriceBasis) -> String? {
        switch b {
        case .shelf: return nil
        case .online: return "both online prices"
        case .national: return "both chain-wide prices"
        }
    }

    static func savingsClaim(best: Product, perBase a: Double, est aEst: Bool, slug aSlug: Bool = false, runnerUp: Product, perBase b: Double, est bEst: Bool, slug bSlug: Bool = false) -> SavingsClaim? {
        if best.implausible != nil || best.sizeConflict != nil || runnerUp.implausible != nil || runnerUp.sizeConflict != nil { return nil }
        guard let rel = relation(a, best.priceBasis, aEst, b, runnerUp.priceBasis, bEst, aSlug: aSlug, bSlug: bSlug) else { return nil }
        let qualifier = bEst ? "estimated price" : basisWord(runnerUp.priceBasis)
        if rel == "exact" {
            let pct = Int(((1 - a / b) * 100).rounded())
            // Two online (or chain-wide) listings compare exactly as listings, and the sentence says so.
            let asListed = bothWord(runnerUp.priceBasis).map { " (\($0))" } ?? ""
            return SavingsClaim(kind: "exact", storeId: runnerUp.storeId, basis: runnerUp.priceBasis, pct: pct, diffPerBase: b - a, text: "{amount}/{unit} (\(pct)%) less than the next-best store, {store}\(asListed)")
        }
        if rel == "ahead" {
            return SavingsClaim(kind: "ahead", storeId: runnerUp.storeId, basis: runnerUp.priceBasis, text: "Less than the next-best store, {store} (\(qualifier))")
        }
        return SavingsClaim(kind: "close", storeId: runnerUp.storeId, basis: runnerUp.priceBasis, text: "About the same as {store} (\(qualifier)), so no saving is claimed")
    }

    /// Where every store stands against the listed winner once each price is allowed its basis's
    /// spread. An Instacart price within the Instacart markup of a shelf price is 'close', never
    /// 'dearer': the chart must not present such a store as beaten. Same rule as the savings line.
    /// Port of `standings` in shared/compare.js; cheapest listed first.
    struct Standing: Hashable {
        var storeId: String
        var perBase: Double
        var basis: PriceBasis
        var est: Bool
        var low: Double
        var high: Double
        /// "best", "close" or "dearer".
        var verdict: String
        /// The figure was read from the listing's slug: `est` without an estimate's spread.
        var slug = false
    }

    /// Equal unit prices: shelf before online before chain-wide, exact before estimated. Mirrors
    /// `tieBreak` in shared/compare.js (Mariano's Instacart carrots were named over the identical
    /// price on Woodman's shelf because "marianos" < "woodmans").
    static func basisRank(_ b: PriceBasis) -> Int { b == .shelf ? 0 : b == .online ? 1 : 2 }

    /// A watch's stores, best first: cheaper unit price; at the same price the shelf price before
    /// an online or chain-wide one and an exact figure before an estimate (`tieBreak`); then the
    /// store id, so the answer never depends on the order the stores answered in. A whole-turkey
    /// watch in Chicago (13 Nov 2026) headlined Mariano's Instacart 99¢/lb over ALDI's 99¢ shelf
    /// price. Mirrors `byWatchPrice` in shared/compare.js.
    static func watchOrder(_ rows: [(id: String, perBase: Double, basis: PriceBasis, est: Bool)]) -> [String] {
        rows.sorted { a, b in
            if a.perBase != b.perBase { return a.perBase < b.perBase }
            if let t = tieBreak(a.basis, a.est, b.basis, b.est) { return t }
            return a.id < b.id
        }.map(\.id)
    }
    static func tieBreak(_ a: PriceBasis, _ aEst: Bool, _ b: PriceBasis, _ bEst: Bool) -> Bool? {
        if basisRank(a) != basisRank(b) { return basisRank(a) < basisRank(b) }
        if aEst != bEst { return !aEst }
        return nil
    }

    /// True when a store's price is within the price-basis margin of the winner's: the savings line
    /// could not call it dearer, so no chart may draw it as beaten. `standings`' rule, for callers
    /// that hold rows rather than `Best` entries.
    static func isClose(winner a: Double, _ aBasis: PriceBasis, _ aEst: Bool, to b: Double, _ bBasis: PriceBasis, _ bEst: Bool, winnerSlug: Bool = false, slug: Bool = false) -> Bool {
        let rel = relation(a, aBasis, aEst, b, bBasis, bEst, aSlug: winnerSlug, bSlug: slug)
        return !(rel == "exact" || rel == "ahead")
    }

    /// Which row "≈ same" is measured against: the cheapest, unless that is a chain-wide listing and
    /// a local price exists, then the cheapest local one (a national price's +/-25% made nearly every
    /// store "≈ same"). `bases` must be cheapest first. Mirrors closeAnchor in shared/compare.js.
    static func closeAnchor(_ bases: [PriceBasis]) -> Int {
        guard let first = bases.first, first == .national else { return 0 }
        return bases.firstIndex { $0 != .national } ?? 0
    }

    static func standings(_ stores: [String: Best]) -> [Standing] {
        var rows: [Standing] = stores.compactMap { id, b in
            guard b.perBase > 0 else { return nil }
            let sp = spread(b.product.priceBasis, rough: b.est && !b.slug)
            return Standing(storeId: id, perBase: b.perBase, basis: b.product.priceBasis, est: b.est, low: b.perBase * (1 - sp.below), high: b.perBase * (1 + sp.above), verdict: "dearer", slug: b.slug)
        }
        rows.sort { $0.perBase != $1.perBase ? $0.perBase < $1.perBase : tieBreak($0.basis, $0.est, $1.basis, $1.est) ?? ($0.storeId < $1.storeId) }
        guard !rows.isEmpty else { return rows }
        rows[0].verdict = "best"
        let ai = closeAnchor(rows.map(\.basis))
        let w = rows[ai]
        for i in rows.indices.dropFirst() {
            if i == ai { rows[i].verdict = "close"; continue }
            let rel = relation(w.perBase, w.basis, w.est, rows[i].perBase, rows[i].basis, rows[i].est, aSlug: w.slug, bSlug: rows[i].slug)
            rows[i].verdict = rel == "exact" || rel == "ahead" ? "dearer" : "close"
        }
        return rows
    }

    // MARK: trip planner amounts

    /// Amount (in base units) to cost a list item. Port of `referenceAmount` in shared/compare.js:
    /// the shopper's own size when it states one — a plain "oz" against liquid matches is fluid
    /// ounces ("chicken broth 32 oz" is a quart, not Costco's 192 fl oz case) — otherwise the
    /// matches' median package, a size some store actually sells (a fixed ladder of amounts was
    /// measured and rejected: it moved 83 of 226 costed amounts to sizes no store sells). The UI
    /// prints the amount beside every cost (`CostedAmount`). `unused` is a size the shopper wrote
    /// that cannot be used in this dimension, so the UI can say so instead of pricing another amount.
    static func referenceAmount(text: String, items: [Product], dim: Dim) -> (base: Double, fromText: Bool) {
        let r = referenceAmountDetail(text: text, items: items, dim: dim)
        return (r.base, r.fromText)
    }

    static func referenceAmountDetail(text: String, items: [Product], dim: Dim) -> (base: Double, fromText: Bool, unused: String?) {
        let s = Units.parseSize(text)
        if let s, let b = s.base, !s.perWeight {
            if s.dim == dim { return (b, true, nil) }
            if dim == .volume && s.dim == .weight && ["oz", "ounce", "ounces", "onz"].contains(s.unit) { return (b, true, nil) }
        }
        let unused: String? = {
            guard let s, s.base != nil, !s.perWeight else { return nil }
            return Units.format(s)
        }()
        let fixed = items.filter { $0.dim == dim }.compactMap { $0.base }.sorted()
        if dim == .weight && items.contains(where: { $0.dim == .weight && $0.soldBy == .lb }) {
            return (fixed.isEmpty ? 16 : fixed[fixed.count / 2], false, unused)
        }
        if fixed.isEmpty { return (dim == .count ? 1 : 16, false, unused) }
        return (fixed[fixed.count / 2], false, unused)
    }

    private static let sizeWordsRx = Rx("\\b\\d+(?:\\.\\d+)?\\s*(?:x\\s*\\d+(?:\\.\\d+)?\\s*)?(?:fl\\.?\\s*oz|oz|lbs?|pounds?|gal(?:lons?)?|qt|quarts?|ct|count|pk|pack|dozen|doz|l|ml|g|kg)\\b\\.?")

    /// "milk 1 gal" -> "milk"
    static func searchText(_ text: String) -> String {
        let cleaned = sizeWordsRx.replace(text, with: " ").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? text : cleaned
    }
}

// MARK: - Money & unit formatting

enum Money {
    /// A promo badge's text, shortened only where that cannot change a price: one that names a price
    /// is never cut ("Mix & match 5 for $1…"), any other at a word boundary. Mirrors shortPromo in
    /// public/js/format.js.
    static func shortPromo(_ text: String, max: Int = 22) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.count <= max || t.contains("$") || t.contains("¢") || t.range(of: "\\d\\s*(for|/)", options: [.regularExpression, .caseInsensitive]) != nil { return t }
        let cut = String(t.prefix(max - 1))
        let body = cut.lastIndex(of: " ").map { i in cut.distance(from: cut.startIndex, to: i) > max / 2 ? String(cut[..<i]) : cut } ?? cut
        return body.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:&–-")) + "…"
    }

    /// "$2.49", or "89¢" under a dollar
    static func short(_ n: Double?) -> String {
        guard let n, n.isFinite else { return "—" }
        if n > 0 && n < 1 { return "\(Int((n * 100).rounded()))¢" }
        return String(format: "$%.2f", n)
    }

    /// Always dollars and cents
    static func full(_ n: Double?) -> String {
        guard let n, n.isFinite else { return "—" }
        return String(format: "$%.2f", n)
    }

    /// "$5" or "$2.50"
    static func plain(_ n: Double) -> String {
        n == n.rounded() ? "$\(Int(n))" : String(format: "$%.2f", n)
    }

    /// Unit price text in a display unit: "$2.49", "3.1¢"
    static func unit(_ perBase: Double?, _ du: DisplayUnit) -> String {
        guard let perBase, perBase.isFinite else { return "—" }
        let v = perBase * du.factor
        if v >= 100 { return String(format: "$%.0f", v) }
        // Dollars from $1.00 only: at 0.995, 99.5¢ printed "$0.99" (mirrors public/js/format.js).
        if v >= 0.9995 { return String(format: "$%.2f", v) }
        if v >= 0.1 {
            let c = (v * 1000).rounded() / 10
            return c == c.rounded() ? "\(Int(c))¢" : String(format: "%.1f¢", c)
        }
        return String(format: "%.2f¢", v * 100)
    }
}
