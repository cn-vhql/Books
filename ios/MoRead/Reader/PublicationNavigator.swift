import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit
import WebKit

/// Actions triggered from the text selection menu.
enum SelectionAction {
    case highlight(HighlightColor)
    case note
}

/// Owns the Readium navigator for one reading session and acts as its delegate.
///
/// `PublicationNavigatorHost` presents `controller` inside a thin
/// `NavigatorHostController`, which pins it with Auto Layout and catches the
/// selection menu's custom actions from the responder chain.
@MainActor
final class PublicationNavigator: NSObject {
    // MARK: Callbacks (re-bound on every SwiftUI update)

    var onTapCenter: (() -> Void)?
    var onSelectionAction: ((SelectionAction, Locator, String) -> Void)?
    var onHighlightTap: ((NoteRecord, CGRect?) -> Void)?

    // MARK: State

    /// `ReaderViewModel` owns this object, so the back reference stays weak.
    private weak var model: ReaderViewModel?

    private var epubNavigator: EPUBNavigatorViewController?
    private var pdfNavigator: PDFNavigatorViewController?
    private var edgeAdapter: DirectionalNavigationAdapter?
    private var lastSelection: Selection?
    private var lastBookmarkRequest = 0
    private var appliedNoteIDs: Set<String> = []
    private var lastSettings: ReadingSettings?

    private let decorationGroup: DecorationGroup = "annotation"

    /// Snapshot of what the web view actually looks like on screen. Used to
    /// tell "the navigator never mounted a web view" apart from "it mounted one
    /// but it stayed transparent" when the reading page comes out blank.
    func debugSnapshot() -> String {
        guard let root = controller?.view else { return "navigator 未挂载" }
        var lines: [String] = []
        lines.append("容器: \(Int(root.bounds.width))x\(Int(root.bounds.height))")
        lines.append("子视图: \(root.subviews.count)")
        var webViews: [WKWebView] = []
        func walk(_ view: UIView) {
            if let web = view as? WKWebView { webViews.append(web) }
            view.subviews.forEach(walk)
        }
        walk(root)
        lines.append("WebView: \(webViews.count)")
        for web in webViews.prefix(2) {
            let b = web.bounds
            let scroll = web.scrollView
            lines.append("  frame \(Int(b.width))x\(Int(b.height)) alpha=\(String(format: "%.2f", web.alpha)) hidden=\(web.isHidden)")
            lines.append("  scroll \(Int(scroll.contentSize.width))x\(Int(scroll.contentSize.height)) zoom=\(String(format: "%.2f", scroll.zoomScale))")
            lines.append("  loaded=\(!web.isLoading) progress=\(String(format: "%.2f", web.estimatedProgress))")
        }
        return lines.joined(separator: "\n")
    }

    /// The navigator view controller that `NavigatorHostController` embeds.
    private(set) var controller: UIViewController?

    init(model: ReaderViewModel) {
        self.model = model
        super.init()
    }

    private var navigator: (UIViewController & VisualNavigator & SelectableNavigator)? {
        if let epubNavigator { return epubNavigator }
        if let pdfNavigator { return pdfNavigator }
        return nil
    }

    // MARK: Building

    /// Builds the navigator for `model.publication`. Throws on failure so the
    /// caller can surface the reason instead of showing a blank page.
    func build() throws {
        guard controller == nil, let model, let publication = model.publication else { return }
        lastSettings = model.storeSettings

        if publication.conforms(to: .epub) || publication.conforms(to: .divina) {
            let config = EPUBNavigatorViewController.Configuration(
                preferences: makePreferences(model.storeSettings),
                editingActions: makeEditingActions(),
                contentInset: [
                    .compact: (top: 24, bottom: 28),
                    .regular: (top: 40, bottom: 44),
                ]
            )
            let epub = try EPUBNavigatorViewController(
                publication: publication,
                initialLocation: model.initialLocator,
                config: config
            )
            epub.delegate = self
            epubNavigator = epub
            controller = epub
            epub.observeDecorationInteractions(inGroup: decorationGroup) { [weak self] event in
                guard let self, let model = self.model else { return }
                guard let note = model.notes.first(where: { $0.key == event.decoration.id }) else { return }
                let rect = event.rect
                Task { @MainActor in self.onHighlightTap?(note, rect) }
            }
        } else {
            let pdf = try PDFNavigatorViewController(
                publication: publication,
                initialLocation: model.initialLocator,
                config: PDFNavigatorViewController.Configuration(
                    editingActions: makeEditingActions()
                ),
                delegate: self
            )
            pdfNavigator = pdf
            controller = pdf
        }

        applyPageTurnStyle(current: model.storeSettings)
        refreshDecorations()
    }

    // MARK: Preferences

