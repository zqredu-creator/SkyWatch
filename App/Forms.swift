import SwiftUI

struct Editor: View {
    @EnvironmentObject var model: Model
    @Environment(\.dismiss) var dismiss
    let original: Place?
    @State private var market = Market.cn
    @State private var query = ""
    @State private var choice: Instrument?
    @State private var alias = ""
    @State private var cost = ""
    @State private var count = ""
    @State private var remote = [Instrument]()
    @State private var status = ""
    @State private var request: UUID?
    @State private var deleting: Place?
    init(original: Place?) {
        self.original = original
        _choice = State(initialValue:original?.source)
        _alias = State(initialValue:original?.alias ?? "")
        _cost = State(initialValue:original?.cost.map { String($0) } ?? "")
        _count = State(initialValue:original?.count.map { String($0) } ?? "")
    }
    var term: String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    var nickname: String { alias.trimmingCharacters(in:.whitespacesAndNewlines) }
    var results: [Instrument] {
        let local = Instrument.local(term,market)
        return local + remote.filter { item in !local.contains { $0.id == item.id } }
    }
    func number(_ string: String) -> Double? {
        guard let n = Double(string.replacingOccurrences(of:",",with:".")), n.isFinite, n >= 0 else { return nil }
        return n
    }
    var warning: String? {
        guard let choice else { return "请选择标的。" }
        if nickname.isEmpty || nickname.count > 12 { return "请输入 1 至 12 个字的中性简称。" }
        if nickname.localizedCaseInsensitiveContains(choice.id) || nickname.contains(choice.name) ||
            (nickname.count >= 4 && nickname.allSatisfy(\.isNumber)) { return "请避开真实名称和代码。" }
        if model.library.items.contains(where:{ $0.id != original?.id && ($0.alias == nickname || $0.source.id == choice.id) }) {
            return "标的或简称已存在。"
        }
        if (!cost.isEmpty && number(cost) == nil) || (!count.isEmpty && number(count) == nil) { return "成本和数量需为非负数字。" }
        return nil
    }
    var body: some View {
        NavigationStack {
            Form {
                if let choice {
                    Section("标的") {
                        Text(choice.name + " · " + choice.id)
                        if original == nil { Button("重新选择") { self.choice = nil } }
                    }
                    Section("显示与本机记录") {
                        TextField("自定义简称（必填）",text:$alias)
                        TextField("成本价（可选）",text:$cost).keyboardType(.decimalPad)
                        TextField("持股数量（可选）",text:$count).keyboardType(.decimalPad)
                        if let warning { Text(warning).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if let original { Button("删除",role:.destructive) { deleting = original } }
                } else {
                    Section {
                        Picker("市场",selection:$market) {
                            ForEach(Market.allCases,id:\.self) { Text($0.rawValue) }
                        }.pickerStyle(.segmented)
                        HStack {
                            TextField("名称或代码",text:$query).autocorrectionDisabled().onSubmit(search)
                            Button("搜索",action:search).disabled(term.isEmpty)
                        }
                        if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
                    } footer: { Text("搜索词将发送至 腾讯行情。报价可能延迟或不可用。") }
                    Section("选择标的") {
                        ForEach(results) { result in
                            Button { choice = result } label: {
                                VStack(alignment:.leading) {
                                    Text(result.name)
                                    Text(result.id).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }.scrollDismissesKeyboard(.interactively)
            .navigationTitle(original == nil ? "添加" : "编辑").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("保存",action:save).disabled(warning != nil) }
            }
            .onChange(of:query) { _,_ in reset() }
            .onChange(of:market) { _,_ in reset() }
            .confirmRemoval($deleting) { dismiss() }
        }
    }
    func reset() { remote = []; status = ""; request = nil }
    func search() {
        guard !term.isEmpty else { return }
        let token = UUID(), text = term, scope = market
        request = token
        status = "搜索中…"
        Task {
            let found = try? await Services.feed.search(text,scope)
            guard token == request else { return }
            remote = found ?? []
            status = found == nil ? "联网搜索失败，仅显示本机匹配项。" : results.isEmpty ? "未找到，请更换名称或代码。" : ""
        }
    }
    func save() {
        guard let choice, warning == nil else { return }
        let id = original?.id ?? UUID()
        model.update { state in
            if original == nil { state.items.append(Place(id:id,source:choice,alias:nickname)) }
            guard let i = state.items.firstIndex(where:{ $0.id == id }) else { return }
            state.items[i].alias = nickname
            state.items[i].cost = number(cost)
            state.items[i].count = number(count)
        }
        if !model.storageError {
            dismiss()
            Task { await model.refresh(id) }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: Model
    @Environment(\.dismiss) var dismiss
    func binding<T>(_ key: WritableKeyPath<Library,T>) -> Binding<T> {
        Binding(get:{ model.library[keyPath:key] },set:{ value in model.update { $0[keyPath:key] = value } })
    }
    var body: some View {
        NavigationStack {
            Form {
                Picker("走势",selection:binding(\.style)) {
                    ForEach(LineStyle.allCases,id:\.self) { Text($0.rawValue) }
                }
                Section("主屏默认显示") {
                    defaults("小号",\.small)
                    defaults("中号",\.medium)
                }
            }.navigationTitle("设置").toolbar { Button("完成") { dismiss() } }
        }
    }
    func defaults(_ label:String,_ key:WritableKeyPath<Library,UUID?>) -> some View {
        Picker(label,selection:binding(key)) {
            Text("跟随首项").tag(nil as UUID?)
            ForEach(model.library.items) { Text($0.alias).tag(Optional($0.id)) }
        }
    }
}

struct Management: View {
    @EnvironmentObject var model: Model
    @Environment(\.dismiss) var dismiss
    @State private var editor: Place?
    @State private var deleting: Place?
    var body: some View {
        NavigationStack {
            List {
                ForEach(model.library.items) { p in
                    Button(p.alias) { editor = p }
                }.onMove { from,to in model.update { $0.items.move(fromOffsets:from,toOffset:to) } }
                .onDelete { offsets in if let index = offsets.first { deleting = model.library.items[index] } }
            }.environment(\.editMode,.constant(.active))
                .navigationTitle("列表管理")
                .toolbar { Button("完成") { dismiss() } }
                .sheet(item:$editor) { Editor(original:$0) }
                .confirmRemoval($deleting)
        }
    }
}
private struct Removal: ViewModifier {
    @EnvironmentObject var model: Model
    @Binding var place: Place?
    let completion: () -> Void
    func body(content: Content) -> some View {
        content.confirmationDialog("删除「" + (place?.alias ?? "") + "」？",isPresented:Binding(get:{place != nil},set:{ if !$0 { place = nil } }),titleVisibility:.visible,presenting:place) { p in
            Button("删除",role:.destructive) {
                model.update { $0.remove(p.id) }
                if !model.storageError { completion() }
            }
            Button("取消",role:.cancel) {}
        }
    }
}
extension View {
    func confirmRemoval(_ item: Binding<Place?>, completion: @escaping () -> Void = {}) -> some View {
        modifier(Removal(place:item,completion:completion))
    }
}
