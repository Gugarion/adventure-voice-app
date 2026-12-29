import Foundation
import XCTest
#if canImport(AdventureCore)
@testable import AdventureCore
#endif

/// The curated universes that ship inside the app, written here as their source. The packed files in
/// AdventureVoice/Resources are made from this source: run the tests with CURATED_WRITE=1 to write them again,
/// and the normal run checks that each shipped file still matches its source and opens cleanly.
/// Everything here is original: no names, places or creatures from anyone else's universe.
final class CuratedUniverseTests: XCTestCase {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("AdventureVoice/Resources")

    func testShippedCuratedUniversesMatchTheirSource() throws {
        for source in [Myrrhavel.self] as [CuratedSource.Type] {
            let data = try source.pack()
            let url = Self.resources.appendingPathComponent(source.fileName)
            if ProcessInfo.processInfo.environment["CURATED_WRITE"] != nil {
                try data.write(to: url, options: .atomic)
            }
            guard let shipped = try? Data(contentsOf: url) else { throw XCTSkip("The app's resources aren't next to the tests here.") }
            XCTAssertTrue(try Self.sameContent(shipped, data), "\(source.fileName) is out of date: run the tests with CURATED_WRITE=1")

            let opened = try UniverseLibrary.open(shipped)
            XCTAssertEqual(opened.manifest.license, .curated)
            XCTAssertTrue(opened.manifest.fanSources.isEmpty, "a curated universe never borrows another universe")
            // Text files only: picture bytes read as text hold "d&d" by chance.
            let all = opened.files.filter { !$0.key.hasPrefix("art/") }.values
                .map { String(decoding: $0, as: UTF8.self) }.joined().lowercased()
            for word in ["d&d", "dungeons", "forgotten realms", "tolkien", "middle-earth", "warcraft", "skyrim", "tamriel", "dragonborn", "golarion"] {
                XCTAssertFalse(all.contains(word), "\(source.fileName) mentions \(word)")
            }
        }
    }

    /// Same files with the same meaning. JSON is compared parsed, and the manifest without its hashes, because
    /// the file is written on Linux and checked on a Mac, whose JSON spacing or escaping may differ.
    static func sameContent(_ a: Data, _ b: Data) throws -> Bool {
        let left = try ZipStore.read(a), right = try ZipStore.read(b)
        guard Set(left.keys) == Set(right.keys) else { return false }
        let id = try UniverseLibrary.open(a).manifest.id
        for (path, raw) in left {
            guard var other = right[path] else { return false }
            var one = raw
            if path == UniversePackage.sealedPath {
                one = UniversePackage.unseal(one, id: id); other = UniversePackage.unseal(other, id: id)
            }
            if path.hasSuffix(".json") || path == UniversePackage.sealedPath {
                func normal(_ d: Data) throws -> Data {
                    var object = try JSONSerialization.jsonObject(with: d)
                    if path == UniversePackage.manifestPath, var dict = object as? [String: Any] {
                        dict["files"] = nil
                        object = dict
                    }
                    return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
                }
                if try normal(one) != normal(other) { return false }
            } else if one != other { return false }
        }
        return true
    }

