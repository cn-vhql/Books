import SwiftUI
import UIKit

/// iOS 15.6 shims for APIs that only exist from iOS 16.
///
/// The app targets iOS 15.6, but the UI is written against the iOS 16 API
/// surface, so every newer-only call is funnelled through one of these
/// helpers instead of being sprinkled with `#available` checks.

// MARK: - Navigation

/// `NavigationStack` is iOS 16+. On iOS 15 a plain stack-style
/// `NavigationView` behaves the same for a single-level tree, which is all
/// this app uses (no `navigationDestination` or typed paths).
struct CompatNavigationStack<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }
                .navigationViewStyle(.stack)
        }
    }
}

// MARK: - Sheets

/// Mirrors the `PresentationDetent` cases this app uses so call sites do not
/// have to mention an iOS 16 type.
enum CompatDetent {
    case medium
    case large
    case height(CGFloat)

    @available(iOS 16.0, *)
    var detent: PresentationDetent {
        switch self {
        case .medium: return .medium
        case .large: return .large
        case .height(let height): return .height(height)
        }
    }
}

extension View {
    /// Applies `presentationDetents` + drag indicator on iOS 16 and later.
    /// iOS 15 sheets are already resizable page sheets, so there it is a no-op.
    @ViewBuilder
    func sheetDetents(_ detents: [CompatDetent], dragIndicator: Bool = true) -> some View {
        if #available(iOS 16.0, *) {
            self
                .presentationDetents(Set(detents.map(\.detent)))
                .presentationDragIndicator(dragIndicator ? .visible : .hidden)
        } else {
            self
        }
    }

    /// `scrollContentBackground` is iOS 16+. On iOS 15 the editor keeps its
    /// system background, which still reads fine inside the note sheet.
    @ViewBuilder
    func compatScrollContentBackgroundHidden() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self
        }
    }

    /// `statusBarHidden(_:)` is iOS 16+; `statusBar(hidden:)` is its iOS 15
    /// spelling (deprecated in 16).
    @ViewBuilder
    func compatStatusBarHidden(_ hidden: Bool) -> some View {
        if #available(iOS 16.0, *) {
            self.statusBarHidden(hidden)
        } else {
            self.statusBar(hidden: hidden)
        }
    }

    /// `kerning(_:)` is iOS 16+. Pagination still measures with the real
    /// value through `.kern` on the attributed string, so page breaks stay
    /// accurate; on iOS 15 only the glyph spacing is dropped.
    @ViewBuilder
    func compatKerning(_ value: CGFloat) -> some View {
        if #available(iOS 16.0, *) {
            self.kerning(value)
        } else {
            self
        }
    }
}

// MARK: - LabeledContent

/// `LabeledContent` is iOS 16+. This is the same leading-title /
/// trailing-value layout the profile screen needs.
struct LabeledRow: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(.secondary)
        }
    }
}
