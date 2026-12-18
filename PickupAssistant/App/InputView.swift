import SwiftUI

struct InputView: View {
    @Environment(Navigation.self) private var nav
    @Environment(Library.self) private var library
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    @State private var selectTime = false
    @State private var draftTime = Date()
    @State private var invalid = false
    private var t: Theme { Theme(scheme) }

    var body: some View {
        ScrollView {
            if let report = nav.report { result(report) } else { form }
        }.scrollDismissesKeyboard(.interactively)
            .background(t.canvas).foregroundStyle(t.ink)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focused { action.padding(.horizontal, 19).padding(.vertical, 6).background(t.canvas) }
            }
            .onAppear {
                if library.demo && nav.time == nil && nav.report == nil && nav.draft.isEmpty
                    && library.preferences.total == 4
                {
                    nav.draft = "【中通快递】您的快递已到东门驿站，请凭 3-207 取件。"
                    nav.time = Calendar.current.date(bySettingHour: 14, minute: 20, second: 0, of: .now)
                }
            }
            .sheet(isPresented: $selectTime) {
                NavigationStack {
                    DatePicker("到站时间", selection: $draftTime).datePickerStyle(.wheel).labelsHidden()
                        .navigationTitle("修改到站时间").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("取消") { selectTime = false } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("完成") {
                                    nav.time = draftTime
                                    selectTime = false
                                }
                            }
                        }
                }.presentationDetents([.height(310)]).tint(t.accent)
            }
    }

    private var form: some View {
        let editableDraft = Binding(get: { nav.draft }, set: {
            nav.draft = $0
            invalid = false
        })
        return VStack(alignment: .leading, spacing: 0) {
            Text("导入").font(.pickup(34, .bold, .largeTitle)).padding(.top, 10).padding(.bottom, 15)
            Line()
            Button {
                focused = false
                nav.path.append(.shortcuts)
            } label: {
                FieldRow(label: "自动导入", value: library.forwardStatus, tall: true)
            }.accessibilityIdentifier("automatic-import")
            Text("手动导入").font(.pickup(23, .semibold)).padding(.top, 20).padding(.bottom, 12)
            TextEditor(text: editableDraft).font(.pickup(19)).foregroundStyle(t.ink)
                .focused($focused).scrollContentBackground(.hidden)
                .padding(9).frame(height: 165).background(t.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? t.accent : t.outline, lineWidth: 1.4))
                .overlay(alignment: .topLeading) {
                    if nav.draft.isEmpty {
                        Text("在这里输入或编辑取件短信").font(.pickup(18)).foregroundStyle(t.muted)
                            .padding(.horizontal, 15).padding(.vertical, 17).allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("取件短信")
            Text("多条短信请用空行分隔").font(.pickup(17)).foregroundStyle(t.muted).padding(.top, 9).padding(.bottom, 18)
            if invalid { Text("未识别到快递信息，请核对取件码后重试。").foregroundStyle(t.negative).padding(.bottom, 10) }
            Line()
            Button {
                focused = false
                draftTime = nav.time ?? .now
                selectTime = true
            } label: {
                FieldRow(label: "到站时间", value: (nav.time ?? Date()).display, tall: true)
            }
            if !focused { action.padding(.top, 20) }
        }.padding(.horizontal, 19).padding(.bottom, 18)
    }

    @ViewBuilder private var action: some View {
        if nav.draft.isEmpty {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("粘贴即导入").font(.pickup(20, .semibold))
                    Text("先在信息里复制取件短信").font(.pickup(15)).foregroundStyle(t.muted)
                }
                Spacer(minLength: 0)
                PasteButton(payloadType: String.self) { strings in
                    nav.draft = strings.joined(separator: "\n\n")
                    submit()
                }.controlSize(.large).tint(t.accent)
                    .accessibilityHint("粘贴并立即识别导入取件短信")
                    .accessibilityIdentifier("paste-import")
            }.padding(14).background(t.chip, in: RoundedRectangle(cornerRadius: 14))
        } else {
            Button("识别并导入", action: submit).buttonStyle(Primary())
                .disabled(nav.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func submit() {
        focused = false
        nav.run {
            let report = try library.receive(nav.draft, at: nav.time ?? .now)
            invalid = report.ids.isEmpty
            if !invalid {
                nav.report = report
                nav.draft = ""
            }
        }
    }

    private func result(_ report: Report) -> some View {
        let ids = Set(report.ids)
        let groups = Station.group(library.parcels.filter { ids.contains($0.id) })
        return VStack(spacing: 0) {
            Text("导入").font(.pickup(27, .bold, .title1)).padding(.top, 10)
            Image(systemName: t.dark ? "checkmark.circle" : "checkmark")
                .font(.system(size: t.dark ? 90 : 45, weight: t.dark ? .medium : .bold))
                .foregroundStyle(t.accent).frame(width: 80, height: 80)
                .background(Circle().fill(t.dark ? Color.clear : t.chip.opacity(0.6)))
                .overlay(Circle().stroke(t.dark ? Color.clear : t.chip, lineWidth: 12))
                .shadow(color: t.accent.opacity(0.3), radius: 13, y: 3).padding(.vertical, 28)
            Group {
                if report.added.isEmpty {
                    Text("这些包裹已存在")
                } else {
                    Text("已导入 \(Text(String(report.added.count)).foregroundStyle(t.count)) 件")
                }
            }.font(.pickup(39, .bold, .largeTitle))
            Text("已存在 \(report.repeated.count) 件 · 无法识别 \(report.failed.count) 段")
                .foregroundStyle(t.muted).font(.pickup(18)).padding(.top, 6).padding(.bottom, 30)
            ForEach(groups) { group in
                Button {
                    jump(group)
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(group.title).font(.pickup(25, .semibold))
                            Spacer()
                            if groups.count > 1 {
                                Text("\(group.parcels.count) 件")
                                Chevron()
                            }
                        }.padding(.horizontal, 17).padding(.vertical, 11).background(t.chip)
                            .overlay(alignment: .leading) { Rectangle().fill(t.accent).frame(width: 6) }
                        ForEach(group.parcels) { p in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.code).font(.pickup(54, .bold, .largeTitle)).monospacedDigit().lineLimit(1)
                                    .minimumScaleFactor(0.35)
                                Text("\(p.carrier) · \(p.arrival.display)").font(.pickup(18)).foregroundStyle(
                                    t.muted)
                            }.padding(.horizontal, 18).padding(.vertical, 14)
                        }
                    }.background(t.card).clipShape(RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(t.outline))
                }.buttonStyle(.plain).padding(.bottom, 14)
            }
            Button(groups.count == 1 ? "查看" + groups[0].title : "回首页") {
                if groups.count == 1 { jump(groups[0]) } else { nav.tab = .home }
            }.buttonStyle(Primary()).padding(.top, 17)
            if !report.failed.isEmpty {
                Button("修改未识别内容") {
                    nav.draft = report.failed.joined(separator: "\n\n")
                    nav.report = nil
                }.padding(.top, 18)
            }
            Button("继续导入") { nav.reset() }.font(.pickup(21, .semibold)).foregroundStyle(t.code).frame(
                minHeight: 62)
        }.padding(.horizontal, 19)
    }
    private func jump(_ group: Station) {
        if group.parcels.contains(where: \.pending) {
            nav.show(group.name)
        } else {
            nav.tab = .account
            nav.path = [.archive]
        }
    }
}
