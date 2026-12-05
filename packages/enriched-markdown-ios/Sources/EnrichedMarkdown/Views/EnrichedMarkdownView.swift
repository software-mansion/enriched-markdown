import UIKit

/// A UIKit view that renders Markdown: the UIKit counterpart of
/// `EnrichedMarkdownText`, on the same renderer and text view.
///
/// The view sizes itself: its `intrinsicContentSize` is the rendered height
/// at its width, so constraints, stack views, self-sizing table and
/// collection view cells, and `sizeThatFits(_:)` all work without host code.
/// Small documents render on the main thread the first time a size is
/// needed, so the first layout already has the right height; so do documents
/// of up to 2 KB measured while the view is empty, as in a new or
/// reused cell. Larger ones render in the background: until they land the
/// view keeps its last height, then it invalidates its size (and its
/// enclosing cell's) and calls `onContentSizeChange`.
///
/// The height depends on the width, so the view needs one to report a
/// height: its own, a sized ancestor's, or one passed to `sizeThatFits(_:)`.
/// A view that has none of these, such as one measured offscreen with
/// `systemLayoutSizeFitting(_:)` before it is added to a sized superview,
/// has no intrinsic height. Measure it with `sizeThatFits(_:)` at the target
/// width instead, as you would set `preferredMaxLayoutWidth` on a label.
///
/// Property changes are batched: several setters in one run loop turn cost
/// one render.
///
/// ## Content
///
/// `markdown` is the input. Setting it:
/// - to blank text (empty or whitespace only) clears the view at once;
/// - to the current `renderedMarkdown` (the document with its task toggles)
///   does nothing, so a host that stores toggled text and sends it back
///   neither re-renders nor loses revealed spoilers;
/// - to anything else starts a new document: toggles and revealed spoilers
///   are forgotten, and the old text stays on screen until the new render
///   replaces it. Taps on tasks and spoilers are ignored meanwhile.
///
/// The `markdown` getter returns the text that started the current document,
/// not the value last set: after sending back toggled text, it still returns
/// the original. `renderedMarkdown` is the current document with its
/// toggles. While a new document renders, the previous one stays on screen
/// although both properties already describe the new one.
///
/// For cell reuse, set `markdown = ""` in `prepareForReuse()`, then configure.
///
/// ## Traits, tint and direction
///
/// Themes resolve against the view's own `traitCollection` (colour scheme,
/// Dynamic Type, contrast, legibility weight), its `tintColor` and its
/// effective layout direction, where SwiftUI reads `colorScheme`,
/// `dynamicTypeSize`, `.tint` and `layoutDirection`. The view renders again
/// when any of them changes in a way that changes the result, including when
/// it moves into a window with other traits than it was configured with.
/// `semanticContentAttribute` sets the view's layout direction, which
/// decides the direction of paragraphs without strong text (numbers,
/// punctuation) under `writingDirection = .firstStrong`. Under `.natural`
/// and the explicit directions it changes nothing in the text.
///
/// After the view has been in a window, it follows changes only while in
/// one: detached, it keeps what it showed, and compares again when it is
/// attached. A view that has never been in a window follows its own
/// `tintColor`, `overrideUserInterfaceStyle` and `semanticContentAttribute`,
/// so it can be measured before it is attached.
///
/// Theme colours given as `.tint` follow the view's tint, except while it
/// is dimmed: an alert or a sheet doesn't re-render the document. A trait
/// change while dimmed still renders, with the dimmed tint, and undimming
/// brings the real tint back. `Color.accentColor`
/// is the app's accent colour and doesn't follow the view's tint.
///
/// ## LaTeX and syntax highlighting
///
/// `enableLaTeX(accessibilityLabel:)` (from `EnrichedMarkdownLaTeX`) and
/// `enableSyntaxHighlighting()` (from `EnrichedMarkdownSyntaxHighlighting`)
/// turn them on, like the `.markdownLaTeX` and `.markdownSyntaxHighlighting`
/// modifiers. Their default themes sit directly above
/// `MarkdownTheme.default`, below every layer in `themes`. A call that
/// changes nothing renders nothing, so a bridge can call them on every
/// update; only the closure form of `enableLaTeX(accessibilityLabel:)`
/// always renders, since closures can't be compared.
@MainActor
public final class EnrichedMarkdownView: UIView {
    // MARK: Content

    /// The text that started the current document. See "Content" above for
    /// what setting it does.
    public var markdown: String {
        get { baseMarkdown }
        set { setMarkdown(newValue) }
    }

