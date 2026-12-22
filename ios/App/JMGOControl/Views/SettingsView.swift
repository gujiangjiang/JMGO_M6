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
                    LabeledContent("版本", value: "0.1.0")
                    Button("关于坚果遥控") { showAbout = true }
                }
            }
            .navigationTitle("设置")
            .background(BackgroundMaterial())
            .sheet(isPresented: $showAbout) { AboutView() }
            .sheet(isPresented: $editPin) {
                PinInputSheet(initial: settings.agentClientPin) { settings.agentClientPin = $0 }
            }
        }
    }
}

/// 关于页（玻璃卡片风格）。
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Design.pad) {
            Image(systemName: "tv.and.mediabox").font(.system(size: 56)).foregroundStyle(Design.accent)
            Text("坚果遥控").font(Design.title)
            Text("iOS 版 · 基于 JMGO M6 项目遥控协议")
                .font(Design.caption).foregroundStyle(.secondary)
            Button("完成") { dismiss() }.buttonStyle(.borderedProminent).padding(.top, Design.pad)
        }
        .padding(Design.padLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BackgroundMaterial())
    }
}
