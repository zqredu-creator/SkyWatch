import Foundation

@main struct Checks {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store = Archive(directory:dir)
        let empty = try store.read()
        precondition(empty.items.isEmpty)
        var lib = try store.transaction(initial:true) { _ in }
        let ids = lib.items.map(\.id)
        precondition(lib.items.map(\.source.id) == ["000001.SS","^HSI","^IXIC"])
        precondition(lib.items.allSatisfy { $0.reading == nil && $0.cost == nil && $0.count == nil })
        let key1 = "instance-1", key2 = "instance-2"
        precondition(lib.advanceWidget(key:key1,fallback:ids[0],direction:1) == ids[1])
        precondition(lib.widgetPick(key:key2,override:ids[2])?.id == ids[2])
        precondition(lib.advanceWidget(key:key1,fallback:ids[0],direction:-1) == ids[0])
        precondition(lib.widgetPick(key:key2,override:ids[2])?.id == ids[2])
        var summaries = lib.items.filter { $0.id != ids[0] }
        precondition(summaries.count == 2 && !summaries.contains { $0.id == ids[0] })
        summaries = Array(summaries.prefix(5))
        precondition(summaries.count <= 5)
        lib.small = ids[2]
        lib.medium = ids[1]
        precondition(lib.pick(medium:false,override:nil)?.id == ids[2])
        precondition(lib.pick(medium:true,override:nil)?.id == ids[1])
        precondition(lib.pick(medium:false,override:ids[1])?.id == ids[1])
        lib.remove(ids[2])
        precondition(lib.small == nil && lib.pick(medium:true,override:ids[2])?.id == ids[0])
        lib.items.reverse()
        precondition(lib.pick(medium:false,override:nil)?.id == ids[1])
        print("✓ 初始化、默认、覆盖、删除与排序")
        let fixture = """
        {"chart":{"result":[{"meta":{"symbol":"TEST","regularMarketTime":1500,"regularMarketPrice":102,
        "regularMarketDayLow":98,"regularMarketDayHigh":106,"previousClose":100,"chartPreviousClose":93,
        "currentTradingPeriod":{"regular":{"start":1000,"end":2000}}},
        "timestamp":[800,1000,1100,1200,1800],"indicators":{"quote":[{"close":[77,98,null,101,115]}]}}]}}
        """
        func parse(_ s:String) throws -> Reading { try Yahoo.parse(Data(s.utf8),symbol:"TEST") }
        let r = try parse(fixture)
        precondition(r.position == 0.5 && r.percent == 2 && r.change == 2 && r.sky == "晴")
        precondition(r.samples.map(\.x) == [0,0.2,0.5] && r.samples.last?.value == 102)
        precondition(abs(r.graph().zero-0.5) < 0.00001)
        precondition((try? parse("{}")) == nil)
        precondition((try? parse(fixture.replacingOccurrences(of:"100,",with:"0,"))) == nil)
        let late = try parse(fixture.replacingOccurrences(of:"1500",with:"5600"))
        let nextDay = try parse(fixture.replacingOccurrences(of:"1500",with:"90000"))
        precondition(late.samples.last?.x == 1 && nextDay.samples.isEmpty)
        precondition(0.003.degrees == "0.003°" && 36.2.degrees == "36.20°")
        precondition((try? parse(fixture.replacingOccurrences(of:"previousClose",with:"none").replacingOccurrences(of:"chartPreviousClose",with:"unknown"))) == nil)
        let flat = Reading(time:r.time,current:9,previous:9,low:9,high:9,samples:[])
        let rain = Reading(time:r.time,current:9,previous:10,low:8,high:10,samples:[])
        precondition(flat.position == 0.5 && flat.graph().zero == 0.5 && flat.sky == "阴" && rain.sky == "雨")
        precondition(r.changeText == "+2.00°  +2.00%")
        precondition(flat.changeText == "0.00°  0.00%")
        precondition(rain.changeText == "-1.00°  -10.00%")
        print("✓ 报价解析、越界与缺失分时、昨收基线、三种天空和同温")
        let start = Date()
        lib.merge(ids[0],r,start)
        let successTime = lib.item(ids[0])!.lastSuccess
        precondition(successTime != nil && lib.item(ids[0])!.refreshStamp.count == 8)
        lib.merge(ids[0],nil,start.addingTimeInterval(5))
        precondition(lib.item(ids[0])!.lastSuccess == successTime)
        let cached = lib.item(ids[0])!
        precondition(cached.failed && cached.reading?.time == r.time && cached.reading?.current == 102)
        lib.merge(ids[0],flat,start.addingTimeInterval(1))
        precondition(lib.item(ids[0])?.reading?.current == 102)
        precondition(!cached.needsUpdate(start.addingTimeInterval(20)) && cached.needsUpdate(start.addingTimeInterval(65)))
        lib.merge(ids[2],r,start)
        precondition(lib.item(ids[2]) == nil)
        lib.style = .smooth
        _ = try store.transaction { $0 = lib }
        let copy = try store.read()
        precondition(copy.item(ids[0])?.failed == true && copy.style == .smooth)
        _ = try store.transaction { state in ids.forEach { state.remove($0) } }
        let reopen = try store.transaction(initial:true) { _ in }
        precondition(reopen.items.isEmpty)
        print("✓ 失败保留原时间与数值、并发旧响应、节流、共享落盘和删空重启")
        let raw = Data(#"{"quotes":[{"symbol":"AAPL","quoteType":"EQUITY","exchange":"NMS"},{"symbol":"^IXIC","quoteType":"INDEX"},{"symbol":"0700.HK","quoteType":"EQUITY"},{"symbol":"600519.SS","quoteType":"EQUITY"}]}"#.utf8)
        for m in Market.allCases {
            let found = try Yahoo.matches(raw,m)
            precondition(found.count == 1 && found[0].market == m)
        }
        precondition(Instrument.local("恒生",.index).first?.id == "^HSI")
        print("✓ 四类搜索过滤与中文目录")
    }
}
