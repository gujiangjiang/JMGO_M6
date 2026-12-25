import SwiftUI

/// 设置页：语言 / 远程助手 PIN。
/// 对应 Android 端 `settings/appsettings/AppSettingsActivity.kt` 的遥控部分。
struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @AppStorage("language") private var language = "system"
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.dismiss) private var dismiss
    @State private var showAbout = false
    @State private var editPin = false

    var body: some View {
        NavigationStack {
            List {
                Section(L("as_general_section")) {
                    Picker(L("appearance"), selection: $appearance) {
                        Text(L("lang_system")).tag("system")
                        Text(L("theme_light")).tag("light")
                        Text(L("theme_dark")).tag("dark")
                    }
                    Picker(L("as_lang"), selection: $language) {
                        Text(L("lang_system")).tag("system")
                        Text(L("lang_zh")).tag("zh")
                        Text(L("lang_en")).tag("en")
                    }
                }
                Section(L("remote_section")) {
                    LabeledContent(L("agent_pin_title"), value: settings.agentClientPin.isEmpty ? L("pin_empty") : "••••••")
                    Button(L("pin_edit")) { editPin = true }
                }

                Section(L("as_about_section")) {
                    LabeledContent(L("as_version"), value: AboutView.version)
                    Button(L("about_title")) { showAbout = true }
                    Link(L("as_repo"), destination: AboutView.repository)
                }
            }
            .remoteList()
            .navigationTitle(L("key_settings"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("about_done")) { dismiss() }
                }
            }
            .sheet(isPresented: $showAbout) { AboutView().presentationDragIndicator(.visible) }
            .sheet(isPresented: $editPin) {
                PinInputSheet { settings.agentClientPin = $0 }
            }
        }
    }
}

/// 关于页（玻璃卡片风格）。
struct AboutView: View {
    static let repository = URL(string: "https://github.com/gujiangjiang/JMGO_M6")!
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: Design.pad) {
                Image("ProjectorLogo").resizable().frame(width: 80, height: 80).accessibilityHidden(true)
                Text(L("app_name")).font(Design.title)
                Text(L("about_version", Self.version)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Text(L("about_author")).font(.subheadline).foregroundStyle(.secondary)
                Link(L("as_repo"), destination: Self.repository)
                Text(L("feature_title")).font(Design.headline)
                Text(L("feature_summary"))
                    .multilineTextAlignment(.center)
                    .font(.callout).foregroundStyle(.secondary)
                Button(L("about_done")) { dismiss() }.buttonStyle(.borderedProminent).padding(.top, Design.pad)
            }
            .frame(maxWidth: 480)
            .multilineTextAlignment(.center)
            .padding(Design.padLarge)
        }.defaultScrollAnchor(.center, for: .alignment)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BackgroundMaterial())
    }
}
