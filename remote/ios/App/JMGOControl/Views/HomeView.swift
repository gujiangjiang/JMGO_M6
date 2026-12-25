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
                RemotePadView(picker: $picker).id(device.ip)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        Image("ProjectorLogo").resizable().scaledToFit()
                            .frame(width: 104, height: 104)
                            .accessibilityHidden(true)
                        if device.checking {
                            ProgressView(L("connect_testing", device.name))
                        } else {
                            Button { picker = true } label: {
                                Label(L("entry_connect"), systemImage: "wifi").font(.headline)
                                    .padding(.horizontal, 24).padding(.vertical, 6)
                            }
                            .buttonStyle(.glassProminent).tint(Design.accent).foregroundStyle(Design.onAccent)
                            Text(device.hasDevice ? L("offline_name", device.name) : L("entry_connect_sub"))
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    }.padding()
                }.defaultScrollAnchor(.center, for: .alignment)
            }
        }
        .navigationTitle(device.connected ? "" : L("app_name"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(L("key_settings"), systemImage: "gearshape") { preferences = true }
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Color(uiColor: .systemGroupedBackground)
            .overlay {
                if !reduceTransparency {
                    LinearGradient(colors: [Design.accent.opacity(0.07), .clear, Design.accentSecondary.opacity(0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .ignoresSafeArea()
    }
}
