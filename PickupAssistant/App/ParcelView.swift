import SwiftUI

struct ParcelView: View {
    let item: Parcel
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @State private var expanded = false
    @State private var edit = false
    @State private var draft = ""
    @State private var issue: String?
    private var t: Theme { Theme(scheme) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text("取件码").padding(.top, 40)
                Text(item.code).font(.pickup(56, .bold, .largeTitle)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.3).foregroundStyle(t.code).textSelection(.enabled).padding(
                        .vertical, 10)
                Button {
                    UIPasteboard.general.string = item.code
                    nav.banner = Banner(message: "已复制到剪贴板")
                } label: {
                    Label("一键复制", systemImage: "doc.on.doc").padding(12).background(
                        t.chip, in: RoundedRectangle(cornerRadius: 10))
                }
                .foregroundStyle(t.code).padding(.bottom, 34)
                Line()
                FieldRow(label: "快递公司", value: item.carrier, arrow: false)
                if !item.station.isEmpty { FieldRow(label: "驿站名称", value: item.station, arrow: false) }
                Button {
                    draft = library.preferences.addresses[item.station] ?? ""
                    issue = nil
                    edit = true
                } label: {
                    if item.station.isEmpty {
                        FieldRow(label: "指定驿站", value: "未分类")
                    } else {
                        FieldRow(label: "驿站地址", value: library.preferences.addresses[item.station] ?? "补充地址")
                    }
                }
                FieldRow(label: "到站时间", value: item.arrival.display, arrow: false)
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    HStack {
                        Text("短信原文").font(.pickup(19, .semibold)).foregroundStyle(t.ink)
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }.frame(minHeight: 64).contentShape(Rectangle())
                }
                if expanded {
                    Text(item.original).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding().background(t.chip, in: RoundedRectangle(cornerRadius: 10))
                }
            }.padding(.horizontal, 19).padding(.bottom, 24)
        }.background(t.canvas).foregroundStyle(t.ink).navigationTitle("包裹详情")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("标记已过期") { nav.archive([item], in: library, as: .expired) }
                        Button("标记已退回") { nav.archive([item], in: library, as: .returned) }
                    } label: {
                        Label("更多状态", systemImage: "ellipsis.circle")
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("标记为已取件") { nav.archive([item], in: library) }
                    .buttonStyle(Primary()).padding(.horizontal, 18).padding(.vertical, 10).background(t.canvas)
            }
            .sheet(isPresented: $edit) { editor }
    }

    private var editor: some View {
        let assigning = item.station.isEmpty
        return NavigationStack {
            Form {
                Section {
                    TextField(assigning ? "请输入驿站名称" : "请输入详细地址", text: $draft)
                    if let issue { Text(issue).foregroundStyle(t.negative) }
                } footer: {
                    Text(assigning ? "输入站名或选择已有驿站。" : "此地址将用于同一驿站的导航。清空后按名称搜索。")
                }
                if assigning {
                    ForEach(Set(library.parcels.map(\.station)).subtracting([""]).sorted(), id: \.self) { name in
                        Button(name) { save(name) }
                    }
                }
            }
            .navigationTitle(assigning ? "指定驿站" : "编辑驿站地址").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { edit = false } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { save(draft) } }
            }
        }.presentationDetents([.medium, .large]).tint(t.accent)
    }
    private func save(_ value: String) {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if item.station.isEmpty {
                try library.assign(item, to: name)
                edit = false
                nav.show(name)
            } else {
                try library.commit { library.preferences.addresses[item.station] = name.isEmpty ? nil : name }
                edit = false
            }
        } catch { issue = error.localizedDescription }
    }
}
