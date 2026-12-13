import SwiftUI

@main
struct MoReadApp: App {
    @StateObject private var store = AppStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(colorScheme)
                .onOpenURL { url in
                    handleIncomingFile(url)
                }
        }
    }

    /// Dark mode follows the reader theme when the user is inside a book,
    /// otherwise it tracks the system setting.
    private var colorScheme: ColorScheme? {
        guard store.settings.darkModeFollow else { return nil }
        switch store.settings.theme {
        case .dark: return .dark
        default: return nil
        }
    }

    private func handleIncomingFile(_ url: URL) {
        // Files opened from the Files app / AirDrop land in our Documents dir
        // already thanks to UIFileSharingEnabled + LSSupportsOpeningDocumentsInPlace.
        guard url.isFileURL else { return }
    }
}
