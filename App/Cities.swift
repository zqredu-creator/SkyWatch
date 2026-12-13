import SwiftUI

private enum Panel: String, Identifiable {
    case add, settings, manage
    var id: String { rawValue }
}
struct Cities: View {
    @EnvironmentObject var model: Model
    @Environment(\.dismiss) var dismiss
    let root: Bool
    @State private var panel: Panel?
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing:14) {
                    if model.library.items.isEmpty {
                        ContentUnavailableView {
                            Label("还没有天气",systemImage:"cloud")
                        } description: {
                            Text("添加第一个地点")
                        } actions: {
                            Button("添加") { panel = .add }.buttonStyle(.bordered)
                        }.padding(.top,70)
                    }
                    ForEach(model.library.items) { p in
                        City(place:p) { model.selected = p.id; dismiss() }
                    }
                }.padding(.horizontal,16).padding(.bottom)
            }.refreshable { await model.all(force:true) }
            .background(LinearGradient(colors:[Color(red:0.15,green:0.3,blue:0.5),Color(red:0.05,green:0.14,blue:0.3)],startPoint:.topLeading,endPoint:.bottom).ignoresSafeArea())
            .navigationTitle("天气")
            .toolbar {
                if !root { ToolbarItem(placement:.topBarLeading) { Button("关闭") { dismiss() } } }
                ToolbarItemGroup(placement:.topBarTrailing) {
                    Button { panel = .add } label: { Image(systemName:"plus") }.accessibilityLabel("添加")
                    Menu {
                        Button("设置",systemImage:"gearshape") { panel = .settings }
                        Button("列表管理",systemImage:"list.bullet.indent") { panel = .manage }
                    } label: { Image(systemName:"ellipsis").frame(height:32) }.accessibilityLabel("更多")
                }
            }
            .sheet(item:$panel) { choice in
                switch choice {
                case .add: Editor(original:nil)
                case .settings: SettingsView()
                case .manage: Management()
                }
            }
            .task { if !root { await model.all(force:true) } }
        }.tint(.white).preferredColorScheme(.dark)
    }
}
struct City: View {
    @Environment(\.dynamicTypeSize) var size
    let place: Place
    let select: () -> Void
    var body: some View {
        let r = place.reading
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout(alignment:.top))
        VStack(alignment:.leading,spacing:22) {
            layout {
                VStack(alignment:.leading,spacing:0) {
                    Text(place.alias).font(.title3.weight(.medium)).allowsHitTesting(false)
                    Stamp(place:place)
                }
                Spacer(minLength:1)
                VStack(alignment:.trailing,spacing:2) {
                    Text(r?.current.degrees ?? "—°").font(.title)
                    Text(r?.changeText ?? "—°  —%").font(.subheadline).monospacedDigit().lineLimit(1)
                }.allowsHitTesting(false)
            }
            layout {
                Text((r?.sky ?? "—") + (place.cost.map { " · 体感 " + $0.degrees } ?? ""))
                Spacer(minLength:1)
                if let r { Text(r.low.degrees + "    " + r.high.degrees).accessibilityLabel("最低 " + r.low.degrees + "，最高 " + r.high.degrees) }
            }.font(.subheadline).allowsHitTesting(false)
        }.foregroundStyle(.white).minimumScaleFactor(0.65).padding(15)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background {
                Button(action:select) {
                    Sky(reading:r,compact:true).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("打开" + place.alias)
            }.clipShape(RoundedRectangle(cornerRadius:16))
    }
}
