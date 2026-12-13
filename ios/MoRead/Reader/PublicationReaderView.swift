import ReadiumNavigator
import ReadiumShared
import SwiftUI
import UIKit

/// Actions triggered from the text selection menu.
enum SelectionAction {
    case highlight(HighlightColor)
    case note
}

/// Wraps Readium's `EPUBNavigatorViewController` / `PDFNavigatorViewController`
/// in SwiftUI and translates Readium events into the app's view model.
struct PublicationReaderView: UIViewControllerRepresentable {
    @ObservedObject var model: ReaderViewModel
    @ObservedObject var store: AppStore

    /// Called when the user taps the middle of the page (toggle chrome).
    let onTapCenter: () -> Void
    /// Called when a custom selection action fires.
    let onSelectionAction: (SelectionAction, Locator, String) -> Void
    /// Called when a highlight decoration is tapped.
    let onHighlightTap: (NoteRecord, CGRect?) -> Void

    func makeUIViewController(context: Context) -> NavigatorContainerController {
        let controller = NavigatorContainerController()
        controller.model = model
        controller.store = store
        controller.onTapCenter = onTapCenter
        controller.onSelectionAction = onSelectionAction
        controller.onHighlightTap = onHighlightTap
        return controller
    }

    func updateUIViewController(_ controller: NavigatorContainerController, context: Context) {
        controller.onTapCenter = onTapCenter
        controller.onSelectionAction = onSelectionAction
        controller.onHighlightTap = onHighlightTap
        controller.applyPendingIntents()
        controller.reloadIfSettingsChanged()
    }
}

// MARK: - Container controller

/// Hosts the Readium navigator and acts as its delegate.
final class NavigatorContainerController: UIViewController {
    var model: ReaderViewModel?
    var store: AppStore?
    var onTapCenter: (() -> Void)?
    var onSelectionAction: ((SelectionAction, Locator, String) -> Void)?
    var onHighlightTap: ((NoteRecord, CGRect?) -> Void)?

    private var epubNavigator: EPUBNavigatorViewController?
    private var pdfNavigator: PDFNavigatorViewController?
    private var navigator: (UIViewController & VisualNavigator & SelectableNavigator)?
    private var edgeAdapter: DirectionalNavigationAdapter?
    private var lastSelection: Selection?
    private var didBuild = false
    private var lastBookmarkRequest = 0
    private var appliedNoteIDs: Set<String> = []
    private var lastSettings: ReadingSettings?

    private let decorationGroup: DecorationGroup = "annotation"

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        buildIfNeeded()
    }

    private func buildIfNeeded() {
        guard !didBuild, let model, let publication = model.publication else { return }
        didBuild = true
        lastSettings = model.storeSettings

        do {
            if publication.conforms(to: .epub) || publication.conforms(to: .divina) {
                let config = EPUBNavigatorViewController.Configuration(
                    preferences: makePreferences(model.storeSettings),
                    editingActions: makeEditingActions(),
                    contentInset: [
                        .compact: (top: 24, bottom: 28),
                        .regular: (top: 40, bottom: 44),
                    ]
                )
                let controller = try EPUBNavigatorViewController(
                    publication: publication,
                    initialLocation: model.initialLocator,
                    config: config
                )
                controller.delegate = self
                epubNavigator = controller
                navigator = controller
                attach(controller)
                controller.observeDecorationInteractions(inGroup: decorationGroup) { [weak self] event in
                    guard let self, let model = self.model else { return }
                    guard let note = model.notes.first(where: { $0.key == event.decoration.id }) else { return }
                    let rect = event.rect
                    Task { @MainActor in self.onHighlightTap?(note, rect) }
                }
            } else {
                let controller = try PDFNavigatorViewController(
                    publication: publication,
                    initialLocation: model.initialLocator,
                    config: PDFNavigatorViewController.Configuration(
                        editingActions: makeEditingActions()
                    ),
                    delegate: self
                )
                pdfNavigator = controller
                navigator = controller
                attach(controller)
            }
            applyPageTurnStyle(current: model.storeSettings)
            refreshDecorations()
        } catch {
            model.loadError = error.localizedDescription
        }
    }

    private func attach(_ controller: UIViewController) {
        addChild(controller)
        controller.view.frame = view.bounds
        controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(controller.view)
        controller.didMove(toParent: self)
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
            fontSize: settings.fontSize,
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
            EditingAction(title: "划线", action: #selector(handleHighlightAction)),
            EditingAction(title: "写想法", action: #selector(handleNoteAction)),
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

    @objc private func handleHighlightAction() {
        guard let selection = lastSelection else { return }
        let text = selection.locator.text.highlight ?? ""
        onSelectionAction?(.highlight(model?.storeSettings.lastHighlightColor ?? .yellow), selection.locator, text)
        (navigator as? SelectableNavigator)?.clearSelection()
    }

    @objc private func handleNoteAction() {
        guard let selection = lastSelection else { return }
        let text = selection.locator.text.highlight ?? ""
        onSelectionAction?(.note, selection.locator, text)
        (navigator as? SelectableNavigator)?.clearSelection()
    }
}

// MARK: - Delegates

extension NavigatorContainerController: EPUBNavigatorDelegate, PDFNavigatorDelegate {
    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        guard let model else { return }
        model.publicationLocation = locator
        model.handleLocationChange(locator)
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        // Non-fatal: the copy guard is the only case today.
    }

    func navigator(_ navigator: VisualNavigator, didTapAt point: CGPoint) {
        guard let model else { return }
        let width = view.bounds.width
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
