import SwiftUI

struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    private var t: Theme { Theme(scheme) }
    var body: some View {
        let groups = library.stations
        List {
            Group {
                VStack(alignment: .leading, spacing: 7) {
                    Text("取件助手").font(.pickup(39, .bold, .largeTitle))
                    Text(
                        "待取 \(Text(String(library.pending.count)).foregroundStyle(t.dark ? t.accent:t.muted)) 件 · \(Text(String(groups.filter { !$0.name.isEmpty }.count)).foregroundStyle(t.dark ? t.accent:t.muted)) 个驿站"
                    )
                    .foregroundStyle(t.muted).font(.pickup(22))
                }.padding(.horizontal, 6).padding(.top, 10)
                if groups.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "checkmark.circle").font(.system(size: 56)).foregroundStyle(t.accent)
                        Text(library.archived.isEmpty ? "暂无待取包裹" : "全部取完了").font(.title2.bold())
                        Text("粘贴取件短信，按驿站查看取件码").foregroundStyle(t.muted)
                        Button("去导入") { nav.tab = .input }.buttonStyle(Primary())
                    }.padding(.top, 64)
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 12) {
                            Text(group.title).font(.pickup(27, .bold, .title2))
                            Text("\(Text(String(group.parcels.count)).foregroundStyle(t.count)) 件")
                                .font(.pickup(21, .semibold)).fixedSize()
                            Spacer(minLength: 0)
                            Chevron()
                        }
                        Text(group.name.isEmpty ? "有取件码待补充驿站" : "最近到站 " + group.parcels[0].arrival.display)
                            .font(.pickup(19)).foregroundStyle(t.muted).padding(.top, 5).padding(.bottom, 17)
                        TagFlow {
                            ForEach(group.parcels) { parcel in
                                Text(parcel.code).font(.pickup(27, .bold, .title2)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.45)
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .foregroundStyle(t.code).background(
                                        t.chip, in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }.padding(.horizontal, 13).padding(.top, 16).padding(.bottom, 20)
                        .background(t.card, in: RoundedRectangle(cornerRadius: t.dark ? 12 : 18))
                        .overlay(
                            RoundedRectangle(cornerRadius: t.dark ? 12 : 18).stroke(t.dark ? t.line : .clear)
                        )
                        .shadow(color: t.dark ? .clear : t.accent.opacity(0.10), radius: 7, y: 4)
                        .contentShape(Rectangle())
                        .onTapGesture { nav.show(group.name) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { nav.show(group.name) }
                        .accessibilityIdentifier("station-" + group.title)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if group.parcels.count == 1, let parcel = group.parcels.first {
                                Button("已取件") {
                                    // A forwarded message may have changed the group while the action was open.
                                    let current = library.pending.filter { $0.station == group.name }
                                    guard current.count == 1, current.first?.id == parcel.id else { return }
                                    nav.archive([parcel], in: library)
                                }.tint(Color(red: 0.07, green: 0.34, blue: 0.90))
                            }
                        }
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }.listStyle(.plain).listRowSpacing(18)
            .contentMargins(.bottom, 24, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .foregroundStyle(t.ink).background(t.sky.ignoresSafeArea())
    }
}

struct StationView: View {
    let name: String
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    // Snapshot the IDs before presenting so the label and action always refer to the same parcels.
    private struct Selection: Identifiable {
        let id = UUID()
        let ids: Set<UUID>
    }
    @State private var batch: Selection?
    @State private var maps = false
    private var t: Theme { Theme(scheme) }
    private var destination: String { library.preferences.addresses[name] ?? name }
    private var items: [Parcel] { library.stations.first { $0.name == name }?.parcels ?? [] }
    var body: some View {
        ParcelList(items: items, archive: false)
            .navigationTitle(name.isEmpty ? "未分类" : name)
            .toolbar {
                if !name.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            maps = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "location")
                                Text("导航")
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !name.isEmpty && !items.isEmpty {
                    Button("全部标记为已取件") {
                        batch = Selection(ids: Set(items.map(\.id)))
                    }.buttonStyle(Primary()).padding(.horizontal, 18).padding(.vertical, 10).background(t.canvas)
                }
            }
            .sheet(item: $batch) { snapshot in
                BatchSheet(count: snapshot.ids.count, station: name) {
                    batch = nil
                    let selected = items.filter { snapshot.ids.contains($0.id) }
                    guard selected.count == snapshot.ids.count else {
                        nav.error = "包裹已变动，请重新核对件数。"
                        return
                    }
                    nav.archive(selected, in: library)
                }
            }
            .confirmationDialog("使用 Apple 地图搜索", isPresented: $maps, titleVisibility: .visible) {
                Button("打开地图") {
                    var url = URLComponents(string: "https://maps.apple.com/")
                    url?.queryItems = [URLQueryItem(name: "q", value: destination)]
                    if let url = url?.url { openURL(url) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(destination)
            }
    }
}

struct BatchSheet: View {
    let count: Int
    let station: String
    let confirm: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let t = Theme(scheme)
        ScrollView {
            VStack(spacing: 0) {
                Text("确认已取走全部 \(count) 件包裹？").font(.pickup(23, .semibold)).multilineTextAlignment(.center).padding(
                    .horizontal, 10)
                Text(station).font(.pickup(20)).foregroundStyle(t.muted).padding(.top, 6).padding(.bottom, 20)
                if !t.dark { Line() }
                Button(action: confirm) {
                    Text("确认已取").frame(maxWidth: .infinity, minHeight: 70).font(.pickup(25, .semibold))
                        .foregroundStyle(t.dark ? t.onAccent : t.accent)
                        .background(t.dark ? t.accent : .clear, in: RoundedRectangle(cornerRadius: 10))
                }.padding(.horizontal, 10)
                if !t.dark { Line() }
                Button("取消") { dismiss() }.foregroundStyle(t.ink).font(.pickup(24, .medium)).frame(minHeight: 70)
            }.padding(.top, 32).foregroundStyle(t.ink)
        }.scrollBounceBehavior(.basedOnSize).presentationDragIndicator(.visible)
            .presentationDetents([.height(size.isAccessibilitySize ? 430 : 265)])
            .presentationBackground(t.sheet)
    }
}

