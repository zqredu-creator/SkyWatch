import AppIntents
import SwiftUI
import WidgetKit

struct LocationChoice: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "地点"
    static var defaultQuery = LocationQuery()
    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title:"\(title)") }
}
struct LocationQuery: EntityQuery {
    func suggestedEntities() async throws -> [LocationChoice] {
        let items = try Archive.shared.read().items
        return [LocationChoice(id:"default",title:"使用默认")] + items.map { LocationChoice(id:$0.id.uuidString,title:$0.alias) }
    }
    func entities(for identifiers:[String]) async throws -> [LocationChoice] {
        let choices = try await suggestedEntities()
        return identifiers.map { key in
            choices.first { $0.id == key } ?? LocationChoice(id:key,title:"跟随首项")
        }
    }
}
struct ChooseLocation: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "选择天气"
    @Parameter(title:"地点") var location: LocationChoice?
}
struct UpdateWeather: AppIntent {
    static var title: LocalizedStringResource = "更新天气"
    static var isDiscoverable: Bool = false
    @Parameter(title:"地点") var key: String
    init() {}
    init(_ id: UUID) { key = id.uuidString }
    func perform() async throws -> some IntentResult {
        let store = Archive.shared
        guard let id = UUID(uuidString:key), let place = try store.read().item(id) else { return .result() }
        let start = Date()
        let value = try? await Services.feed.fetch(place.source)
        _ = try store.transaction { $0.merge(id,value,start) }
        WidgetCenter.shared.reloadTimelines(ofKind:"SkyWeather")
        return .result()
    }
}

struct SkyEntry: TimelineEntry {
    let date: Date
    let place: Place?
    let style: LineStyle
}
struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SkyEntry { SkyEntry(date:Date(),place:nil,style:.hidden) }
    func snapshot(for configuration:ChooseLocation,in context:Context) async -> SkyEntry {
        guard let data = try? Archive.shared.read() else { return placeholder(in:context) }
        let chosen = configuration.location.flatMap { UUID(uuidString:$0.id) }
        let p = data.pick(medium:context.family == .systemMedium,override:chosen)
        return SkyEntry(date:Date(),place:p,style:data.style)
    }
    func timeline(for configuration:ChooseLocation,in context:Context) async -> Timeline<SkyEntry> {
        let entry = await snapshot(for:configuration,in:context)
        let tomorrow = Calendar.current.date(byAdding:.day,value:1,to:Calendar.current.startOfDay(for:Date())) ?? Date().addingTimeInterval(86400)
        return Timeline(entries:[entry],policy:.after(tomorrow))
    }
}
struct WeatherFace: View {
    @Environment(\.widgetFamily) var family
    let entry: SkyEntry
    @ViewBuilder func stamp(_ p: Place) -> some View {
        Button(intent:UpdateWeather(p.id)) {
            Text(p.refreshStamp).font(.caption).opacity(0.92).layoutPriority(1)
                .frame(minWidth:44,minHeight:32).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("请求更新")
    }
    @ViewBuilder func cost(_ p: Place) -> some View {
        if let c = p.cost { Text(c.degrees).font(.caption).privacySensitive() }
    }
    var body: some View {
        let wide = family == .systemMedium
        Group {
            if let p = entry.place {
                let r = p.reading
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:5) {
                        if let r {
                            Image(systemName:r.icon + ".fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(r.change > 0 ? Color.yellow : Color.white, Color.cyan)
                            Text(r.sky + "天").font(wide ? .subheadline : .caption)
                        }
                        Spacer(minLength:0)
                        if wide { Text(p.alias).truncationMode(.tail) }
                        stamp(p).layoutPriority(1)
                    }.font(.subheadline)
                    Spacer(minLength:1)
                    if wide {
                        HStack(alignment:.firstTextBaseline,spacing:12) {
                            Text(r?.current.degrees ?? "—°").font(.largeTitle)
                            Spacer(minLength:0)
                            Text(r?.changeText ?? "—°  —%").font(.subheadline)
                        }
                    } else {
                        Text(r?.current.degrees ?? "—°").font(.title)
                        Text(r?.changeText ?? "—°  —%").font(.footnote)
                        Spacer(minLength:1)
                        HStack(spacing:4) {
                            Text(p.alias).truncationMode(.tail)
                            Spacer(minLength:0)
                            cost(p).layoutPriority(1)
                        }.font(.caption)
                    }
                    if wide, let r, entry.style != .hidden, r.samples.count > 1 {
                        Trace(reading:r,style:entry.style,faint:true)
                            .frame(minHeight:12,maxHeight:40).padding(.vertical,3)
                            .opacity(0.62).clipped()
                    } else {
                        Spacer(minLength:1)
                    }
                    HStack(spacing:6) {
                        HStack(spacing:6) {
                            Text(r?.low.degrees ?? "—°").accessibilityLabel("最低 " + (r?.low.degrees ?? "—"))
                                .frame(maxWidth:.infinity,alignment:.leading)
                            Text(r?.high.degrees ?? "—°").accessibilityLabel("最高 " + (r?.high.degrees ?? "—"))
                                .frame(maxWidth:.infinity,alignment:.trailing)
                        }.frame(maxWidth:wide ? 138 : .infinity,alignment:.leading)
                        if wide {
                            Spacer(minLength:0)
                            cost(p)
                        }
                    }.font(.caption)
                }.widgetURL(URL(string:"skywatch://place/" + p.id.uuidString))
            } else {
                Label("打开添加",systemImage:"cloud").font(.subheadline)
            }
        }.foregroundStyle(.white.opacity(0.92)).lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
        .containerBackground(for:.widget) {
            Sky(reading:entry.place?.reading,compact:true,widget:true)
        }
    }
}
@main struct SkyWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind:"SkyWeather",intent:ChooseLocation.self,provider:Provider()) { entry in
            WeatherFace(entry:entry)
        }
        .configurationDisplayName("天气")
        .description("轻点时间，更新此处天气。")
        .supportedFamilies([.systemSmall,.systemMedium])
    }
}

