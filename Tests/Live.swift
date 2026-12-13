import Foundation
@main struct Live {
    static func main() async {
        for source in Instrument.catalog.prefix(3) {
        print(source.id)
        do {
            let r = try await Services.feed.fetch(source)
            print("报价解析成功", r.time, "分时点数",r.samples.count)
        } catch { print("报价未通过",error) }
        }
        do {
            let matches = try await Services.feed.search("AAPL",.us)
            print("搜索匹配数",matches.count)
        } catch { print("搜索未通过",error) }
    }
}