    private func makePreferences(_ settings: ReadingSettings) -> EPUBPreferences {
        let theme = settings.theme
        let fontFamily: FontFamily? = settings.fontFamilyKey == "system"
            ? nil
            : FontFamily(stringLiteral: FontChoice.choice(for: settings.fontFamilyKey).readiumName ?? "serif")

        return EPUBPreferences(
            backgroundColor: ReadiumNavigator.Color(uiColor: UIColor(theme.backgroundColor)),
            columnCount: .one,
            fontFamily: fontFamily,
            fontSize: settings.readiumFontSize,
            hyphens: false,
            letterSpacing: settings.letterSpacing,
            lineHeight: settings.lineHeight,
            paragraphSpacing: settings.paragraphSpacing,
            publisherStyles: false,
            scroll: settings.pageTurnStyle == .scroll,
            textAlign: settings.textAlignment == .justify ? .justify : .start,
            textColor: ReadiumNavigator.Color(uiColor: UIColor(theme.textColor)),
            theme: readiumTheme(theme)
        )
    }

    private func readiumTheme(_ theme: ReaderTheme) -> ReadiumNavigator.Theme {
        switch theme {
        case .dark: return .dark
        case .sepia: return .sepia
        case .light: return .light
        }
    }

    private func makeEditingActions() -> [EditingAction] {
        [
            EditingAction(title: "划线", action: #selector(NavigatorHostController.handleHighlightAction)),
            EditingAction(title: "写想法", action: #selector(NavigatorHostController.handleNoteAction)),
            .lookup,
            .share,
        ]
    }

    /// Re-applies preferences when the user changes typography in the settings sheet.
    func reloadIfSettingsChanged() {
        guard let model, let epubNavigator, let previous = lastSettings else { return }
        let current = model.storeSettings
        guard current != previous else { return }
        let styleChanged = current.pageTurnStyle != previous.pageTurnStyle
        lastSettings = current
        epubNavigator.submitPreferences(makePreferences(current))
        if styleChanged {
            applyPageTurnStyle(current: current)
        }
    }

    private func applyPageTurnStyle(current: ReadingSettings) {
        guard let navigator else { return }
        edgeAdapter = nil
        guard current.pageTurnStyle != .scroll else { return }
        let adapter = DirectionalNavigationAdapter(
            pointerPolicy: DirectionalNavigationAdapter.PointerPolicy(
                types: [.touch],
                edges: .horizontal,
                ignoreWhileScrolling: true,
                minimumHorizontalEdgeSize: 60,
                horizontalEdgeThresholdPercent: 0.28
            ),
            animatedTransition: current.pageTurnStyle != .none
        )
        adapter.bind(to: navigator)
        edgeAdapter = adapter
    }

    // MARK: Intents from SwiftUI

    func applyPendingIntents() {
        guard let model, let navigator else { return }

        if let locator = model.pendingChapterLocator {
            model.pendingChapterLocator = nil
            Task { await navigator.go(to: locator, options: .animated) }
        }
        if let progression = model.pendingProgression {
            model.pendingProgression = nil
            if let publication = model.publication {
                Task {
                    if let locator = await publication.locate(progression: progression) {
                        await navigator.go(to: locator, options: NavigatorGoOptions())
                    }
                }
            }
        }
        let noteIDs = Set(model.notes.map(\.key))
        if noteIDs != appliedNoteIDs {
            refreshDecorations()
        }
        if model.bookmarkRequestID != lastBookmarkRequest {
            lastBookmarkRequest = model.bookmarkRequestID
            createBookmark()
        }
    }

    private func createBookmark() {
        guard let model, let navigator else { return }
        let locator = navigator.currentLocation
        let title = model.currentChapterTitle.isEmpty ? "书签" : model.currentChapterTitle
        Task { try? await model.addBookmark(locator: locator, label: title) }
    }

    // MARK: Decorations

    private func refreshDecorations() {
        guard let model else { return }
        appliedNoteIDs = Set(model.notes.map(\.key))
        guard let epubNavigator else { return }

        var decorations: [Decoration] = []
        for note in model.notes {
            guard let locator = model.locator(fromStorage: note.cfi) else { continue }
            let color = HighlightColor.from(koodoValue: note.color)
            let isUnderline = note.styleType == "underline" || note.styleType == "strikethrough"
            let style: Decoration.Style = isUnderline
                ? .underline(tint: color.tint)
                : .highlight(tint: color.tint)
            decorations.append(Decoration(id: note.key, locator: locator, style: style))
        }
        epubNavigator.apply(decorations: decorations, in: decorationGroup)
    }

    // MARK: Selection actions

    /// Called by `NavigatorHostController` when the selection menu's
    /// "划线" item is tapped.
    func triggerHighlight() {
        guard let model, let selection = lastSelection else { return }
        let text = selection.locator.text.highlight ?? ""
        onSelectionAction?(.highlight(model.storeSettings.lastHighlightColor), selection.locator, text)
        navigator?.clearSelection()
    }

    /// Called by `NavigatorHostController` when the selection menu's
    /// "写想法" item is tapped.
    func triggerNote() {
        guard let selection = lastSelection else { return }
        let text = selection.locator.text.highlight ?? ""
        onSelectionAction?(.note, selection.locator, text)
        navigator?.clearSelection()
    }
}

// MARK: - Delegates

extension PublicationNavigator: EPUBNavigatorDelegate, PDFNavigatorDelegate {
    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        guard let model else { return }
        model.publicationLocation = locator
        model.markContentReady()
        model.handleLocationChange(locator)
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        // Non-fatal: the copy guard is the only case today.
    }

    func navigator(_ navigator: VisualNavigator, didTapAt point: CGPoint) {
        guard let model else { return }
        // Measure against the navigator's own view: this host no longer wraps
        // the navigator in a container controller.
        let width = navigator.view?.bounds.width ?? 0
        guard width > 0 else { return }
        if model.storeSettings.pageTurnStyle == .scroll {
            onTapCenter?()
            return
        }
        let ratio = point.x / width
        if ratio < 0.28 {
            Task { await navigator.goLeft(options: .animated) }
        } else if ratio > 0.72 {
            Task { await navigator.goRight(options: .animated) }
        } else {
            onTapCenter?()
        }
    }

    func navigator(_ navigator: SelectableNavigator, shouldShowMenuForSelection selection: Selection) -> Bool {
        lastSelection = selection
        return true
    }

    func navigator(_ navigator: SelectableNavigator, canPerformAction action: EditingAction, for selection: Selection) -> Bool {
        lastSelection = selection
        return true
    }

    func navigator(_ navigator: VisualNavigator, shouldNavigateToLink link: ReadiumShared.Link) -> Bool {
        let isRemote = link.href.hasPrefix("http://") || link.href.hasPrefix("https://")
        if isRemote, link.mediaType?.isHTML != true, let url = URL(string: link.href) {
            UIApplication.shared.open(url)
            return false
        }
        return true
    }
}

// MARK: - SwiftUI host

/// Bridges Readium's navigator into SwiftUI.
///
/// This is a thin container rather than the navigator itself for two reasons:
///
/// * `EditingAction` dispatches its selector through the responder chain, and
///   the documented place to implement it is "the `UIViewController` wrapping
///   the navigator". A plain `NSObject` delegate would never be reached, so the
///   highlight/note menu items would silently do nothing.
/// * The navigator is pinned with Auto Layout constraints instead of a manual
///   `frame`. Hand-positioning it produced a zero-sized web view and a blank
///   page.
struct PublicationNavigatorHost: UIViewControllerRepresentable {
    let navigator: PublicationNavigator

