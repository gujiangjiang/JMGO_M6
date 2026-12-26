import SwiftUI
import JmgoRemoteCore

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @State private var notice = ""
    var body: some View {
        NavigationStack { HomeView() }
            .overlay(alignment: .top) {
                if !notice.isEmpty {
                    Text(notice).font(.callout).multilineTextAlignment(.center)
                        .padding(12).background(.regularMaterial, in: Capsule())
                        .padding().allowsHitTesting(false)
                }
            }
            .onAppear {
                ADBLink.shared.observe { event in
                    Task { @MainActor in
                        switch event {
                        case .reconnecting: notice = L("adb_reconnecting")
                        case .restored: notice = L("adb_restored")
                        case .identity: notice = L("live_identity")
                        case .authorization: notice = L("live_denied")
                        }
                    }
                }
            }
            .task(id: notice) {
                guard !notice.isEmpty else { return }
                do { try await Task.sleep(for: .seconds(4)); notice = "" } catch { }
            }
            .onChange(of: phase, initial: true) { _, value in
                if value != .inactive { ADBLink.shared.setForeground(value == .active || LivePicture.inPictureInPicture) }
            }
    }
}
