import Foundation
import Darwin

enum Market: String, Codable, CaseIterable {
    case cn = "A股", hk = "港股", us = "美股", index = "指数"
}
struct Instrument: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let market: Market
    init(_ id: String, _ name: String, _ market: Market) {
        self.id = id
        self.name = name
        self.market = market
    }
    static let catalog = [
        Instrument("000001.SS", "上证指数", .index), Instrument("^HSI", "恒生指数", .index),
        Instrument("^IXIC", "纳斯达克综合指数", .index), Instrument("399001.SZ", "深证成指", .index),
        Instrument("^GSPC", "标普500指数", .index), Instrument("600519.SS", "贵州茅台", .cn),
        Instrument("000001.SZ", "平安银行", .cn), Instrument("0700.HK", "腾讯控股", .hk),
        Instrument("AAPL", "苹果", .us), Instrument("NVDA", "英伟达", .us)
    ]
    static func local(_ text: String, _ market: Market) -> [Instrument] {
        catalog.filter { $0.market == market && (text.isEmpty || $0.name.contains(text) || $0.id.localizedCaseInsensitiveContains(text)) }
    }
}
enum LineStyle: String, Codable, CaseIterable { case line = "折线", smooth = "圆滑", hidden = "隐藏" }
struct Sample: Codable {
    let x: Double   // Fraction of the exchange session, including lunch.
    let value: Double
}
struct Reading: Codable {
    let time: Date
    let current, previous, low, high: Double
    let samples: [Sample]
    var change: Double { current - previous }
    var percent: Double { change / previous * 100 }
    var changeText: String { change.signedDegrees + "  " + percent.signed + "%" }
    var position: Double { high == low ? 0.5 : min(1, max(0, (current - low) / (high - low))) }
    var sky: String { change > 0 ? "晴" : change < 0 ? "雨" : "阴" }
    var icon: String { change > 0 ? "sun.max" : change < 0 ? "cloud.rain" : "cloud" }
    var summary: String {
        let scale = abs(percent) < 1 ? "小幅" : "明显"
        return change == 0 ? "云层平稳，气温与昨日相同。" :
            change > 0 ? "阳光渐暖，气温" + scale + "回升。" : "细雨微凉，气温" + scale + "下降。"
    }
    var rangeNote: String { high == low ? "今日温度稳定。" : high == current ? "当前为今日最高。" : "距今日最高还差 " + (high-current).degrees + "。" }
    func feeling(_ cost: Double) -> String {
        cost == current ? "与实况相同。" : "比实况" + (cost < current ? "低 " : "高 ") + abs(cost-current).degrees + "。"
    }
    var stamp: String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(time) ? "HH:mm" : "M/d HH:mm"
        return f.string(from: time)
    }
    func graph() -> (points: [Sample], zero: Double) {
        let values = samples.map(\.value) + [previous, current]
        let bottom = values.min()!, top = values.max()!
        func y(_ v: Double) -> Double { top == bottom ? 0.5 : 0.91 - 0.82 * (v-bottom)/(top-bottom) }
        return (samples.map { Sample(x: $0.x, value: y($0.value)) }, y(previous))
    }
}
extension Double {
    var fixed: String { String(format: "%.2f", self) }
    var signed: String { (self > 0 ? "+" : "") + fixed }
    var priceText: String {
        formatted(.number.locale(Locale(identifier:"en_US_POSIX")).grouping(.never).precision(.fractionLength(2...6)))
    }
    var degrees: String { priceText + "°" }
    var signedDegrees: String { (self > 0 ? "+" : "") + degrees }
    var amount: String { formatted(.number.precision(.fractionLength(0...6))) }
}
struct Place: Codable, Identifiable {
    var id = UUID()
    let source: Instrument
    var alias: String
    var cost: Double?
    var count: Double?
    var reading: Reading?
    var failed = false
    var issue: String?
    var attempted: Date?
    var lastSuccess: Date?
    var refreshStamp: String {
        guard let lastSuccess else { return "—:—:—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from:lastSuccess)
    }
    var label: String { (reading?.stamp ?? "—") + (failed ? " · 未更新" + (issue.map { " " + $0 } ?? "") : reading == nil ? " 点按更新" : "") }
    func needsUpdate(_ now: Date = Date()) -> Bool { now.timeIntervalSince(attempted ?? .distantPast) >= 60 }
    mutating func accept(_ result: Reading?, started: Date) {
        guard started >= attempted ?? .distantPast else { return }
        attempted = started
        issue = nil
        guard let result, result.time >= reading?.time ?? .distantPast else { failed = true; return }
        lastSuccess = Date()
        reading = result
        failed = false
    }
}
struct Library: Codable {
    var items: [Place] = []
    var widgetSelections: [String: UUID]?
    var style = LineStyle.line
    var small, medium: UUID?
    static func firstRun() -> Library {
        Library(items: zip(Instrument.catalog, ["山茶","远山","白露"]).map { Place(source: $0, alias: $1) })
    }
    func item(_ id: UUID?) -> Place? { items.first { $0.id == id } }
    func pick(medium wide: Bool, override: UUID?) -> Place? {
        if let override { return item(override) ?? items.first }
        return item(wide ? medium : small) ?? items.first
    }
    func widgetPick(key: String, override: UUID?) -> Place? {
        item(widgetSelections?[key]) ?? pick(medium:true, override:override)
    }
    mutating func advanceWidget(key: String, fallback: UUID?, direction: Int) -> UUID? {
        guard !items.isEmpty else { return nil }
        let current = widgetPick(key:key, override:fallback)
        let index = items.firstIndex { $0.id == current?.id } ?? 0
        let next = (index + direction + items.count) % items.count
        var choices = widgetSelections ?? [:]
        choices[key] = items[next].id
        widgetSelections = choices
        return items[next].id
    }
    mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        if small == id { small = nil }
        if medium == id { medium = nil }
    }
    mutating func merge(_ id: UUID, _ value: Reading?, _ start: Date) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].accept(value, started: start)
    }
}
enum SkyError: Error { case storage, unavailable }
struct Archive {
    let directory: URL?
    static var shared: Archive {
        let group = Bundle.main.object(forInfoDictionaryKey: "SkyGroup") as? String
        return Archive(directory: group.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) })
    }
    // Both processes lock a separate stable inode across the read/modify/atomic rename.
    func transaction(initial: Bool = false, _ edit: (inout Library) -> Void) throws -> Library {
        guard let directory else { throw SkyError.storage }
        let fd = open(directory.appendingPathComponent("archive.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw SkyError.storage }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw SkyError.storage }
        defer { flock(fd, LOCK_UN) }
        let url = directory.appendingPathComponent("weather.json")
        let old = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
        if old == nil && !initial { return Library() }
        var state = try old.map { try JSONDecoder().decode(Library.self, from: $0) } ?? Library.firstRun()
        edit(&state)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(state)
        if old != data {
            try data.write(to: url, options: .atomic)
            var target = url
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try? target.setResourceValues(flags)
        }
        return state
    }
    func read() throws -> Library { try transaction { _ in } }
}