    /// The Markdown flavour and extensions to parse with, as passed to
    /// `EnrichedMarkdownText(_:options:)`. A change renders again.
    public var parsingOptions: MarkdownParsingOptions = .commonMark {
        didSet { if parsingOptions != oldValue { setNeedsRender() } }
    }

    /// `markdown` with the task toggles applied since, updated at once on a
    /// toggle. Sending it back as `markdown` does nothing. It describes the
    /// current document, which may still be rendering; see "Content" above.
    public internal(set) var renderedMarkdown: String = ""

    // MARK: Appearance

    /// The app's theme layers, later layers overriding earlier ones, above
    /// `MarkdownTheme.default` when `usesDefaultTheme` is true.
    public var themes: [MarkdownTheme] = [] {
        didSet { setNeedsRender() }
    }

    /// The top theme layer. Setting it replaces `themes` with just this one
    /// (or none, for nil).
    public var theme: MarkdownTheme? {
        get { themes.last }
        set { themes = newValue.map { [$0] } ?? [] }
    }

    /// Whether `MarkdownTheme.default` is the bottom layer. False leaves the
    /// unthemed baseline below `themes`, as a SwiftUI host does when it
    /// replaces `markdownThemeLayers`.
    public var usesDefaultTheme: Bool = true {
        didSet { if usesDefaultTheme != oldValue { setNeedsRender() } }
    }

    /// How each paragraph's direction is chosen, as
    /// `markdownWritingDirection(_:)` sets it in SwiftUI. A change renders
    /// again.
    public var writingDirection: MarkdownWritingDirection = .firstStrong {
        didSet { if writingDirection != oldValue { setNeedsRender() } }
    }

    /// Whether code blocks wrap or scroll sideways, as
    /// `markdownCodeBlockLayout(_:)` sets it in SwiftUI. A change renders
    /// again.
    public var codeBlockLayout: MarkdownCodeBlockLayout = .wrapping {
        didSet { if codeBlockLayout != oldValue { setNeedsRender() } }
    }

    /// The titles shown on admonitions (`> [!NOTE]` and the like), as
    /// `markdownAdmonitionTitles(_:)` sets them in SwiftUI. A change renders
    /// again.
    public var admonitionTitles: MarkdownAdmonitionTitles = .default {
        didSet { if admonitionTitles != oldValue { setNeedsRender() } }
    }

    /// What covers a concealed spoiler until it is tapped, as
    /// `markdownSpoilerOverlay(_:)` sets it in SwiftUI. Particles by default.
    /// A change applies without a render.
    public var spoilerOverlay: any SpoilerOverlayProvider = ParticleSpoilerOverlayProvider() {
        didSet { textView.spoilerOverlayProvider = spoilerOverlay }
    }

    /// Whether the last block keeps its bottom margin.
    public var isBottomMarginEnabled: Bool = false {
        didSet {
            guard isBottomMarginEnabled != oldValue else { return }
            textView.isBottomMarginEnabled = isBottomMarginEnabled
            contentSizeMayHaveChanged()
        }
    }

    /// HTTP headers sent with every remote image request (an authorization
    /// token, say), as `markdownImageRequestHeaders(_:)` sets them in
    /// SwiftUI. A change renders again.
    public var imageRequestHeaders: [String: String] = [:] {
        didSet { if imageRequestHeaders != oldValue { setNeedsRender() } }
    }

    /// The VoiceOver labels for list bullets, ordered items and checked and
    /// unchecked tasks, as `markdownAccessibilityLabels(_:)` sets them in
    /// SwiftUI.
    /// A change applies without a render.
    public var accessibilityLabels: MarkdownAccessibilityLabels = .default {
        didSet { textView.accessibilityLabels = accessibilityLabels }
    }

    /// The selection highlight and handles. nil inherits the view's
    /// `tintColor`, so the tint colours the selection too. Link colours come
    /// from the theme, not from this.
    public var selectionColor: UIColor? {
        didSet { textView.tintColor = selectionColor }
    }

    // MARK: Interaction

    /// Whether text can be selected. Links stay tappable either way.
    public var isSelectable: Bool = true {
        didSet { textView.isSelectionEnabled = isSelectable }
    }

    /// The edit menu's extra items (Copy as Markdown, with its label, and
    /// Copy Image URL), as `markdownSelectionMenu(_:)` sets them in SwiftUI.
    public var selectionMenu = MarkdownSelectionMenu() {
        didSet { textViewDelegate.menuBuilder.config = selectionMenu }
    }

