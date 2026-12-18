import SwiftUI
import UserNotifications

struct AccountView: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @State private var clear = false
    private var t: Theme { Theme(scheme) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("我的").font(.pickup(34, .bold, .largeTitle)).padding(.top, 10).padding(.bottom, 15)
                Line()
                HStack {
                    statistic("累计导入", library.preferences.total)
                    Divider()
                    statistic("已取件", library.archived.filter { $0.stateName == ParcelState.picked.rawValue }.count)
                }.padding(.vertical, 26)
                Line()
                row("已归档包裹", .archive)
                row(
                    "提醒设置", .reminders,
                    library.preferences.reminders ? "第 \(library.preferences.reminderDays) 天" : "未开启")
                row("使用帮助", .help)
                row("隐私政策", .privacy)
                Button("清空本地数据") { clear = true }.foregroundStyle(t.negative).font(.pickup(20, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 68)
            }.padding(.horizontal, 19)
        }.foregroundStyle(t.ink).background(t.canvas)
            .alert("清空本地数据？", isPresented: $clear) {
                Button("确认清空", role: .destructive) {
                    nav.run {
                        try library.remove([], clear: true)
                        if !library.demo { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
                        nav.reset()
                        nav.banner = Banner(message: "已清空本地数据")
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("所有包裹、短信原文、归档、驿站地址和设置将被删除。此操作无法撤销。")
            }
    }
    private func statistic(_ label: String, _ count: Int) -> some View {
        VStack {
            Text(label).foregroundStyle(t.muted)
            Text("\(count) 件").font(.pickup(26, .bold))
        }
        .frame(maxWidth: .infinity)
    }
    private func row(_ label: String, _ route: Screen, _ value: String = "") -> some View {
        Button {
            nav.path.append(route)
        } label: {
            FieldRow(label: label, value: value)
        }
    }
}

struct ReminderView: View {
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var denied = false
    @State private var busy = false
    var body: some View {
        let t = Theme(scheme)
        let prefs = library.preferences
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Toggle(
                    "待取提醒",
                    isOn: Binding(
                        get: { prefs.reminders && !denied },
                        set: { enabled in
                            busy = true
                            Task {
                                defer { busy = false }
                                do {
                                    if enabled && !library.demo {
                                        let allowed = try await UNUserNotificationCenter.current()
                                            .requestAuthorization(options: [.alert, .sound])
                                        denied = !allowed
                                        if !allowed { return }
                                    }
                                    try library.commit { prefs.reminders = enabled }
                                } catch { nav.showError(error) }
                            }
                        })
                ).disabled(busy).padding(.vertical, 16)
                if denied {
                    Button("前往系统设置允许通知") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .padding(.vertical, 8)
                }
                Text(library.demo ? "演示模式不发送通知。" : "到站日算第 1 天。提醒日早上 9 点通知，若当天 9 点后才到站则 1 分钟后通知。已取件不再提醒。")
                    .foregroundStyle(t.muted).padding(.bottom, 12)
                Line()
                ForEach(1...7, id: \.self) { day in
                    Button {
                        nav.run { try library.commit { prefs.reminderDays = day } }
                    } label: {
                        HStack {
                            Text("第 \(day) 天").foregroundStyle(t.ink)
                            Spacer()
                            if prefs.reminderDays == day { Image(systemName: "checkmark") }
                        }.frame(minHeight: 58).contentShape(Rectangle())
                    }
                    Line()
                }
            }.padding(.horizontal, 19)
        }.foregroundStyle(t.ink).background(t.canvas).navigationTitle("提醒设置")
            .task(id: phase) {
                if !library.demo {
                    let settings = await UNUserNotificationCenter.current().notificationSettings()
                    denied = settings.authorizationStatus == .denied
                }
            }
    }
}

