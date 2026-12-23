import SwiftUI

/// 设置页：模式说明 / 语言 / 远程助手 PIN。
/// 对应 Android 端 `settings/appsettings/AppSettingsActivity.kt` 的遥控部分。
struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var showAbout = false
    @State private var editPin = false

    var body: some View {
        NavigationStack {
            List {
                Section("远程") {
                    LabeledContent("远程助手 PIN", value: settings.agentClientPin.isEmpty ? "未设置" : "••••••")
                    Button("修改 PIN") { editPin = true }
                }

                Section("关于") {
                    LabeledContent("版本", value: AboutView.version)
                    Button("关于坚果遥控") { showAbout = true }
                }
            }
            .navigationTitle("设置")
            .background(BackgroundMaterial())
            .sheet(isPresented: $showAbout) { AboutView() }
            .sheet(isPresented: $editPin) {
                PinInputSheet() { settings.agentClientPin = $0 }
            }
        }
    }
}

/// 关于页（玻璃卡片风格）。
struct AboutView: View {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Design.pad) {
            Image(systemName: "tv.and.mediabox").font(.system(size: 56)).foregroundStyle(Design.accent)
            Text("坚果遥控").font(Design.title)
            Text("版本 \(Self.version)")
            Text("作者：gujiangjiang")
            Link("项目主页", destination: URL(string: "https://github.com/gujiangjiang/JMGO_M6")!)
            Text("遥控使用 Anymote，画面同步、截图和设备状态使用 ADB。部分工具需要投影仪开启远程助手。")
                .multilineTextAlignment(.center)
                .font(Design.caption).foregroundStyle(.secondary)
            Button("完成") { dismiss() }.buttonStyle(.borderedProminent).padding(.top, Design.pad)
        }
        .padding(Design.padLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BackgroundMaterial())
    }
}