    /// Whether a tap on a task item's checkbox toggles it.
    public var isTaskListItemToggleEnabled: Bool = true {
        didSet { if isTaskListItemToggleEnabled != oldValue { updateTapHandlers() } }
    }

    // MARK: Events

    /// Called on a link tap. nil lets the system open the link. Long-presses
    /// go to `onLinkLongPress` only.
    public var onLinkPress: ((URL) -> Void)? {
        didSet { updateLinkHandlers() }
    }

    /// Called on a link long-press. nil shows the system link menu.
    public var onLinkLongPress: ((URL) -> Void)? {
        didSet { updateLinkHandlers() }
    }

    /// Called after a task item was toggled, with its new state.
    public var onTaskListItemToggle: ((TaskListItemToggle) -> Void)?

    /// Called after a code block's copy button put its code on the pasteboard.
    public var onCodeBlockCopy: ((CodeBlockCopy) -> Void)? {
        didSet { textView.onCodeBlockCopy = onCodeBlockCopy }
    }

    /// Called when the view's height changed for a reason the host can't
    /// see: a background render landing, an image loading. At most once per
    /// run loop turn, and only for a change of more than half a point. A
    /// self-sizing table or collection view cell resizes without it; a host
    /// that turned `selfSizingInvalidation` off calls
    /// `performBatchUpdates(nil)` or `invalidateLayout()` from here.
    public var onContentSizeChange: ((CGSize) -> Void)?

    // MARK: Plugins

    /// The optional modules' plugins, in the order they were enabled.
    package internal(set) var renderPlugins: [any MarkdownRenderPlugin] = []

    /// What each enabled plugin was configured with, by plugin type, so a
    /// module can tell a repeat call from a change. A setting that can't be
    /// compared (a closure) is a fresh `UUID`, equal to nothing else.
    package internal(set) var renderPluginSettings: [ObjectIdentifier: AnyHashable] = [:]

    /// Each enabled plugin's cap on the first-measurement sync limit, if it
    /// set one; see `installRenderPlugin(_:settings:firstMeasureLimitBytes:)`.
    var renderPluginFirstMeasureLimits: [ObjectIdentifier: Int] = [:]

    /// `renderPluginIdentity` of the running render and of the shown one.
    /// Render inputs compare plugins by type only, so these tell a new
    /// setting for an enabled plugin apart, and a change back from none.
    var inFlightPluginIdentity: RenderPluginIdentity?
    var appliedPluginIdentity: RenderPluginIdentity?

    // MARK: Internal state

    let textView = MarkdownTextView()
    let textViewDelegate = MarkdownTextViewDelegate()
    let controller = MarkdownRenderController()

    /// What `markdown` returns: the text that started the current document.
    var baseMarkdown = ""

    /// A property changed since the last render was started.
    var needsRender = false
    var isFlushScheduled = false
    var isSizeCheckScheduled = false

    /// The inputs of the render running now (scheduled in the background, or
    /// synchronous while it runs), and of the last one shown.
    var inFlightInputs: MarkdownRenderInputs?
    var lastAppliedInputs: MarkdownRenderInputs?

    /// A new document is set but its render isn't shown yet.
    var isAwaitingNewDocument = false {
        didSet { if isAwaitingNewDocument != oldValue { updateTapHandlers() } }
    }

    /// Why a synchronous render is running, if one is.
    var renderTrigger: RenderTrigger?

    /// The height the host last saw for new content: from the size request
    /// that rendered it, or from `onContentSizeChange`.
    var knownHeight: CGFloat?
    /// The width of the last `sizeThatFits(_:)` request, for a view that has
    /// no width of its own.
    var lastRequestedWidth: CGFloat?
    var lastLayoutWidth: CGFloat = 0

    /// Documents up to this many UTF-8 bytes render on the main thread;
    /// larger ones render in the background.
    var syncRenderThresholdBytes = EnrichedMarkdownView.defaultSyncRenderThresholdBytes
    /// The limit for a measurement of an empty view; see
    /// `defaultFirstMeasureSyncThresholdBytes`.
    var firstMeasureSyncThresholdBytes = EnrichedMarkdownView.defaultFirstMeasureSyncThresholdBytes

    /// Where a link goes when there's no `onLinkPress`, for the paths the
    /// text view delegate doesn't cover: table-cell links and VoiceOver.
    var urlOpener: (URL) -> Void = { UIApplication.shared.open($0) } {
        didSet { updateLinkHandlers() }
    }

