import Foundation

protocol WeatherFeed {
    func fetch(_ instrument: Instrument) async throws -> Reading
    func search(_ query: String, _ market: Market) async throws -> [Instrument]
}
enum Services {
    static let feed: any WeatherFeed = Tencent()
}
enum RequestIssue: Error {
    case http(Int)
    static func describe(_ error: Error) -> String {
        if case RequestIssue.http(let status) = error { return "HTTP " + String(status) }
        if let urlError = error as? URLError { return "网络 " + String(urlError.errorCode) }
        if error is DecodingError { return "格式异常" }
        if error is SkyError { return "字段异常" }
        return "请求异常"
    }
}
struct Yahoo: WeatherFeed {
    private static let session = URLSession(configuration: .ephemeral)
    private func load(_ path: String, _ fields: [String:String], host: String = "query1.finance.yahoo.com") async throws -> Data {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        parts.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url else { throw SkyError.unavailable }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("SkyWatch/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await Self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw RequestIssue.http(status) }
        return data
    }
    func fetch(_ instrument: Instrument) async throws -> Reading {
        func read(_ host: String) async throws -> Reading {
            let data = try await load("/v8/finance/chart/" + instrument.id, ["interval":"1m","range":"1d","includePrePost":"false"], host:host)
            return try Self.parse(data, symbol:instrument.id)
        }
        do { return try await read("query1.finance.yahoo.com") }
        catch {
            try Task.checkCancellation()
            if case RequestIssue.http(let code) = error, code < 500 { throw error }
            if let e = error as? URLError, ![.timedOut,.cannotFindHost,.cannotConnectToHost,.networkConnectionLost,.dnsLookupFailed].contains(e.code) { throw e }
            return try await read("query2.finance.yahoo.com")
        }
    }
    struct Envelope: Decodable {
        struct Chart: Decodable { let result: [Result]? }
        struct Result: Decodable {
            let meta: Meta
            let timestamp: [Double]?
            let indicators: Indicators?
        }
        struct Meta: Decodable {
            let symbol: String
            let regularMarketTime, regularMarketPrice: Double
            let regularMarketDayLow, regularMarketDayHigh, previousClose, chartPreviousClose: Double?
            let currentTradingPeriod: Period?
            let tradingPeriods: [[Session]]?
            let exchangeTimezoneName: String?
        }
        struct Period: Decodable { let regular: Session? }
        struct Session: Decodable { let start, end: Double }
        struct Indicators: Decodable { let quote: [Series]? }
        struct Series: Decodable { let close: [Double?]? }
        let chart: Chart
    }
    static func parse(_ data: Data, symbol: String) throws -> Reading {
        guard let result = try JSONDecoder().decode(Envelope.self, from: data).chart.result?.first else { throw SkyError.unavailable }
        let m = result.meta
        let now = m.regularMarketTime, price = m.regularMarketPrice
        guard m.symbol.uppercased() == symbol.uppercased(), now > 0, price > 0,
              let base = m.previousClose ?? m.chartPreviousClose, base > 0,
              let low = m.regularMarketDayLow, let high = m.regularMarketDayHigh,
              low > 0, low <= price, high >= price else { throw SkyError.unavailable }
        var points = [Sample]()
        // Final index prints may arrive after the session closes. Never join different exchange days.
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = m.exchangeTimezoneName.flatMap(TimeZone.init(identifier:)) ?? TimeZone(secondsFromGMT:0)!
        let sessions = (m.tradingPeriods?.flatMap { $0 } ?? []) + [m.currentTradingPeriod?.regular].compactMap { $0 }
        let session = sessions.first { period in
            period.end > period.start && now >= period.start &&
            calendar.isDate(Date(timeIntervalSince1970:now), inSameDayAs:Date(timeIntervalSince1970:period.start))
        }
        if let period = session,
           let times = result.timestamp, let prices = result.indicators?.quote?.first?.close {
            func fraction(_ t: Double) -> Double { min(1, (t-period.start)/(period.end-period.start)) }
            for (t,v) in zip(times, prices) where t >= period.start && t < min(now, period.end) {
                guard let v, v > 0, fraction(t) > (points.last?.x ?? -1) else { continue }
                points.append(Sample(x: fraction(t), value: v))
            }
            if !points.isEmpty { points.append(Sample(x: fraction(now), value: price)) }
        }
        return Reading(time: Date(timeIntervalSince1970: now), current: price, previous: base, low: low, high: high, samples: points)
    }
    struct Search: Decodable {
        struct Match: Decodable {
            let symbol, shortname, longname, exchange, quoteType: String?
        }
        let quotes: [Match]
    }
    func search(_ query: String, _ market: Market) async throws -> [Instrument] {
        let data = try await load("/v1/finance/search", ["q":query,"quotesCount":"20","newsCount":"0","lang":"zh-Hans-CN"])
        return try Self.matches(data, market)
    }
    static func matches(_ data: Data, _ market: Market) throws -> [Instrument] {
        var seen = Set<String>()
        return try JSONDecoder().decode(Search.self, from: data).quotes.compactMap { row in
            guard let code = row.symbol, !code.contains("/"), !seen.contains(code) else { return nil }
            let type: Market
            if row.quoteType == "INDEX" { type = .index }
            else if row.quoteType != "EQUITY" { return nil }
            else if code.hasSuffix(".SS") || code.hasSuffix(".SZ") || code.hasSuffix(".BJ") { type = .cn }
            else if code.hasSuffix(".HK") { type = .hk }
            else if ["NYQ","NMS","NGM","NCM","ASE","PCX"].contains(row.exchange ?? "") { type = .us }
            else { return nil }
            guard type == market else { return nil }
            seen.insert(code)
            return Instrument(code, row.longname ?? row.shortname ?? code, type)
        }
    }
}

struct Tencent: WeatherFeed {
    static let session = URLSession(configuration:.ephemeral)
    func request(_ url:URL) async throws -> Data {
        let (data,response) = try await Self.session.data(for:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw RequestIssue.http(status) }
        return data
    }
    func code(_ item:Instrument) throws -> String {
        let id = item.id.uppercased()
        if let c = ["^HSI":"hkHSI","^IXIC":"usIXIC","^GSPC":"usINX","^DJI":"usDJI"][id] { return c }
        for (suffix,prefix) in [(".SS","sh"),(".SZ","sz"),(".BJ","bj"),(".HK","hk")] where id.hasSuffix(suffix) {
            let n = String(id.dropLast(3))
            guard n.allSatisfy(\.isNumber), !n.isEmpty else { throw SkyError.unavailable }
            return prefix + (prefix == "hk" ? String(repeating:"0",count:max(0,5-n.count)) : "") + n
        }
        guard item.market == .us else { throw SkyError.unavailable }
        return "us" + id
    }
    func fetch(_ instrument:Instrument) async throws -> Reading {
        let key = try code(instrument)
        let us = key.hasPrefix("us"), hk = key.hasPrefix("hk")
        let endpoint = us ? "usMinute" : "minute"
        var parts = URLComponents(string:"https://web.ifzq.gtimg.cn/appstock/app/"+endpoint+"/query")!
        parts.queryItems = [URLQueryItem(name:"code",value:key)]
        let data = try await request(parts.url!)
        guard let json = try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let node = (json["data"] as? [String:[String:Any]])?[key],
              let rawQuote = (node["qt"] as? [String:Any])?[key] as? [Any], rawQuote.count > 34 else { throw SkyError.unavailable }
        let q = rawQuote.map { String(describing:$0) }
        guard
              let price = Double(q[3]), let previous = Double(q[4]), let high = Double(q[33]), let low = Double(q[34]),
              low > 0, price >= low, price <= high, previous > 0 else { throw SkyError.unavailable }
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.timeZone = TimeZone(identifier:us ? "America/New_York" : "Asia/Shanghai")
        format.dateFormat = "yyyyMMddHHmmss"
        let stamp = q[30].filter(\.isNumber)
        guard stamp.count == 14, let time = format.date(from:stamp) else { throw SkyError.unavailable }
        var samples = [Sample]()
        if let series = node["data"] as? [String:Any], series["date"] as? String == String(stamp.prefix(8)),
           let rows = series["data"] as? [String] {
            let end = us || hk ? 960 : 900
            let last = Int(stamp.dropFirst(8).prefix(4)) ?? 0
            for row in rows {
                let fields = row.split(separator:" ")
                guard fields.count >= 2, let clock = Int(fields[0]), clock <= last, let value = Double(fields[1]), value.isFinite, value > 0 else { continue }
                let minute = clock/100*60 + clock%100
                guard minute >= 570, minute < end else { continue }
                let x = Double(minute-570)/Double(end-570)
                if x > (samples.last?.x ?? -1) { samples.append(Sample(x:x,value:value)) }
            }
            let x = min(1,Double(last/100*60+last%100-570)/Double(end-570))
            if samples.last?.x == x { samples.removeLast() }
            if !samples.isEmpty { samples.append(Sample(x:x,value:price)) }
        }
        return Reading(time:time,current:price,previous:previous,low:low,high:high,samples:samples)
    }
    func search(_ query:String,_ market:Market) async throws -> [Instrument] {
        var parts = URLComponents(string:"https://smartbox.gtimg.cn/s3/")!
        parts.queryItems = [URLQueryItem(name:"v",value:"2"),URLQueryItem(name:"q",value:query),URLQueryItem(name:"t",value:"all")]
        let raw = String(decoding:try await request(parts.url!),as:UTF8.self)
        guard let quoted = raw.split(separator:"=",maxSplits:1).last else { throw SkyError.unavailable }
        let content = try JSONDecoder().decode(String.self,from:Data(quoted.trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:";"))).utf8))
        var result = [Instrument]()
        for row in content.components(separatedBy:"^") {
            let f = row.components(separatedBy:"~")
            guard f.count >= 5 else { continue }
            let id:String
            let scope:Market
            switch f[0] {
            case "sh","sz","bj":
                scope = f[4].hasPrefix("ZS") ? .index : .cn
                guard scope == .index || f[4].hasPrefix("GP") else { continue }
                id = f[1] + (f[0] == "sh" ? ".SS" : f[0] == "sz" ? ".SZ" : ".BJ")
            case "hk":
                guard let n = Int(f[1]) else { continue }
                scope = .hk
                id = String(format:"%04d.HK",n)
            case "us":
                guard let ticker = f[1].split(separator:".").first, f[4].hasPrefix("GP") else { continue }
                scope = .us
                id = ticker.uppercased()
            default: continue
            }
            if market == scope && !result.contains(where:{$0.id == id}) { result.append(Instrument(id,f[2],scope)) }
        }
        return result
    }
}