struct ShortcutHelp: View {
    @Environment(Navigation.self) private var nav
    @Environment(Library.self) private var library
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @AppStorage("pickup.keyword") private var keyword = "取"
    @AppStorage(PickupShortcut.lastCheck) private var lastCheck: Double = 0
    @State private var checkedAfter: Double?
    @State private var opened = false
    @State private var showSetup = false
    @State private var showHelp = false
    @State private var saveFile = false
    @State private var example = false
    @State private var picker = ShortcutOpener()
    private var t: Theme { Theme(scheme) }
    private var received: Bool {
        library.preferences.lastForward != nil || library.preferences.lastUnrecognizedForward != nil
    }
    private var checked: Bool { lastCheck > 0 && lastCheck > (checkedAfter ?? 0) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let missed = library.preferences.lastUnrecognizedForward {
                    status("已收到，没找到取件码", "\(missed.display) · 请确认转发的是短信正文，也可回到导入页粘贴原文核对。", "exclamationmark.bubble.fill")
                } else if let last = library.preferences.lastForward {
                    status("已收到取件码", "最近识别于\(last.display) · 重复包裹不会再次添加。", "checkmark.circle.fill")
                } else if opened {
                    status("等待第一条取件短信", "确认系统自动化已开启后，收到匹配的新短信就能在这里查看结果。", "clock")
                } else {
                    Text("收到短信，自动记下取件码").font(.title2.bold())
                    Text("只处理你通过「快捷指令」转发的内容。")
                        .font(.subheadline).foregroundStyle(t.muted).padding(.top, -10)
                }
                if received && !showSetup {
                    Button("查看设置方法") { showSetup = true }.font(.headline).frame(minHeight: 44)
                } else {
                    if PickupShortcut.hasRule {
                        automationCards
                    } else {
                        installCard
                        ruleCard
                    }
                    if #available(iOS 27, *), !PickupShortcut.multiple {
                        Button {
                            example = true
                        } label: {
                            Label("对照系统设置截图", systemImage: "photo")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.accessibilityIdentifier("trigger-example")
                    }
                    DisclosureGroup("安装或设置遇到问题？", isExpanded: $showHelp) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("请先确认已安装苹果的「快捷指令」App。")
                            if PickupShortcut.file != nil {
                                Button("存储\(PickupShortcut.name).shortcut") { saveFile = true }
                                    .frame(minHeight: 44).accessibilityIdentifier("save-shortcut")
                            }
                            Text("请保留名称「\(PickupShortcut.name)」。相同版本只需添加一次。")
                            if PickupShortcut.multiple {
                                Text("原来只匹配「取件码」的旧指令不会自动更新。请先确认新版已启用，再停用旧版，避免重复运行。")
                            }
                            if #available(iOS 27, *) {
                                Text("看到「从无处接收」？点「导入取件短信」下的蓝色变量，清除变量。点短信内容，选择变量，选触发条件下的「信息」，再点变量选「内容」。")
                                Text("如果只看到旧版，请检查名称。首次收到短信时，按系统提示确认允许指令调用取件助手。")
                            } else {
                                Text("也可在「信息」触发器下新建空白自动化，添加「导入取件短信」操作，将「短信内容」设为「快捷指令输入」的信息正文。")
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .font(.subheadline).foregroundStyle(t.muted).padding(.top, 12)
                    }.accessibilityIdentifier("shortcut-help")
                }
            }.padding(19).frame(maxWidth: .infinity, alignment: .leading)
        }.background(t.canvas).foregroundStyle(t.ink).navigationTitle("自动导入")
            .sheet(isPresented: $saveFile) {
                if let file = PickupShortcut.file { ShortcutFilePicker(file: file) }
                else { Text("找不到安装文件，请使用手动设置。") }
            }
            .sheet(isPresented: $example) {
                NavigationStack {
                    if let path = Bundle.main.path(forResource: "Example", ofType: "png", inDirectory: "Shortcut27"),
                        let screenshot = UIImage(contentsOfFile: path) {
                        Image(uiImage: screenshot).resizable().scaledToFit()
                            .accessibilityLabel("示例。信息包含取，自动化已启用，运行前确认已关闭，导入短信内容。")
                            .navigationTitle("iOS 27 设置示例").navigationBarTitleDisplayMode(.inline)
                            .toolbar { Button("完成") { example = false } }
                    }
                }
            }
    }

    @ViewBuilder private var automationCards: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading(1, "添加短信自动化")
            if PickupShortcut.multiple {
                Label("已预设 \(PickupShortcut.keywords.count) 个关键词", systemImage: "message.fill")
                    .font(.headline).foregroundStyle(t.code)
                Text("新短信命中任一已启用的词，就会把正文交给本机识别。只保存识别出取件码的通知。")
                    .font(.subheadline).foregroundStyle(t.muted)
                DisclosureGroup("查看预设关键词") {
                    Text(PickupShortcut.keywords.joined(separator: "、"))
                        .font(.subheadline).foregroundStyle(t.muted).padding(.top, 6)
                }
            } else {
                Label("信息包含「\(PickupShortcut.keywords.first ?? "取")」", systemImage: "message.fill")
                    .font(.headline).foregroundStyle(t.code)
                Text("含「取」的短信正文会交给本机识别。取餐、验证码等无关信息会被过滤，只保存识别出取件码的快递短信。")
                    .font(.subheadline).foregroundStyle(t.muted)
            }
            Button {
                if let url = PickupShortcut.shareURL {
                    openURL(url) { ok in
                        if !ok {
                            if let file = PickupShortcut.automationFile { install(file) }
                            else { nav.error = "请检查网络并确认已安装「快捷指令」。" }
                        }
                    }
                } else if let file = PickupShortcut.automationFile { install(file) }
            } label: {
                Label("添加快捷指令", systemImage: "plus.circle.fill")
            }.buttonStyle(Primary()).accessibilityIdentifier("add-shortcut")
                .background(ShortcutAnchor(opener: picker))
            if let url = PickupShortcut.shareURL {
                HStack {
                    if let file = PickupShortcut.automationFile {
                        Button("离线添加") { install(file) }.accessibilityIdentifier("offline-shortcut")
                    } else {
                        Text("通过 iCloud 安装").foregroundStyle(t.muted)
                    }
                    Spacer()
                    ShareLink(item: url) { Label("分享链接", systemImage: "square.and.arrow.up") }
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }.padding(16).background(t.card, in: card).overlay(card.stroke(t.outline))
        VStack(alignment: .leading, spacing: 12) {
            heading(2, "确认启用")
            Text(PickupShortcut.multiple
                ? "在快捷指令里检查各条「信息」规则。开启要使用的规则，关闭「运行前确认」即可自动运行。首次调用时请按系统提示授权。"
                : "点「我收到符合以下条件的信息时」旁的箭头，打开自动化。想自动运行，可关闭「运行前确认」。")
                .font(.subheadline).foregroundStyle(t.muted)
            Button { copyAndOpen() } label: {
                Label("查看自动化设置", systemImage: "arrow.up.forward.app")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(t.code).background(t.chip, in: RoundedRectangle(cornerRadius: 12))
            }.accessibilityIdentifier("open-shortcuts")
            Text("旧版用户可直接把「取件码」改成「取」，无需重复添加。")
                .font(.footnote).foregroundStyle(t.muted)
        }.padding(16).background(t.card, in: card).overlay(card.stroke(t.outline))
    }

    private var installCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(1, "添加专用快捷指令", verified: checked)
            if checked {
                Label("最近测试成功 · " + Date(timeIntervalSince1970: lastCheck).display,
                      systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(t.code)
            } else {
                Text("用「快捷指令」打开，保留原名。已添加可跳过这一步。")
                    .font(.subheadline).foregroundStyle(t.muted)
            }
            if let file = PickupShortcut.file {
                if !checked {
                    Button { install(file) } label: {
                        Label("添加快捷指令", systemImage: "plus.circle.fill")
                    }.buttonStyle(Primary()).accessibilityIdentifier("add-shortcut")
                        .background(ShortcutAnchor(opener: picker))
                }
                HStack(spacing: 14) {
                    Button("测试连接") { checkConnection() }
                        .accessibilityIdentifier("check-shortcut")
                    Spacer()
                    if !checked {
                        Button("存储到文件") { saveFile = true }.accessibilityIdentifier("export-shortcut")
                    }
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 42)
                if checkedAfter != nil && !checked {
                    Text("等待测试结果。首次运行请允许「取件助手自动导入」调用取件助手。若找不到指令，请检查是否重名。")
                        .font(.footnote).foregroundStyle(t.muted)
                }
            } else {
                Text("未找到内置快捷指令，请展开下方帮助手动设置。").foregroundStyle(t.negative)
            }
        }.padding(16).background(t.card, in: card).overlay(card.stroke(t.outline))
    }

    private var ruleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(2, "设置短信自动化")
            HStack {
                Text("信息包含").foregroundStyle(t.muted)
                Spacer()
                Menu {
                    ForEach(["取", "取件码", "驿站", "快递柜", "菜鸟", "丰巢"], id: \.self) { word in
                        Button {
                            keyword = word
                            opened = false
                        } label: {
                            if keyword == word { Label(word, systemImage: "checkmark") }
                            else { Text(word) }
                        }
                    }
                } label: {
                    HStack {
                        Text(keyword).font(.headline)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }.padding(.horizontal, 14).frame(minHeight: 44)
                        .background(t.chip, in: Capsule()).foregroundStyle(t.code)
                }.accessibilityIdentifier("keyword-menu")
            }
            Group {
                if #available(iOS 27, *) {
                    Text("在编辑页上拉底部搜索栏，点「自动化」→「信息」。把「发件人」改为「信息」，在「包含」中粘贴「\(keyword)」。点蓝色箭头启用，按需关闭「运行前确认」。")
                } else {
                    Text("在「自动化」中新建「信息」，粘贴「\(keyword)」，选「立即运行」。下一步直接选「取件助手自动导入」。")
                }
            }
                .font(.subheadline).foregroundStyle(t.muted).fixedSize(horizontal: false, vertical: true)
            Button(action: copyAndOpen) {
                Label("复制关键词并前往设置", systemImage: "arrow.up.forward.app")
                    .font(.headline).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(checked ? t.onAccent : t.code)
                    .background(checked ? t.accent : t.chip, in: RoundedRectangle(cornerRadius: 12))
            }.accessibilityIdentifier("open-shortcuts")
        }.padding(16).background(t.card, in: card).overlay(card.stroke(t.outline))
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private func heading(_ number: Int, _ title: String, verified: Bool = false) -> some View {
        HStack(spacing: 10) {
            Group {
                if verified { Image(systemName: "checkmark") } else { Text(String(number)) }
            }.font(.headline).frame(width: 30, height: 30)
                .background(t.chip, in: Circle()).foregroundStyle(t.code)
            Text(title).font(.pickup(20, .semibold))
        }.accessibilityElement(children: .combine)
    }

    private func status(_ title: String, _ detail: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(t.code)
            Text(detail).font(.subheadline).foregroundStyle(t.muted)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(t.chip, in: RoundedRectangle(cornerRadius: 14))
    }

    private func install(_ file: URL) {
        if !picker.present(file) { saveFile = true }
    }

    private func checkConnection() {
        guard let url = PickupShortcut.checkURL() else { return }
        checkedAfter = Date.now.timeIntervalSince1970
        openURL(url) { accepted in
            if !accepted { nav.error = "请先安装系统「快捷指令」App，并添加「取件助手自动导入」。" }
        }
    }

    private func copyAndOpen() {
        guard let url = PickupShortcut.setupURL else { return }
        if !PickupShortcut.hasRule {
            UIPasteboard.general.setItems([["public.utf8-plain-text": keyword]], options: [.localOnly: true])
        }
        openURL(url) { accepted in
            opened = accepted
            if !accepted { nav.error = "请确认已安装「快捷指令」，再手动打开「\(PickupShortcut.name)」。" }
        }
    }
}