    /// Renders started, on the main thread and in the background.
    var syncRenderCount = 0
    var asyncRenderCount = 0
    /// Trait changes delivered to the view, rendering or not.
    var traitChangeCount = 0

    /// Off-window after this, the view waits for the next window instead
    /// of following the tint and traits it may have lost.
    var hasBeenInWindow = false
    /// What the view resolved while its tint is dimmed; see
    /// `resolutionMayHaveChanged()`.
    var dimmedResolution: Resolution?
    /// Between `willMove(toWindow:)` with a window and `didMoveToWindow()`.
    var isAttachingToWindow = false

    // MARK: Initialisers

    override public init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    /// A view showing `markdown`, parsed with `options`. Like setting the
    /// properties, it renders nothing yet: the document renders when the
    /// view is first measured or laid out, or on the next run loop turn.
    public convenience init(markdown: String, options: MarkdownParsingOptions = .commonMark) {
        self.init(frame: .zero)
        parsingOptions = options
        self.markdown = markdown
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    // MARK: Sizing

    /// Renders any pending change now, on the main thread, whatever the
    /// document's size, and replaces a background render still in flight.
    /// Afterwards `sizeThatFits(_:)` and `intrinsicContentSize` describe the
    /// current `markdown`, and `onContentSizeChange` isn't called for it.
    ///
    /// Use it where the exact height is needed before the next run loop
    /// turn: snapshot tests, drawing into an image or PDF, filling a height
    /// cache. Don't call it for every chunk of streamed text or from
    /// `tableView(_:cellForRowAt:)` while scrolling: the cost grows with the
    /// document (a few milliseconds per kilobyte, more with LaTeX) and blocks
    /// the main thread.
    ///
    /// Remote images still load later and can change the height;
    /// `onContentSizeChange` reports that.
    public func renderIfNeeded() {
        if #available(iOS 17.0, *) {
            updateTraitsIfNeeded()
        }
        guard needsRender || inFlightInputs != nil else { return }
        renderPendingChange(.measurement, forcesSynchronous: true)
        // The measurement trigger skipped the text view's own invalidation;
        // a host under Auto Layout still has to measure the new text.
        invalidateIntrinsicContentSize()
        invalidateEnclosingCell()
        if let width = layoutWidth {
            knownHeight = shownHeight(forWidth: width)
        } else {
            // No width to measure at: whatever the host held was for the
            // previous content, and its next measurement is the baseline.
            knownHeight = nil
        }
    }

    override public func sizeThatFits(_ size: CGSize) -> CGSize {
        if #available(iOS 17.0, *) {
            // A trait override set just now reaches `traitCollection` only at
            // the next layout pass; deliver it first, so this measurement
            // renders with it instead of reporting the old height.
            updateTraitsIfNeeded()
        }
        // Zero, infinite or huge widths (`greatestFiniteMagnitude`) mean
        // "unconstrained": measure at the layout width, else at the text's
        // own width, and don't remember them as the host's width.
        let proposed = size.width > 0 && size.width < Self.unconstrainedWidth ? size.width : nil
        if let proposed { lastRequestedWidth = proposed }
        guard let width = proposed ?? layoutWidth else {
            renderPendingChange(.measurement)
            guard controller.attributedText.length > 0 else { return .zero }
            return textView.sizeThatFits(CGSize(width: Self.unconstrainedWidth, height: .greatestFiniteMagnitude))
        }
        return CGSize(width: width, height: measuredHeight(forWidth: width))
    }

    override public var intrinsicContentSize: CGSize {
        guard let width = layoutWidth else {
            return CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
        }
        return CGSize(width: UIView.noIntrinsicMetric, height: measuredHeight(forWidth: width))
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        renderPendingChange(.layout)
        if textView.frame != bounds {
            textView.frame = bounds
            // The text view reconciles its spoiler overlays and decoration
            // tiles in its own layout pass. A frame change inside an animated
            // layout, as in a rotation, doesn't always schedule that pass, so
            // the overlays would stay where the old width put them.
            textView.setNeedsLayout()
        }
        if bounds.width != lastLayoutWidth {
            let previousWidth = lastLayoutWidth
            lastLayoutWidth = bounds.width
            if heightMayDifferFromKnown() {
                invalidateIntrinsicContentSize()
                invalidateEnclosingCell()
            }
            layoutWidthDidChange(from: previousWidth)
        }
    }
}
