import Foundation

enum Artwork: String, CaseIterable, Identifiable {
    case oil, filter, tire, brake, battery, wiper, coolant, transmission, sparkplug, inspection, insurance, wash, aircon, tools
    var id: Self { self }
    var label: String { L.t("art." + rawValue) }

    private static let words: [(Artwork, [String])] = [
        (.transmission, ["transmission", "gearbox", "atf", "cvt", "変速", "ミッション", "變速", "变速", "ギヤオイル", "差速", "differential"]),
        (.brake, ["brake", "刹车", "煞車", "制动", "制動", "ブレーキ", "パッド"]),
        (.filter, ["filter", "滤", "濾", "フィルタ", "エレメント"]),
        (.tire, ["tire", "tyre", "alignment", "轮胎", "輪胎", "胎压", "胎壓", "胎纹", "胎紋", "タイヤ", "ホイール"]),
        (.sparkplug, ["spark plug", "sparkplug", "火花塞", "火星塞", "プラグ"]),
        (.battery, ["battery", "12v", "电瓶", "電瓶", "蓄电池", "蓄電池", "バッテリー"]),
        (.wiper, ["wiper", "washer fluid", "雨刷", "雨刮", "ワイパー", "ウォッシャー"]),
        (.coolant, ["coolant", "antifreeze", "冷却", "防冻", "防凍", "クーラント"]),
        (.inspection, ["inspection", "emission", "年检", "年檢", "车检", "車檢", "車検", "点検", "驗車", "验车"]),
        (.insurance, ["insurance", "保險", "保险", "保険"]),
        (.wash, ["wash", "wax", "detailing", "洗车", "洗車", "打蜡", "打蠟", "ワックス", "コーティング"]),
        (.aircon, ["air conditioning", "a/c", "aircon", "空调", "空調", "エアコン"]),
        (.oil, ["oil", "機油", "机油", "オイル", "エンジン油"])
    ]

    static func resolve(title: String, preset: String?, manual: String?) -> Artwork {
        if let manual, let image = Artwork(rawValue: manual) { return image }
        if let preset, let match = Preset.all.first(where: { $0.id == preset }) { return match.art }
        let text = title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        return words.first { $0.1.contains { text.localizedCaseInsensitiveContains($0) } }?.0 ?? .tools
    }
}

struct Preset: Identifiable {
    let id: String
    let art: Artwork
    let km: Double?
    let months: Int?
    let common: Bool

    init(_ id: String, _ art: Artwork, _ km: Double?, _ months: Int?, _ common: Bool = false) {
        self.id = id
        self.art = art
        self.km = km
        self.months = months
        self.common = common
    }

    var label: String { L.t("preset." + id) }
    func task(on date: Date, km: Double) -> ServiceTask {
        ServiceTask(title: "", preset: id, periodKM: self.km, months: months, lastDate: date, lastKM: km)
    }
    static func available(for region: Region) -> [Preset] {
        region == .japan ? all.filter { $0.id != "inspection" && $0.id != "emissions" } : Array(all.prefix(30))
    }
    static let all = [
        Preset("oil", .oil, 5_000, 6, true),
        Preset("oilFilter", .filter, 10_000, 12, true),
        Preset("rotate", .tire, 10_000, 12, true),
        Preset("brakePads", .brake, 40_000, 36, true),
        Preset("battery", .battery, nil, 36, true),
        Preset("wiper", .wiper, nil, 12, true),
        Preset("coolant", .coolant, 60_000, 36, true),
        Preset("airFilter", .filter, 20_000, 12),
        Preset("cabinFilter", .filter, 15_000, 12),
        Preset("fuelFilter", .filter, 40_000, 36),
        Preset("tires", .tire, 50_000, 60),
        Preset("pressure", .tire, nil, 1),
        Preset("tread", .tire, 10_000, 6),
        Preset("alignment", .tire, 20_000, 12),
        Preset("brakeFluid", .brake, nil, 24),
        Preset("rotors", .brake, 80_000, 60),
        Preset("transmission", .transmission, 60_000, 48),
        Preset("differential", .transmission, 60_000, 48),
        Preset("sparkplug", .sparkplug, 60_000, 48),
        Preset("inspection", .inspection, nil, 12),
        Preset("insurance", .insurance, nil, 12),
        Preset("wash", .wash, nil, 1),
        Preset("wax", .wash, nil, 6),
        Preset("aircon", .aircon, nil, 12),
        Preset("throttle", .tools, 40_000, 36),
        Preset("belt", .tools, 90_000, 60),
        Preset("washer", .wiper, nil, 3),
        Preset("emissions", .inspection, nil, 24),
        Preset("lights", .tools, nil, 6),
        Preset("steering", .tools, 50_000, 36),
        Preset("shaken", .inspection, nil, 24, true),
        Preset("japan12", .inspection, nil, 12, true)
    ]
}
