import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var device: RemoteDeviceModel
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picker = false
    @State private var preferences = false

    var body: some View {
        ZStack {
            BackgroundMaterial()
            if device.connected {
                RemotePadView().id(device.ip)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        Image(systemName: "videoprojector.fill")
                            .font(.system(size: 48)).foregroundStyle(.primary)
                            .frame(width: 104, height: 104).glassEffect(.regular, in: .circle)
                            .accessibilityHidden(true)
                        if device.checking {
                            ProgressView("正在连接 \(device.name)…")
                        } else {
                            Button { picker = true } label: {
                                Label("连接设备", systemImage: "wifi").font(.headline)
                                    .padding(.horizontal, 24).padding(.vertical, 6)
                            }
                            .buttonStyle(.glassProminent).tint(Design.accent).foregroundStyle(.black)
                            Text(device.hasDevice ? "\(device.name) 当前离线，轻点重新选择" : "请将手机和投影仪连接到同一 Wi-Fi")
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    }.padding()
                }.defaultScrollAnchor(.center, for: .alignment)
            }
        }
        .navigationTitle(device.connected ? "" : "坚果遥控")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("设置", systemImage: "gearshape") { preferences = true }
            }
            if device.connected {
                ToolbarItem(placement: .principal) {
                    Button { picker = true } label: {
                        HStack(spacing: 5) {
                            Circle().fill(.green).frame(width: 8, height: 8)
                            Text(device.name).font(.subheadline).lineLimit(1).frame(maxWidth: 100)
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                    }.buttonStyle(.glass).accessibilityLabel("已连接 \(device.name)，切换设备")
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: device.connected)
        .sheet(isPresented: $preferences) { SettingsView().presentationDragIndicator(.visible) }
        .sheet(isPresented: $picker) {
            ConnectView().presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
        .task(id: phase) {
            if phase == .active && !picker { await device.restore(settings) }
        }
    }

}

struct BackgroundMaterial: View {
    var body: some View {
        LinearGradient(colors: [Design.accent.opacity(0.20), .clear, Design.accentSecondary.opacity(0.22)],
                       startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
    }
}