@MainActor private final class ShortcutOpener {
    weak var anchor: UIView?
    private var controller: UIDocumentInteractionController?

    func present(_ file: URL) -> Bool {
        guard let anchor, anchor.window != nil else { return false }
        let menu = UIDocumentInteractionController(url: file)
        controller = menu
        return menu.presentOpenInMenu(from: anchor.bounds, in: anchor, animated: true)
    }
}

private struct ShortcutAnchor: UIViewRepresentable {
    let opener: ShortcutOpener
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        opener.anchor = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { opener.anchor = view }
}

private struct ShortcutFilePicker: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

struct GuideView: View {
    let privacy: Bool
    @Environment(Navigation.self) private var nav
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let t = Theme(scheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if privacy {
                    Text("本机处理").font(.title2.bold())
                    Text("只处理你粘贴或经快捷指令转发的内容。取件助手不访问其他短信，无账号，不向开发者服务器发送数据。")
                    Text("取件码、到站时间、驿站、短信原文和手动补充的地址保存在本机。归档满 30 天后在下次打开时清理。你可在“我的”中清空全部记录。")
                    Text("系统功能").font(.title2.bold())
                    Text("复制会把所选文字写入剪贴板。确认导航会将站名或地址交给 Apple 地图。开启通知后，锁屏可能显示驿站名称及件数。")
                } else {
                    Text("如何导入").font(.title2.bold())
                    Text("粘贴一条通知，多条请用空行分隔。同一次导入使用同一个到站时间。补录以前的取件短信时，请先更正到站时间。")
                    Text("【顺丰速运】您的快递已到北门驿站，取件码 8-123、8-124。").padding().background(
                        t.chip, in: RoundedRectangle(cornerRadius: 10))
                    Button("用示例试试") {
                        nav.reset()
                        nav.draft = "【顺丰速运】您的快递已到北门驿站，取件码 8-123、8-124。"
                        nav.path = []
                        nav.tab = .input
                    }.buttonStyle(Primary())
                    Text("如何撤销").font(.title2.bold())
                    Text("标记后点“撤销”，或从“我的”进入已归档包裹，逐件恢复。")
                    Text("数据保留").font(.title2.bold())
                    Text("数据仅存本机，不提供云同步。删除 App 或换机可能丢失数据。归档默认保留 30 天。")
                }
            }.padding(19).frame(maxWidth: .infinity, alignment: .leading)
        }.background(t.canvas).foregroundStyle(t.ink).navigationTitle(privacy ? "隐私政策" : "使用帮助")
    }
}
