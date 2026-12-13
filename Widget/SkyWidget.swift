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
    // The selected configuration is persisted by WidgetKit across timeline requests.
    var selectionKey: String { "medium:" + (location?.id ?? "default") }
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

struct SwitchWeather: AppIntent {
    static var title: LocalizedStringResource = "切换天气"
    static var isDiscoverable: Bool = false
    @Parameter(title:"组件") var key: String
    @Parameter(title:"当前") var fallback: String
    @Parameter(title:"方向") var direction: Int
    init() {}
    init(key:String, fallback:UUID, direction:Int) {
        self.key = key; self.fallback = fallback.uuidString; self.direction = direction
    }
    func perform() async throws -> some IntentResult {
        let store = Archive.shared
        var target: UUID?
        _ = try store.transaction { target = $0.advanceWidget(key:key,fallback:UUID(uuidString:fallback),direction:direction) }
        WidgetCenter.shared.reloadTimelines(ofKind:"SkyWeather")
        if let target, let place = try store.read().item(target) {
            let start = Date()
            let value = try? await Services.feed.fetch(place.source)
            _ = try store.transaction { $0.merge(target,value,start) }
            WidgetCenter.shared.reloadTimelines(ofKind:"SkyWeather")
        }
        return .result()
    }
}

struct SelectWeather: AppIntent {
    static var title: LocalizedStringResource = "选择天气"
    static var isDiscoverable: Bool = false
    @Parameter(title:"组件") var key: String
    @Parameter(title:"地点") var id: String
    init() {}
    init(key:String, id:UUID) { self.key = key; self.id = id.uuidString }
    func perform() async throws -> some IntentResult {
        let store = Archive.shared
        guard let target = UUID(uuidString:id) else { return .result() }
        var selected: Place?
        _ = try store.transaction { state in
            guard let place = state.item(target) else { return }
            var choices = state.widgetSelections ?? [:]
            choices[key] = target
            state.widgetSelections = choices
            selected = place
        }
        WidgetCenter.shared.reloadTimelines(ofKind:"SkyWeather")
        if let place = selected {
            let started = Date()
            let result = try? await Services.feed.fetch(place.source)
            _ = try store.transaction { $0.merge(target,result,started) }
            WidgetCenter.shared.reloadTimelines(ofKind:"SkyWeather")
        }
        return .result()
    }
}