    func testTheKingdomInstallsAndSeedsAStoryWithVariedPeoples() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("curated-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = StoryStore(root: folder.appendingPathComponent("Stories"))
        let installed = try UniverseLibrary.install(try UniverseLibrary.open(try Myrrhavel.pack()), store: store, curated: true)
        let story = store.createStory(title: "First tale", bible: "", universe: installed.universe)
        let guide = store.visualGuide(for: story)
        let kinds = guide.entries.filter { $0.kind == KindRules.kind }
        XCTAssertGreaterThanOrEqual(kinds.count, 8)
        for k in kinds {
            XCTAssertFalse(k.card?.mustShow.isEmpty ?? true, "\(k.name) needs traits every member shows")
            XCTAssertFalse(k.card?.varies.isEmpty ?? true, "\(k.name) needs traits members differ in")
        }
        // The picture library reached the story: a line-up for each non-human kind, Highmoor's sheet and views, and
        // every file they name is in the story's art folder.
        for k in kinds where k.key != "humans" {
            XCTAssertNotNil(PlateRules.usable(.lineup, of: k), "\(k.name) needs its line-up")
        }
        let highmoor = try XCTUnwrap(guide.entries.first { $0.key == "highmoor" })
        XCTAssertEqual(PlateRules.views(of: highmoor).map(\.label), Myrrhavel.views.map(\.1))
        XCTAssertNotNil(PlateRules.viewDigest(guide.entries))
        XCTAssertNotNil(guide.entries.first { $0.key == "highmoor-stone" }.flatMap { PlateRules.usable(.architecture, of: $0) })
        for file in PlateRules.files(guide.entries).union([Myrrhavel.placeSheet]) {
            XCTAssertTrue(FileManager.default.fileExists(atPath: store.artDir(story).appendingPathComponent(file).path), file)
        }
        // The DM's secrets came along sealed and reached the story, never the open part.
        XCTAssertNotNil(store.world(for: story).entries.first { !($0.secret ?? "").isEmpty })
        XCTAssertTrue(store.universeBible(installed.universe).contains("Universe Vault"))
    }
}

protocol CuratedSource {
    static var fileName: String { get }
    static func pack() throws -> Data
}

/// A made-up kingdom of many peoples: sailing ships and airships, light magic, peoples of the air, the water
/// and the deep earth, and old prejudices between them.
enum Myrrhavel: CuratedSource {
    static let fileName = "Myrrhavel.atworld"
    static let id = UUID(uuidString: "6F1E3C2A-9B7D-4E51-A8C0-2D4F6B8E1A37")!

    static func pack() throws -> Data {
        var m = UniverseManifest(title: "Myrrhavel, Kingdom of Many Peoples")
        m.id = id
        m.version = 3      // 2: the picture library (plates) and the medium-only style; 3: looks as one line per fact
        m.blurb = "A river-and-sky kingdom where orcs, elves, lizard folk, dragon folk and peoples of the air, the deep water and the underground live under one uneasy crown. Ships on the water, airships above, light magic, and old grudges everywhere."
        m.license = .curated
        m.secrets = .sealed
        m.tone = .init(violence: 2, dark: 2, romance: 1, horror: 1)
        m.pictureGroups = [.kinds, .designs, .places]
        m.madeWith = "curated"
        m.created = Date(timeIntervalSince1970: 1_796_774_400)     // fixed, so the packed file is the same every time
        let (open, sealed) = world()
        return try UniverseLibrary.pack(m, world: open, sealed: sealed, guide: guide(), bible: bible, sealedBible: bible + vault, art: try art())
    }

    // MARK: Pictures

    /// The picture library painted for this universe on the PC (Qwen Image Edit 2511, picture-foundation step 3 and
    /// 4.7), kept in tools/curated-art/Myrrhavel: a line-up per non-human kind, how Highmoor's buildings are made,
    /// Highmoor's place sheet and two views of it. Figure plates PNG, the rest JPEG.
    static let artFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tools/curated-art/Myrrhavel")
    static let kept = Date(timeIntervalSince1970: 1_797_552_000)    // 2026-12-18, fixed like `created`
    static let lineups = ["orcs": "pl-0c1a0001", "elves": "pl-0c1a0002", "saurin": "pl-0c1a0003", "wyrmkin": "pl-0c1a0004",
                          "zephyri": "pl-0c1a0005", "merrow": "pl-0c1a0006", "gloamkin": "pl-0c1a0007"]
    static let buildings = "pl-0c1a0008"
    static let placeSheet = "highmoor-sheet.jpg"
    static let views = [("pl-0c1a0009", "from the lake shore below the cliffs"), ("pl-0c1a000a", "from high above the city")]

