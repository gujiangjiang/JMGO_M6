import SwiftUI

/// 主界面：设备状态玻璃卡 + 功能入口（遥控面板 / 工具箱 / 设置）。
/// 对应 Android 端 `home/MainActivity` 的遥控模式部分。
struct HomeView: View {
    @EnvironmentObject private var device: RemoteDeviceModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Design.pad) {
                    statusCard
                    features
                }
                .padding(Design.pad)
            }
            .background(BackgroundMaterial())
            .navigationTitle("坚果遥控")
            .toolbar(.hidden, for: .tabBar)
        }
        .onAppear {
            device.refreshReachability()
        }
    }

    private var statusCard: some View {
        NavigationLink {
            ConnectView()
        } label: {
            VStack(alignment: .leading, spacing: Design.padSmall) {
                HStack {
                    GlassIcon(systemName: device.hasDevice ? "tv" : "antenna.radiowaves.left.and.right")
                    Text(device.hasDevice ? device.name : "未连接设备")
                        .font(Design.title)
                    Spacer()
                    statusBadge
                }
                if device.hasDevice {
                    Text(device.ip)
                        .font(Design.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(Design.pad)
            .glassCard()
        }
        .buttonStyle(.plain)
    }

    private var statusBadge: some View {
        Group {
            if device.checking {
                ProgressView().controlSize(.small)
            } else if device.deviceReachable == true {
                statusText("已连接", color: .green)
            } else if device.deviceReachable == false {
                statusText("离线", color: .red)
            } else {
                statusText("未知", color: .secondary)
            }
        }
    }

    private func statusText(_ s: String, color: Color) -> some View {
        Text(s)
            .font(Design.caption)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }

    private var features: some View {
        VStack(spacing: Design.pad) {
            featureRow(title: "遥控面板", subtitle: "方向键 / 触控板 / 功能键", icon: "remotecontrol", enabled: device.deviceReachable == true) {
                RemotePadView()
            }
            featureRow(title: "工具箱", subtitle: "亮度 / 截屏 / 推送安装 / 文件管理", icon: "wrench.and.screwdriver", enabled: device.deviceReachable == true) {
                ToolboxView()
            }
        }
    }

    private func featureRow<Destination: View>(
        title: String, subtitle: String, icon: String,
        enabled: Bool, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: Design.pad) {
                GlassIcon(systemName: icon, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Design.headline)
                    Text(subtitle).font(Design.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(Design.pad)
            .glassCard()
            .opacity(enabled ? 1 : 0.4)
        }
        .disabled(!enabled)
        .buttonStyle(.plain)
    }
}

/// 主界面背景：顶部琥珀金 + 底部柔青的柔和渐变玻璃底。
struct BackgroundMaterial: View {
    var body: some View {
        LinearGradient(
            colors: [Design.accent.opacity(0.18), .clear, Design.accentSecondary.opacity(0.16)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}
