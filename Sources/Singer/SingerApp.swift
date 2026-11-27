import AppKit
import SingerCore
import SwiftUI

@MainActor
final class SingerAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.cleanupOnTerminate()
    }
}

@main
struct SingerApp: App {
    @NSApplicationDelegateAdaptor(SingerAppDelegate.self) private var appDelegate
    @StateObject private var appState: AppState

    init() {
        let state = AppState()
        _appState = StateObject(wrappedValue: state)
        appDelegate.appState = state
    }

    var body: some Scene {
        Window("Singer", id: "main") {
            MainContentView()
                .environmentObject(appState)
                .frame(minWidth: 960, minHeight: 640)
                .onAppear {
                    appDelegate.appState = appState
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1120, height: 740)

        Window("Singer Dashboard", id: "inspector") {
            ConnectionsView()
                .environmentObject(appState)
                .frame(minWidth: 1080, minHeight: 680)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1240, height: 760)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(appState)
                .frame(width: 340)
        } label: {
            MenuBarLabel(appState: appState)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var appState: AppState

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: appState.isRunning ? "bolt.shield.fill" : "bolt.shield")
                .symbolRenderingMode(.hierarchical)
            if appState.isRunning {
                Text(Formatters.compactSpeed(appState.currentDownBps))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
            }
        }
    }
}