struct SkyEntry: TimelineEntry {
    let date: Date
    let place: Place?
    let style: LineStyle
    var key: String = ""
    var count: Int = 0
    var items: [Place] = []
}
struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SkyEntry { SkyEntry(date:Date(),place:nil,style:.hidden) }
    func snapshot(for configuration:ChooseLocation,in context:Context) async -> SkyEntry {
        guard let data = try? Archive.shared.read() else { return placeholder(in:context) }
        let chosen = configuration.location.flatMap { UUID(uuidString:$0.id) }
        let key = (context.family == .systemLarge ? "large:" : "medium:") + (configuration.location?.id ?? "default")
        let p = context.family == .systemSmall ? data.pick(medium:false,override:chosen) : data.widgetPick(key:key,override:chosen)
        return SkyEntry(date:Date(),place:p,style:data.style,key:key,count:data.items.count,items:data.items)
    }
    func timeline(for configuration:ChooseLocation,in context:Context) async -> Timeline<SkyEntry> {
        var entry = await snapshot(for:configuration,in:context)
        if !context.isPreview {
            let refresh = context.family == .systemLarge ? entry.items.filter { $0.needsUpdate() } : [entry.place].compactMap { $0 }.filter { $0.needsUpdate() }
            await withTaskGroup(of:Void.self) { group in
                for place in refresh {
                    group.addTask {
                        let started = Date()
                        let value = try? await Services.feed.fetch(place.source)
                        _ = try? Archive.shared.transaction { $0.merge(place.id,value,started) }
                    }
                }
            }
            entry = await snapshot(for:configuration,in:context)
        }
        return Timeline(entries:[entry],policy:.after(Date().addingTimeInterval(15*60)))
    }
}
struct WeatherFace: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetContentMargins) var margins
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
        let wide = family == .systemMedium || family == .systemLarge
        Group {
            if family == .systemLarge {
                LargeWeatherFace(entry:entry)
            } else if let p = entry.place {
                let r = p.reading
                HStack(spacing:0) {
                if wide && entry.count > 1 {
                    Button(intent:SwitchWeather(key:entry.key,fallback:p.id,direction:-1)) {
                        Image(systemName:"chevron.left").font(.system(size:15,weight:.semibold))
                            .frame(width:34,height:54).background(.white.opacity(0.09),in:Capsule())
                            .frame(width:44,height:60).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("上一个")
                }
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:5) {
                        Button(intent:UpdateWeather(p.id)) {
                        HStack(spacing:5) {
                        if let r {
                            Image(systemName:r.icon + ".fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(r.change > 0 ? Color.yellow : Color.white, Color.cyan)
                            Text(r.sky + "天").font(wide ? .subheadline : .caption)
                        }
                        Spacer(minLength:0)
                        if wide { Text(p.alias).truncationMode(.tail) }
                        }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        stamp(p).layoutPriority(1)
                    }.font(.subheadline)
                    Button(intent:UpdateWeather(p.id)) {
                    VStack(alignment:.leading,spacing:2) {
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
                    }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("刷新 " + p.alias)
                }
                if wide && entry.count > 1 {
                    Button(intent:SwitchWeather(key:entry.key,fallback:p.id,direction:1)) {
                        Image(systemName:"chevron.right").font(.system(size:15,weight:.semibold))
                            .frame(width:34,height:54).background(.white.opacity(0.09),in:Capsule())
                            .frame(width:44,height:60).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("下一个")
                }
                }
            } else {
                Label("打开添加",systemImage:"cloud").font(.subheadline)
            }
        }.foregroundStyle(.white.opacity(0.92)).lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
        .padding(.top,margins.top).padding(.bottom,margins.bottom)
        .padding(.leading,family == .systemMedium ? margins.leading / 2 : margins.leading)
        .padding(.trailing,family == .systemMedium ? margins.trailing / 2 : margins.trailing)
        .containerBackground(for:.widget) {
            Sky(reading:entry.place?.reading,compact:true,widget:true)
        }
    }
}
struct LargeWeatherFace: View {
    let entry: SkyEntry
    @ViewBuilder func header(_ p: Place) -> some View {
        let r = p.reading
        HStack(spacing:4) {
            Button(intent:UpdateWeather(p.id)) {
            HStack(spacing:4) {
            if let r {
                Image(systemName:r.icon + ".fill").symbolRenderingMode(.palette)
                    .foregroundStyle(r.change > 0 ? Color.yellow : Color.white,Color.cyan)
                Text(r.sky + "天")
            } else { Text("天气") }
            Spacer(minLength:0)
            Text(p.alias).lineLimit(1).truncationMode(.tail)
            }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(intent:UpdateWeather(p.id)) {
                Text(p.refreshStamp).frame(minWidth:66,minHeight:34).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("刷新 " + p.alias)
        }.font(.caption)
    }
    var body: some View {
        if let p = entry.place {
            VStack(alignment:.leading,spacing:0) {
                header(p)
                Button(intent:UpdateWeather(p.id)) {
                VStack(alignment:.leading,spacing:0) {
                HStack(alignment:.firstTextBaseline,spacing:5) {
                    Text(p.reading?.current.degrees ?? "—°").font(.largeTitle)
                    Spacer(minLength:0)
                    Text(p.reading?.changeText ?? "—°  —%").font(.subheadline)
                }.lineLimit(1).minimumScaleFactor(0.55)
                if let r = p.reading, entry.style != .hidden, r.samples.count > 1 {
                    Trace(reading:r,style:entry.style,faint:true)
                        .frame(height:27).opacity(0.6).clipped()
                } else { Spacer().frame(height:27) }
                HStack(spacing:8) {
                    Text(p.reading?.low.degrees ?? "—°")
                    Text(p.reading?.high.degrees ?? "—°")
                    Spacer(minLength:0)
                    if let cost = p.cost { Text(cost.degrees).privacySensitive() }
                }.font(.caption2).opacity(0.85).lineLimit(1).minimumScaleFactor(0.5)
                }.frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("刷新 " + p.alias)
                Divider().overlay(.white.opacity(0.15)).padding(.vertical,4)
                let rows = Array(entry.items.filter { $0.id != p.id }.prefix(5))
                if rows.isEmpty {
                    Text("没有其他天气").font(.caption).opacity(0.75).frame(maxHeight:.infinity,alignment:.top)
                } else {
                    GeometryReader { geometry in
                        let rowHeight = max(0,(geometry.size.height - CGFloat(max(0,rows.count - 1))) / CGFloat(rows.count))
                        VStack(spacing:0) {
                            ForEach(rows) { item in
                                Button(intent:SelectWeather(key:entry.key,id:item.id)) {
                                    LargeWeatherRow(place:item).frame(height:rowHeight)
                                }.buttonStyle(.plain)
                                if item.id != rows.last?.id { Divider().overlay(.white.opacity(0.1)) }
                            }
                        }
                    }.frame(maxHeight:.infinity)
                }
            }.foregroundStyle(.white).monospacedDigit()
        } else {
            Label("打开添加",systemImage:"cloud").font(.subheadline)

        }
    }
}
struct LargeWeatherRow: View {
    let place: Place
    var body: some View {
        let r = place.reading
        HStack(spacing:4) {
            VStack(alignment:.leading,spacing:1) {
                HStack(spacing:3) {
                    Image(systemName:r.map { $0.icon + ".fill" } ?? "cloud")
                    Text(place.alias).truncationMode(.tail)
                }.font(.caption.weight(.medium))
                Text(r.map { $0.low.degrees + "  " + $0.high.degrees } ?? "—°  —°")
                    .font(.caption2).opacity(0.75).lineLimit(1).minimumScaleFactor(0.55)
            }.frame(maxWidth:.infinity,alignment:.leading)
            Text(r?.current.degrees ?? "—°").font(.caption.weight(.medium))
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(r.map { $0.percent.signed + "%" } ?? "—%").font(.caption2).opacity(0.72)
                .frame(width:52,alignment:.trailing).lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
        .accessibilityLabel(place.alias + "，" + (r?.current.degrees ?? "暂无数据") + "，选择显示详情")
    }
}

@main struct SkyWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind:"SkyWeather",intent:ChooseLocation.self,provider:Provider()) { entry in
            WeatherFace(entry:entry)
        }
        .contentMarginsDisabled()
        .configurationDisplayName("天气")
        .description("轻点时间，更新此处天气。")
        .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
    }
}

