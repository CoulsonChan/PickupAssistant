import SwiftUI
import UserNotifications

enum Screen: Hashable {
    case station(String)
    case detail(UUID)
    case shortcuts, archive, reminders, help, privacy
}
enum Tab: String, CaseIterable {
    case home = "首页"
    case input = "导入"
    case account = "我的"
    func symbol(_ selected: Bool) -> String {
        switch self {
        case .home: selected ? "house.fill" : "house"
        case .input: "square.and.arrow.up"
        case .account: selected ? "person.fill" : "person"
        }
    }
}
struct Banner: Identifiable {
    let id = UUID()
    let message: String
    var undo: Set<UUID> = []
}
@MainActor @Observable final class Navigation {
    var tab = Tab.home
    var path: [Screen] = []
    var banner: Banner?
    var error: String?
    var draft = ""
    var time: Date?
    var report: Report?

    func show(_ station: String) {
        tab = .home
        path = [.station(station)]
    }
    func showError(_ error: Error) { self.error = error.localizedDescription }
    func run(_ block: () throws -> Void) {
        do { try block() } catch { showError(error) }
    }
    func archive(_ items: [Parcel], in library: Library, as state: ParcelState = .picked) {
        guard let station = items.first?.station else { return }
        run {
            let ids = Set(items.filter(\.pending).map(\.id))
            guard !ids.isEmpty else { return }
            try library.change(ids, to: state)
            path = library.pending.contains { $0.station == station } ? [.station(station)] : []
            banner = Banner(message: "已标记 \(ids.count) 件为\(state.rawValue)", undo: ids)
        }
    }
    func restore(_ ids: Set<UUID>, in library: Library) {
        run {
            try library.change(ids, to: .pending)
            banner = Banner(message: "已恢复 \(ids.count) 件待取包裹")
        }
    }
    func reset() {
        draft = ""
        report = nil
        time = nil
        banner = nil
    }
}

@main @MainActor struct PickupApp: App {
    private let storage: Result<Library, Error>
    private let appearance: ColorScheme?
    init() {
        #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            storage = args.contains("-demo") ? Result { try Library(demo: true) } : Library.live
            appearance = args.contains("-dark") ? .dark : args.contains("-light") ? .light : nil
        #else
            storage = Library.live
            appearance = nil
        #endif
    }
    var body: some Scene {
        WindowGroup {
            switch storage {
            case .success(let db):
                RootView().environment(db).environment(\.locale, Locale(identifier: "zh_CN"))
                    .preferredColorScheme(appearance)
            case .failure:
                ContentUnavailableView(
                    "无法打开本地数据", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("请检查设备剩余空间后重新打开。请勿删除 App。"))
            }
        }
    }
}

struct RootView: View {
    @Environment(Library.self) private var library
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @State private var nav = Navigation()
    private var t: Theme { Theme(scheme) }

    var body: some View {
        @Bindable var routes = nav
        NavigationStack(path: $routes.path) {
            Group {
                switch nav.tab {
                case .home: HomeView()
                case .input: InputView()
                case .account: AccountView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .bottom, spacing: 0) { tabs }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Screen.self) { screen in
                destination(screen).navigationBarTitleDisplayMode(.inline)
                    .toolbarBackground(t.canvas, for: .navigationBar)
                    .toolbarBackground(.visible, for: .navigationBar)
            }
        }
        .tint(t.accent)
        .environment(nav)
        .overlay(alignment: .bottom) {
            if let banner = nav.banner {
                HStack(spacing: 18) {
                    Text(banner.message)
                    if !banner.undo.isEmpty {
                        Button("撤销") { nav.restore(banner.undo, in: library) }.underline().bold()
                    }
                }
                .padding(15).background(t.dark ? Color(white: 0.2) : t.ink, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white).padding(.bottom, 92)
                .task(id: banner.id) {
                    try? await Task.sleep(for: .seconds(4.5))
                    if !Task.isCancelled && banner.id == nav.banner?.id { nav.banner = nil }
                }
            }
        }
        .task(id: library.revision) {
            do { try await Reminders.update(library) } catch { nav.showError(error) }
        }
        .onChange(of: phase) { _, next in
            if next == .active { nav.run { try library.prune() } }
        }
        .alert("操作未完成", isPresented: Binding(get: { nav.error != nil }, set: { if !$0 { nav.error = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(nav.error ?? "")
        }
    }

    @ViewBuilder func destination(_ route: Screen) -> some View {
        switch route {
        case .station(let name): StationView(name: name)
        case .detail(let id):
            if let parcel = library.parcels.first(where: { $0.id == id }) { ParcelView(item: parcel) }
        case .archive: ArchiveView()
        case .reminders: ReminderView()
        case .shortcuts: ShortcutHelp()
        case .help: GuideView(privacy: false)
        case .privacy: GuideView(privacy: true)
        }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            Line()
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { tab in
                    let active = nav.tab == tab
                    Button {
                        nav.tab = tab
                        nav.banner = nil
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.symbol(active)).font(
                                .system(size: 24, weight: active ? .semibold : .regular)
                            ).frame(height: 30)
                            Text(tab.rawValue).font(.pickup(16, active ? .semibold : .regular, .caption1))
                        }.foregroundStyle(active ? t.accent : t.muted)
                            .frame(maxWidth: .infinity, minHeight: 68).contentShape(Rectangle())
                    }.accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }.background(t.card.ignoresSafeArea(edges: .bottom))
    }
}
