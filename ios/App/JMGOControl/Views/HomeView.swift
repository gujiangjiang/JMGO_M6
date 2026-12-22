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
                ScrollView {
                    VStack(spacing: Design.pad) {
                        NavigationLink { RemotePadView() } label: {
                            feature("遥控面板", "触控板、音量与文字输入", "remotecontrol")
                        }
                        NavigationLink { RemotePadView(startPreview: true) } label: {
                            feature("画面同步", "边看边操作 · 远程助手或 ADB 中转", "rectangle.on.rectangle")
                        }
                        NavigationLink { ToolboxView() } label: {
                            feature("工具箱", "亮度、截屏与应用推送", "wrench.and.screwdriver")
                        }
                        NavigationLink { StatusView() } label: {
                            feature("设备状态", "CPU、内存、存储与设备信息", "chart.bar.fill")
                        }
                        Text("使用工具箱或查看实时状态前，请在投影仪上开启远程助手。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: 560).padding()
                    .frame(maxWidth: .infinity)
                }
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
        .navigationTitle("坚果遥控")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("设置", systemImage: "gearshape") { preferences = true }
            }
            if device.connected {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { picker = true } label: {
                        HStack(spacing: 5) {
                            Circle().fill(.green).frame(width: 8, height: 8)
                            Text(device.name).font(.subheadline).lineLimit(1).frame(maxWidth: 100)
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                    }.accessibilityLabel("已连接 \(device.name)，切换设备")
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

    private func feature(_ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(spacing: 16) {
            GlassIcon(systemName: symbol, size: 48)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }.padding(20).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
    }
}

struct BackgroundMaterial: View {
    var body: some View {
        LinearGradient(colors: [Design.accent.opacity(0.20), .clear, Design.accentSecondary.opacity(0.22)],
                       startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
    }
}