    static func plate(_ role: Plate.Role, _ id: String, look: String, label: String? = nil) -> Plate {
        Plate(id: id, role: role, file: PlateRules.fileName(role, id: id), lookHash: PlateRules.lookHash(look),
              label: label, engine: PlateRules.pcEngine, kept: kept)
    }

    /// The guide with its pictures on.
    static func plated(_ guide: VisualGuide) -> VisualGuide {
        var g = guide
        for i in g.entries.indices {
            let e = g.entries[i]
            if let id = lineups[e.key] { g.entries[i].plates = [plate(.lineup, id, look: e.look)] }
            if e.key == "highmoor-stone" { g.entries[i].plates = [plate(.architecture, buildings, look: e.look)] }
            if e.key == "highmoor" {
                g.entries[i].referenceImage = placeSheet
                g.entries[i].sheet = true
                g.entries[i].plates = views.map { plate(.view, $0.0, look: e.look, label: $0.1) }
            }
        }
        return g
    }

    /// Every picture the guide names, read from the art folder.
    static func art() throws -> [String: Data] {
        let names = guide().entries.flatMap { [$0.referenceImage].compactMap { $0 } + ($0.plates ?? []).map(\.file) }
        return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: artFolder.appendingPathComponent($0))) })
    }

    // MARK: World

    static func world() -> (World, [WorldEntry]) {
        func e(_ id: String, _ kind: WorldEntry.Kind, _ name: String, _ known: String, links: [WorldLink] = [], aliases: [String] = []) -> WorldEntry {
            WorldEntry(id: id, kind: kind, name: name, aliases: aliases, known: known, common: true, links: links, source: .keeper)
        }
        let open: [WorldEntry] = [
            e("myrrhavel", .realm, "Myrrhavel", "A kingdom of rivers, marsh, mountains and floating isles, held together by the Crown Accord: eight peoples, one crown, and a council where each people has a seat.",
              links: [WorldLink(rel: .flies, to: "royal-sigil")]),
            e("crown-accord", .custom, "The Crown Accord", "The old treaty that made eight peoples one kingdom. Each people keeps its own laws at home and sends an envoy to the Accord Council in Highmoor. Many on every side think they gave up too much."),
            e("lightcraft", .custom, "Lightcraft", "The only magic anyone knows: shaping light drawn from sun, moon or flame into glow, warmth, illusions and slow healing. It tires the caster like hard labour, and fails in true darkness. Nobody can make fire, raise the dead or read minds."),
            e("queen-ysolde", .ruler, "Queen Ysolde Thane", "Human, in her fifties, sharp and tired. She has kept the Accord alive for twenty years by bargaining with everyone.",
              links: [WorldLink(rel: .rules, to: "myrrhavel"), WorldLink(rel: .memberOf, to: "house-thane")]),
            e("prince-corvin", .person, "Prince Corvin Thane", "The queen's son and heir, charming and restless, popular with the young nobles of Highmoor.",
              links: [WorldLink(rel: .memberOf, to: "house-thane")]),
            e("house-thane", .house, "House Thane", "The royal house, human, seated at Highmoor for three hundred years.",
              links: [WorldLink(rel: .flies, to: "royal-sigil"), WorldLink(rel: .seatOf, to: "highmoor")]),
            e("clan-varrowgrim", .house, "Clan Varrowgrim", "The greatest of the orc clans of the Ironsteppe, horse-breeders and smiths, proud and quick to feel slighted.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .flies, to: "varrowgrim-sigil"), WorldLink(rel: .locatedIn, to: "ironsteppe")]),
            e("house-sylvaine", .house, "House Sylvaine", "The elven house of the Silverwood, long-lived and slow to forgive. They remember when the kingdom had no crown.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .flies, to: "sylvaine-sigil"), WorldLink(rel: .locatedIn, to: "silverwood")]),
            e("reth-tidecouncil", .faction, "The Reth Tidecouncil", "The elders of the saurin lizard folk, who rule the saltmarsh by long debate and always want the vote recounted.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .locatedIn, to: "reth")]),
            e("ember-thrones", .house, "The Ember Thrones", "The three wyrmkin dynasties of the Cinderpeaks, who share one throne in turns and argue about whose turn it is.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .flies, to: "ember-sigil"), WorldLink(rel: .locatedIn, to: "cinderpeaks")]),
            e("windguild", .faction, "The Windguild", "The zephyri's guild of flyers, couriers and sky-pilots. Every airship in the kingdom hires a zephyri navigator.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .locatedIn, to: "skyreach")]),
            e("deepcourt", .house, "The Deepcourt", "The merrow's court beneath the Glasswater, ruled by a tide-queen whom land folk never see.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .locatedIn, to: "sunken-court")]),
            e("lamplight-delves", .faction, "The Lamplight Delves", "The gloamkin's mining guilds of the Underdeep, who sell gems and smoked glass to the surface and buy sunlight-grown food.",
              links: [WorldLink(rel: .swornTo, to: "queen-ysolde"), WorldLink(rel: .locatedIn, to: "underdeep")]),
            e("accord-wardens", .faction, "The Accord Wardens", "Peacekeepers drawn from every people, sworn to the Accord itself rather than to any lord.",
              links: [WorldLink(rel: .wears, to: "warden-tabard")]),
            e("pure-crown", .faction, "The Pure Crown League", "Humans who say the Accord gave the kingdom away to other peoples and want a human crown for humans. Loud in Highmoor's taverns, quiet in daylight.",
              links: [WorldLink(rel: .flies, to: "league-emblem")]),
            e("highmoor", .settlement, "Highmoor", "The capital: a tiered city on cliffs above the Glasswater, with river docks below and sky-docks for airships on its towers.",
              links: [WorldLink(rel: .locatedIn, to: "myrrhavel"), WorldLink(rel: .builtInStyle, to: "highmoor-stone")]),
            e("glasswater", .land, "The Glasswater", "A vast clear lake and the river that drains it, the kingdom's main road for galleys and barges.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("ironsteppe", .land, "The Ironsteppe", "Windy grassland over iron hills, home of the orc clans.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("silverwood", .land, "The Silverwood", "An ancient forest of pale-barked trees, home of the elves.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("reth", .land, "The Saltmarsh of Reth", "Endless reeds, tidal channels and stilt-towns, home of the saurin.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("cinderpeaks", .land, "The Cinderpeaks", "Volcanic mountains with warm black-stone halls, home of the wyrmkin.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("skyreach", .land, "The Skyreach Isles", "Floating islands of rock and root drifting above the eastern clouds, home of the zephyri, who rarely touch the ground.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("sunken-court", .settlement, "The Sunken Court", "The merrow city of coral and drowned stone at the bottom of the Glasswater.", links: [WorldLink(rel: .locatedIn, to: "glasswater")]),
            e("underdeep", .land, "The Underdeep", "Caverns and lamp-lit galleries far under the Ironsteppe, home of the gloamkin.", links: [WorldLink(rel: .partOf, to: "myrrhavel")]),
            e("royal-sigil", .design, "The royal sigil", "A silver crown above three wavy lines, on deep blue."),
            e("varrowgrim-sigil", .design, "The Varrowgrim horsehead", "A black horse's head with an iron ring in its mouth, on rust red."),
            e("sylvaine-sigil", .design, "The Sylvaine leaf", "A single pale leaf with silver veins, on forest green."),
            e("ember-sigil", .design, "The ember triad", "Three flames joined at the base, on black."),
            e("league-emblem", .design, "The League crown", "A plain white crown on red, without the three waves of the royal sigil."),
            e("warden-tabard", .design, "Warden's tabard", "A grey tabard with an eight-pointed star whose points are eight different colours, one for each people."),
            e("highmoor-stone", .design, "Highmoor stonework", "Pale limestone towers with blue slate roofs and bronze sky-dock cranes."),
        ]
        var secretLeague = e("pure-crown", .faction, "The Pure Crown League", open.first { $0.id == "pure-crown" }!.known,
                             links: [WorldLink(rel: .flies, to: "league-emblem")])
        secretLeague.secret = "Its coin comes secretly from one of the Ember Thrones' dynasties, who want the humans and the Accord to tear each other apart."
        var secretCorvin = open.first { $0.id == "prince-corvin" }!
        secretCorvin.secret = "He meets League leaders in secret, believing he can use them and then discard them. He can't."
        var hidden = WorldEntry(id: "sun-crystal", kind: .item, name: "The sun-crystal", known: "",
                                secret: "The gloamkin have found a crystal that stores daylight. Whoever controls it could free the Underdeep from buying food, or blind a city.",
                                common: false, source: .keeper)
        hidden.links = [WorldLink(rel: .locatedIn, to: "underdeep")]
        return (World(entries: open), [secretLeague, secretCorvin, hidden])
    }

    // MARK: Looks

    static func kind(_ key: String, _ name: String, _ look: String, mustShow: [String], varies: [String: String],
                     lifespan: String, speech: String, rules: [String: String] = [:]) -> VisualEntry {
        var v = VisualEntry(key: key, kind: KindRules.kind, name: name, look: look)
        var card = KindCard(source: "Original", mustShow: mustShow, varies: varies)
        card.lifespan = lifespan
        card.speech = speech
        card.rules = rules
        v.card = card
        return v
    }

    static func design(_ key: String, _ name: String, _ look: String, form: SharedDesignRules.Form) -> VisualEntry {
        var v = VisualEntry(key: key, kind: SharedDesignRules.kind, name: name, look: look)
        v.form = form.rawValue
        return v
    }

    static func guide() -> VisualGuide {
        var queen = VisualEntry(key: "queen-ysolde", kind: "character", name: "Queen Ysolde Thane",
                                traits: [
                                    .init(key: "age", text: "in her fifties"), .init(key: "gender", text: "human woman"), .init(key: "build", text: "lean"),
                                    .init(key: "skin", text: "olive skin"), .init(key: "eyes", text: "deep-set dark eyes"),
                                    .init(key: "hair", text: "grey-streaked black hair in a braided crown"),
                                    .init(key: "clothing", text: "deep blue gown with silver embroidery")])
        queen.species = "humans"
        queen.shares = [SharedUse(key: "royal-sigil", on: "a brooch at her collar")]
        var envoy = VisualEntry(key: "warchief-druka", kind: "character", name: "Warchief Druka Varrowgrim",
                                traits: [
                                    .init(key: "gender", text: "orc woman"), .init(key: "build", text: "broad"), .init(key: "skin", text: "olive-green skin"),
                                    .init(key: "face", text: "scarred lip"), .init(key: "hair", text: "shaved head with one thick black braid"),
                                    .init(key: "marks", text: "long lower tusks capped in iron"),
                                    .init(key: "clothing", text: "rust-red leather and iron scale armour")])
        envoy.species = "orcs"
        envoy.shares = [SharedUse(key: "varrowgrim-sigil", on: "her belt buckle")]
        var skyship = VisualEntry(key: "skyship", kind: "vehicle", name: "Accord skyship",
                                  look: "a wooden sailing ship with a deep hull lifted by three long gas-filled envelopes of patched canvas, wide fin-like sails, brass propellers at the stern, rope ladders hanging below")
        skyship.shares = [SharedUse(key: "royal-sigil", on: "its main sail")]
        let galley = VisualEntry(key: "river-galley", kind: "vehicle", name: "Glasswater galley",
                                 look: "a long low river galley with two rows of oars, a single square sail, painted eyes on the prow, awnings over the deck")
        // Medium and technique only (record step 3): light, colour lists and subjects in a style bled into sheets.
        return plated(VisualGuide(style: "Richly painted fantasy illustration in oils, with visible brushwork",
                                  entries: [
            kind("humans", "Humans", "people of every build and colouring, in practical wool and linen, with river-trade jewellery",
                 mustShow: ["an ordinary human face and body"],
                 varies: ["skin": "pale to deep brown", "hair": "black, brown, red, blond or grey, any length", "build": "slight to heavy"],
                 lifespan: "about 80 years", speech: "ordinary human voices"),
            kind("orcs", "Orcs", "tall heavily muscled people with tusks and strong brows",
                 mustShow: ["grey-green to olive skin", "lower tusks", "heavy brow ridge", "6 to 7 feet tall"],
                 varies: ["tusks": "short stubs to long curved tusks, some capped in metal", "hair": "black or dark brown, braided, shaved or topknotted", "skin": "grey-green, olive or moss"],
                 lifespan: "about 70 years", speech: "deep, gravelly voices"),
            kind("elves", "Elves", "tall slender people with long pointed ears and faintly glowing eyes",
                 mustShow: ["long pointed ears", "faintly luminous eyes", "tall and slender"],
                 varies: ["hair": "silver, black, copper or pale gold, usually very long", "skin": "pale, golden or deep brown", "eyes": "green, violet, amber or grey glow"],
                 lifespan: "about 600 years", speech: "soft, measured voices"),
            kind("saurin", "Saurin", "lizard folk with scaled skin, long tails and frilled crests",
                 mustShow: ["scaled skin", "long tail", "frilled head crest", "slit-pupil reptile eyes", "clawed hands"],
                 varies: ["scales": "moss green, ochre, slate blue or rust", "crest": "plain, striped or spotted, in a brighter colour than the scales", "size": "child-sized to taller than a human"],
                 lifespan: "about 60 years", speech: "dry, hissing voices with clicks",
                 rules: ["water": "swim well and hold their breath for a long time", "cold": "sluggish in cold weather"]),
            kind("wyrmkin", "Wyrmkin", "dragon folk with horned draconic heads, scales and small folded wings",
                 mustShow: ["draconic head with horns", "scaled skin", "small folded wings too weak to fly", "a faint ember glow in the throat"],
                 varies: ["scales": "bronze, obsidian, crimson or verdigris", "horns": "swept back, curled or branching", "build": "lean to massive"],
                 lifespan: "about 300 years", speech: "rumbling voices with a crackle like embers",
                 rules: ["heat": "never burned by ordinary fire or heat", "flight": "cannot fly"]),
            kind("zephyri", "Zephyri", "light, feathered people with great wings who live in the air",
                 mustShow: ["large feathered wings from the shoulders", "light hollow-boned frame", "feathered crest instead of hair"],
                 varies: ["feathers": "gull white, storm grey, sunset banded or raven black", "crest": "short, swept or long plumes", "eyes": "gold, black or pale blue"],
                 lifespan: "about 50 years", speech: "high, quick, bird-like voices",
                 rules: ["air": "live in the air and on the Skyreach Isles, and grow sick after a day on the ground", "flight": "strong fliers who tire in still air"]),
            kind("merrow", "Merrow", "water folk with fish tails below the waist and gills at the neck",
                 mustShow: ["fish tail from the waist down", "gill slits on the neck", "webbed fingers", "fin-shaped ears"],
                 varies: ["tail": "pearl, kelp green, deep blue or coral", "hair": "long kelp-like strands in green, black or white", "skin": "pale blue, sea green or silver-grey"],
                 lifespan: "about 150 years", speech: "liquid, echoing voices",
                 rules: ["water": "must stay wet: on land only in water barrels, canals or rain", "deep": "see in dark water"]),
            kind("gloamkin", "Gloamkin", "small stocky underground people with huge dark eyes and glowing freckles",
                 mustShow: ["about four feet tall and stocky", "huge dark eyes", "pale grey skin", "faintly glowing freckles"],
                 varies: ["freckles": "blue, green or violet glow", "hair": "white, ash or none", "goggles": "smoked-glass goggles of any design above ground"],
                 lifespan: "about 120 years", speech: "quiet, husky voices",
                 rules: ["sun": "sunlight blinds them, so they wear smoked-glass goggles above ground", "dark": "see well in darkness"]),
            queen, envoy, skyship, galley,
            design("royal-sigil", "The royal sigil", "a silver crown above three wavy lines on deep blue", form: .emblem),
            design("varrowgrim-sigil", "The Varrowgrim horsehead", "a black horse's head with an iron ring in its mouth on rust red", form: .emblem),
            design("sylvaine-sigil", "The Sylvaine leaf", "a single pale leaf with silver veins on forest green", form: .emblem),
            design("ember-sigil", "The ember triad", "three flames joined at the base on black", form: .emblem),
            design("league-emblem", "The League crown", "a plain white crown on red", form: .emblem),
            design("warden-tabard", "Warden's tabard", "a grey tabard bearing an eight-pointed star whose points are eight different colours", form: .clothing),
            design("highmoor-stone", "Highmoor stonework", "pale limestone towers with blue slate roofs and bronze cranes on the towers", form: .building),
            VisualEntry(key: "highmoor", kind: "place", name: "Highmoor", look: "a tiered city of pale stone on cliffs above a vast clear lake, river docks crowded with galleys below, airships moored to towers above"),
            VisualEntry(key: "skyreach", kind: "place", name: "The Skyreach Isles", look: "floating islands of rock with roots hanging beneath, drifting among clouds, rope bridges and nest-like towers"),
            VisualEntry(key: "sunken-court", kind: "place", name: "The Sunken Court", look: "an underwater city of coral and drowned stone arches, shafts of green light from far above"),
            VisualEntry(key: "underdeep", kind: "place", name: "The Underdeep", look: "vast caverns with galleries carved into the walls, lit by hanging lamps and glowing crystals"),
        ]))
    }

    // MARK: Bible

    static let bible = """
    # Myrrhavel, Kingdom of Many Peoples

    ## Premise and tone
    Epic fantasy adventure with politics. Eight peoples share one kingdom under the Crown Accord, and almost nobody is happy with the deal. Prejudice between peoples, ambition, loyalty and ordinary human conflict drive the stories. Ships on the Glasswater, airships above, light magic, and wonder around every bend. Violence is real but not gory.

    ## World rules
    - Technology: sailing ships, river galleys and gas-lifted airships with zephyri navigators; crossbows, steel and clockwork, no gunpowder.
    - Magic: only Lightcraft (light, warmth, illusions, slow healing; tiring; fails in true darkness).
    - The Accord Council meets in Highmoor; each people keeps its own laws at home.
    - Peoples who can't live everywhere: the zephyri sicken after a day on the ground, the merrow must stay wet, the gloamkin are blinded by sunlight.

    ## Peoples and their grudges
    - Humans are the most numerous and hold the crown; many think that makes them the kingdom's owners.
    - Orcs feel the Accord treats them as hired muscle.
    - Elves remember the kingdom before the crown and call humans "the hurried ones".
    - Saurin and merrow quarrel over the marsh channels where river meets lake.
    - Wyrmkin are rich in metal and fire-forged goods and believe they should rule.
    - Zephyri carry every message and know every secret, and everyone resents needing them.
    - Gloamkin are mocked as goggled moles and trusted by nobody, though their gems pay for half the crown's debts.
    """

    static let vault = """


    ## Universe Vault
    - One of the Ember Thrones' three dynasties secretly funds the Pure Crown League, hoping humans and the Accord will tear each other apart so the wyrmkin can step in.
    - Prince Corvin meets League leaders in secret, thinking he can use them. They intend to use him.
    - The gloamkin have found a sun-crystal that stores daylight. It could free the Underdeep or blind a city. Several powers will want it once they learn of it.
    - The Accord has a forgotten clause: if the crown dies without an heir sworn by all eight envoys, the kingdom dissolves into eight.
    """
}
