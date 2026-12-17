import SwiftUI
import AppKit

@main
struct GeminiQuotaApp: App {
    @StateObject private var store = AccountStore()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Gemini 多账号额度全景", id: "dashboard") {
            DashboardView(store: store)
                .frame(minWidth: 880, minHeight: 580)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                }
                .onOpenURL { _ in
                    openDashboardWindow()
                }
        }
        .defaultSize(width: 980, height: 660)

        MenuBarExtra {
            MenuBarPopoverView(
                store: store,
                onOpenDashboard: openDashboardWindow
            )
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                Text(store.menuBarSummaryText)
            }
        }
        .menuBarExtraStyle(.window)
    }

    private func openDashboardWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "dashboard")
    }
}