    /// Called when the user taps the middle of the page (toggle chrome).
    let onTapCenter: () -> Void
    /// Called when a custom selection action fires.
    let onSelectionAction: (SelectionAction, Locator, String) -> Void
    /// Called when a highlight decoration is tapped.
    let onHighlightTap: (NoteRecord, CGRect?) -> Void

    func makeUIViewController(context: Context) -> NavigatorHostController {
        bindCallbacks()
        return NavigatorHostController(publicationNavigator: navigator)
    }

    func updateUIViewController(_ controller: NavigatorHostController, context: Context) {
        bindCallbacks()
        navigator.applyPendingIntents()
        navigator.reloadIfSettingsChanged()
    }

    private func bindCallbacks() {
        navigator.onTapCenter = onTapCenter
        navigator.onSelectionAction = onSelectionAction
        navigator.onHighlightTap = onHighlightTap
    }
}

/// Hosts the navigator view controller and implements the custom editing
/// action selectors, which reach us through the responder chain.
final class NavigatorHostController: UIViewController {
    private let publicationNavigator: PublicationNavigator

    init(publicationNavigator: PublicationNavigator) {
        self.publicationNavigator = publicationNavigator
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        guard let navigator = publicationNavigator.controller else { return }
        addChild(navigator)
        navigator.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navigator.view)
        NSLayoutConstraint.activate([
            navigator.view.topAnchor.constraint(equalTo: view.topAnchor),
            navigator.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navigator.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            navigator.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        navigator.didMove(toParent: self)
    }

    // `canBecomeFirstResponder` is irrelevant here: the menu actions are
    // resolved by walking up from the navigator's web view to this controller.
    override var canBecomeFirstResponder: Bool { true }

    @objc fileprivate func handleHighlightAction() {
        publicationNavigator.triggerHighlight()
    }

    @objc fileprivate func handleNoteAction() {
        publicationNavigator.triggerNote()
    }
}
