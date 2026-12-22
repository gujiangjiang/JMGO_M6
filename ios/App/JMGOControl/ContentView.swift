import SwiftUI

/// 根导航：三个主导航项（遥控 / 连接 / 设置）。
/// 采用 iOS 原生 TabView（iOS 26 自动带玻璃栏材质），对应 Android 版底栏。
struct ContentView: View {
    @State private var tab: Tab = .home

    enum Tab: Hashable { case home, connect, settings }

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("遥控", systemImage: "remotecontrol") }
                .tag(Tab.home)

            ConnectView()
                .tabItem { Label("连接", systemImage: "wifi") }
                .tag(Tab.connect)

            SettingsView()
                .tabItem { Label("设置", systemImage: "gear") }
                .tag(Tab.settings)
        }
    }
}
