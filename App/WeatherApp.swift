import SwiftUI
import WidgetKit

@MainActor final class Model: ObservableObject {
    @Published var library = Library()
    @Published var selected = UUID()
    @Published var busy = Set<UUID>()
    @Published var storageError = false
    let archive = Archive.shared
    init() { update(initial: true) { _ in } }
    func update(initial: Bool = false, notify: Bool = true, _ action: (inout Library) -> Void) {
        do {
            let next = try archive.transaction(initial: initial, action)
            let previous = library.items.firstIndex { $0.id == selected } ?? 0
            library = next
            if next.item(selected) == nil, !next.items.isEmpty {
                selected = next.items[min(previous, next.items.count-1)].id
            }
            if notify { WidgetCenter.shared.reloadAllTimelines() }
        } catch { storageError = true }
    }
    func refresh(_ id: UUID, force: Bool = false) async {
        guard let p = library.item(id), (force || p.needsUpdate()), busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        let start = Date()
        let result: Reading?
        var issue: String?
        do { result = try await Services.feed.fetch(p.source) }
        catch {
            result = nil
            #if DEBUG
            issue = RequestIssue.describe(error)
            #endif
        }
        guard !Task.isCancelled else { return }
        update { state in
            state.merge(id, result, start)
            if let i = state.items.firstIndex(where: { $0.id == id && $0.attempted == start }) {
                state.items[i].issue = issue
            }
        }
    }
    func all(force: Bool) async {
        let ids = library.items.map(\.id)
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                group.addTask { await self.refresh(id, force: force) }
            }
        }
    }
}

@main struct WeatherApp: App {
    @StateObject private var model = Model()
    var body: some Scene { WindowGroup { Home().environmentObject(model).preferredColorScheme(.dark) } }
}

struct Home: View {
    @EnvironmentObject private var model: Model
    @Environment(\.scenePhase) private var phase
    @State private var list = false
    @State private var editor: Place?
    @State private var deleting: Place?
    var body: some View {
        Group {
            if model.library.items.isEmpty {
                Cities(root: true)
            } else {
                NavigationStack {
                    TabView(selection: $model.selected) {
                        ForEach(model.library.items) { p in
                            Detail(place: p).tag(p.id)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .background(Sky(reading: model.library.item(model.selected)?.reading).ignoresSafeArea())
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button("编辑", systemImage: "pencil") { editor = model.library.item(model.selected) }
                                Button("删除", systemImage: "trash", role: .destructive) { deleting = model.library.item(model.selected) }
                            } label: { Image(systemName:"ellipsis").frame(width:32,height:32) }
                            .accessibilityLabel("更多")
                        }
                        ToolbarItem(placement: .bottomBar) { Spacer() }
                        ToolbarItem(placement: .bottomBar) {
                            Button { list = true } label: { Image(systemName:"list.bullet") }.accessibilityLabel("天气列表")
                        }
                    }
                    .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
                    .overlay(alignment:.bottom) {
                        HStack(spacing:6) {
                            ForEach(model.library.items) { p in
                                Circle().fill(.white.opacity(p.id == model.selected ? 1 : 0.42)).frame(width:6,height:6)
                            }
                        }.padding(.bottom,12).opacity(model.library.items.count > 1 ? 1 : 0).allowsHitTesting(false)
                    }
                    .task(id:model.selected) { await model.refresh(model.selected) }
                }
            }
        }
        .tint(.white)
        .fullScreenCover(isPresented:$list) { Cities(root:false) }
        .sheet(item:$editor) { Editor(original:$0) }
        .confirmRemoval($deleting)
        .onChange(of:model.library.items.isEmpty) { _, empty in if empty { list = false } }
        .onChange(of:phase) { _, state in
            if state == .active {
                model.update(notify:false) { _ in }
                Task {
                    if list { await model.all(force:false) } else { await model.refresh(model.selected) }
                }
            }
        }
        .onOpenURL { url in
            guard url.scheme == "skywatch", let id = UUID(uuidString:url.lastPathComponent) else { return }
            model.update(notify:false) { _ in }
            if model.library.item(id) != nil { model.selected = id }
            list = false
            editor = nil
        }
        .alert("无法读取或保存本机记录",isPresented:$model.storageError) { Button("知道了") {} }
    }
}

struct Stamp: View {
    @EnvironmentObject var model: Model
    let place: Place
    var body: some View {
        Button {
            Task { await model.refresh(place.id, force:true) }
        } label: {
            Text(model.busy.contains(place.id) && place.reading == nil ? "更新中…" : place.label)
                .font(.subheadline).foregroundStyle(.white.opacity(0.86)).padding(.vertical,5).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("重新获取此处天气")
    }
}
