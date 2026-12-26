import SwiftUI
import JmgoRemoteCore

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var device: RemoteDeviceModel
    private var blocked: Bool { device.connected && device.link != .restored }
    private var header: Bool { device.padVisible && device.link == .reconnecting }

    var body: some View {
        NavigationStack { HomeView() }
            .id(device.navigationID)
            .disabled(blocked)
            .allowsHitTesting(!blocked)
            .accessibilityHidden(blocked)
            .saturation(blocked ? 0 : 1)
            .opacity(blocked ? 0.48 : 1)
            .blur(radius: blocked && !header ? 7 : 0)
            .overlay(alignment: header ? .top : .center) {
                if blocked { recoveryPanel }
            }
            .onAppear {
                ADBLink.shared.observe { [weak device] event in
                    Task { @MainActor in
                        guard let device, device.connected else { return }
                        device.link = event
                        if event == .restored { device.recovery += 1 }
                    }
                }
            }
            .onChange(of: phase, initial: true) { _, value in
                if value != .inactive { ADBLink.shared.setForeground(value == .active || LivePicture.inPictureInPicture) }
            }
    }

    private var recoveryPanel: some View {
        VStack(spacing: 16) {
            if device.link == .reconnecting {
                HStack { ProgressView(); Text(L("adb_reconnecting")) }
            } else {
                Text(L("adb_retry_failed")).font(.headline)
                Text(device.link == .identity ? L("live_identity") :
                     device.link == .authorization ? L("live_denied") : L("live_connect_error"))
                    .multilineTextAlignment(.center)
                HStack(spacing: 24) {
                    Button(L("live_exit"), action: device.exitDevice).buttonStyle(.bordered)
                    Button(L("adb_retry")) { ADBLink.shared.retry() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(header ? 12 : 24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 24).accessibilityAddTraits(.isModal)
    }
}