struct ParcelList: View {
    let items: [Parcel]
    let archive: Bool
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var size
    @State private var removal: UUID?
    private var t: Theme { Theme(scheme) }
    var body: some View {
        List {
            HStack {
                Text(
                    "\(archive ? "已取":"待取") \(Text(String(items.filter { !archive || $0.stateName == ParcelState.picked.rawValue }.count)).foregroundStyle(t.count)) 件"
                ).font(.pickup(30, .bold))
                Spacer()
                Text(archive ? "左滑撤销已取" : "左滑标记已取").foregroundStyle(t.muted).font(.pickup(17))
            }.frame(minHeight: 87).rowTheme(t)
            ForEach(items) { p in
                Group {
                    if archive {
                        HStack {
                            label(p)
                            Button("撤销") { nav.restore([p.id], in: library) }.buttonStyle(.borderless).fixedSize()
                        }
                    } else {
                        Button {
                            nav.path.append(.detail(p.id))
                        } label: {
                            HStack {
                                label(p)
                                Chevron()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("parcel-" + p.code)
                    }
                }.frame(minHeight: 83).rowTheme(t)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            removal = p.id
                        } label: {
                            Text("删除")
                        }
                        Button(archive ? "撤销已取" : "已取") {
                            if archive { nav.restore([p.id], in: library) } else { nav.archive([p], in: library) }
                        }.tint(Color(red: 0.07, green: 0.34, blue: 0.90))
                    }
            }
            if archive || items.first?.station == "" {
                Text(archive ? (items.isEmpty ? "暂无归档记录" : "归档记录默认保留 30 天") : "点开包裹，核对短信并指定驿站。")
                    .foregroundStyle(t.muted).padding(.vertical, 16).rowTheme(t)
            }
        }.listStyle(.plain).scrollContentBackground(.hidden).background(t.canvas)
            .foregroundStyle(t.ink)
            .alert(
                "删除这条包裹记录？", isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                presenting: removal
            ) { id in
                Button("确认删除", role: .destructive) {
                    nav.run {
                        try library.remove([id])
                        if !archive && items.count == 1 { nav.path = [] }
                        nav.banner = Banner(message: "已删除记录")
                    }
                }
                Button("取消", role: .cancel) {}
            } message: { _ in
                Text("记录删除后无法恢复。")
            }
    }
    private func label(_ p: Parcel) -> some View {
        let layout =
            size.isAccessibilitySize || p.code.count > 8
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Text(p.code).font(.pickup(archive ? 25 : 38, .bold, .title1)).monospacedDigit().lineLimit(1)
                .minimumScaleFactor(0.45)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                Text(archive ? (p.station.isEmpty ? "未分类" : p.station) : p.carrier).font(.pickup(18))
                Text((archive ? p.archived ?? p.arrival : p.arrival).display).font(.pickup(16))
                if archive && p.stateName != "已取" { Text(p.stateName).font(.caption) }
            }.foregroundStyle(t.muted)
        }.padding(.vertical, 8)
    }
}
extension View {
    func rowTheme(_ t: Theme) -> some View {
        listRowBackground(t.canvas).listRowSeparatorTint(t.line).listRowInsets(
            EdgeInsets(top: 0, leading: 19, bottom: 0, trailing: 19))
    }
}
struct ArchiveView: View {
    @Environment(Library.self) private var library
    var body: some View { ParcelList(items: library.archived, archive: true).navigationTitle("已归档") }
}
