import SwiftUI
import UIKit

extension EnrichedMarkdownView {
    /// The spike's limit: half the largest table-heavy document that renders
    /// in under 4 ms on the simulator in a Release build. Tables are the
    /// slowest content per byte, so prose and code stay well inside it.
    ///
    /// Re-measured with LaTeX and highlighting on: tables still set it.
    /// Warm, math renders and applies in about 0.6 ms at 424 bytes and
    /// highlighted code in about 0.4 ms at 654. The first render after
    /// launch pays a fixed one-time cost (about 18 ms for RaTeX, 6 ms for
    /// the grammars) whatever the size, so a lower limit wouldn't avoid it.
    static let defaultSyncRenderThresholdBytes = 384

    /// A higher limit for the first measurement of an empty view, as in a
    /// new or reused cell. Rendering in the background there would size every
    /// cell as empty, so a table would build far more cells than fit and
    /// then shift as each render landed. Tables, the slowest content per
    /// byte, render in about 2 µs a byte on the simulator, so this is a
    /// one-off main-thread cost of about 4 ms per empty cell at most. Above
    /// it, the first measurement is 0 and the height follows when the
    /// render lands. Plugins that cost more per byte lower it while enabled:
    /// LaTeX with formulas that miss its cache takes about 6 µs a byte
    /// (12 ms at 2 KB, Release, simulator), so it caps the limit at 640.
    static let defaultFirstMeasureSyncThresholdBytes = 2048

    /// What started a synchronous render.
    enum RenderTrigger {
        /// The batched flush on the run loop turn after a setter.
        case runLoop
        /// `sizeThatFits(_:)` or `intrinsicContentSize`: the caller is
        /// measuring, so the result needs no invalidation or callback.
        case measurement
        /// `layoutSubviews`: no invalidation, which would lay out again, but
        /// the host may not have measured the new text, so the size callback
        /// still runs.
        case layout
    }

    func setUp() {
        textView.translatesAutoresizingMaskIntoConstraints = true
        textView.delegate = textViewDelegate
        textView.spoilerOverlayProvider = spoilerOverlay
        textView.onLayoutInvalidated = { [weak self] in
            self?.textLayoutDidInvalidate()
        }
        addSubview(textView)
        controller.onUpdate = { [weak self] update in
            self?.show(update)
        }
        updateLinkHandlers()
        updateTapHandlers()
        registerForResolutionChanges()
    }

    // MARK: - Content rules

    func setMarkdown(_ newValue: String) {
        if MarkdownRenderController.isBlank(newValue) {
            baseMarkdown = ""
            renderedMarkdown = ""
            needsRender = false
            inFlightInputs = nil
            lastAppliedInputs = nil
            isAwaitingNewDocument = false
            controller.renderNow(MarkdownRenderInputs(markdown: "", config: textView.styleConfig))
            return
        }
        guard newValue != renderedMarkdown else { return }
        controller.reset()
        inFlightInputs = nil
        lastAppliedInputs = nil
        baseMarkdown = newValue
        renderedMarkdown = newValue
        isAwaitingNewDocument = true
        setNeedsRender()
    }

    // MARK: - Scheduling

    /// Marks the view dirty: the change renders on the next run loop turn,
    /// or sooner when a size is requested first.
    func setNeedsRender() {
        needsRender = true
        dropRunningRenderIfStale()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        invalidateEnclosingCell()
        guard !isFlushScheduled else { return }
        isFlushScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isFlushScheduled = false
            renderPendingChange(.runLoop)
        }
    }

    /// Drops a running render whose inputs no longer match what the view
    /// would render now. Its completion may already be queued on the main
    /// thread, ahead of the flush that renders the change, and would show
    /// the old state until the replacement lands.
    ///
    /// The cost: a change and its undo within one run loop turn, made while
    /// a render runs, restart that render, although it already matched the
    /// final state. The shown pixels are never wrong; the new content just
    /// arrives one render later.
    func dropRunningRenderIfStale() {
        guard let running = inFlightInputs, runningRenderIsStale(running) else { return }
        dropRunningRender()
    }

    func runningRenderIsStale(_ running: MarkdownRenderInputs) -> Bool {
        // Traits not yet delivered reach the trait handlers, which compare
        // again: resolving here must not deliver them.
        // Plugin settings (a LaTeX label, say) live in the identity, not in
        // the inputs, which compare plugins by type only.
        renderPluginIdentity != inFlightPluginIdentity || resolvedInputs(updatingTraits: false) != running
    }

    /// A size check that ran while the render was in flight waited for it to
    /// land. When nothing replaces it (a change back to what is shown) no
    /// render reports, so the check runs again.
    func dropRunningRender() {
        controller.invalidate()
        inFlightInputs = nil
        scheduleSizeCheck()
    }

    /// The inputs a render would use now, resolved against the view's own
    /// traits.
    func resolvedInputs(updatingTraits: Bool = true) -> MarkdownRenderInputs {
        if updatingTraits, #available(iOS 17.0, *) {
            // Traits propagate lazily from iOS 17: an override set just now
            // reaches `traitCollection` only at the next layout pass.
            updateTraitsIfNeeded()
        }
        // Plugin defaults go directly above `MarkdownTheme.default`, so they
        // never override an app theme, with or without the default.
        var layers = (usesDefaultTheme ? [MarkdownTheme.default] : []) + themes
        layers.insert(contentsOf: renderPlugins.compactMap(\.defaultTheme), at: usesDefaultTheme ? 1 : 0)
        return MarkdownRenderInputs(
            markdown: baseMarkdown,
            config: MarkdownStyleConfiguration.resolve(layers: layers, traitCollection: traitCollection),
            options: parsingOptions,
            imageRequestHeaders: imageRequestHeaders,
            plugins: RenderPluginList(values: renderPlugins),
            writingDirection: writingDirection,
            layoutDirection: effectiveUserInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight,
            codeBlockLayout: codeBlockLayout,
            admonitionTitles: admonitionTitles
        )
    }

    /// Renders a pending change: on this thread when the document is small,
    /// in the background otherwise. Inputs equal to the running render's (or,
    /// with none running, the shown one's) start nothing.
    ///
    /// `forcesSynchronous` renders on this thread whatever the size, and
    /// also replaces a background render still in flight
    /// (`renderIfNeeded()`).
    func renderPendingChange(_ trigger: RenderTrigger, forcesSynchronous: Bool = false) {
        if !needsRender, !forcesSynchronous, trigger == .measurement, supersedesInFlightRenderForFirstMeasure() { return }
        guard needsRender || (forcesSynchronous && inFlightInputs != nil) else { return }
        guard !baseMarkdown.isEmpty else {
            needsRender = false
            return
        }

        // Resolving brings the traits up to date, which can call the trait
        // handlers: with the change still pending they leave it to this
        // render instead of asking for another.
        let inputs = resolvedInputs()
        let plugins = renderPluginIdentity
        needsRender = false
        if tintAdjustmentMode != .dimmed {
            dimmedResolution = nil
        } else if dimmedResolution != nil {
            // While dimmed, the trait and direction callbacks compare against
            // the snapshot; this render resolves what they skipped while it
            // was pending, so the snapshot must describe it.
            dimmedResolution = Resolution(inputs)
        }
        let isShown = inputs == lastAppliedInputs && plugins == appliedPluginIdentity
        if let running = inFlightInputs {
            if inputs == running, plugins == inFlightPluginIdentity, !forcesSynchronous { return }
        } else if isShown {
            return
        }
        if inFlightInputs != nil, isShown {
            // Changed back to what is shown: the running render is stale.
            dropRunningRender()
            return
        }

        inFlightInputs = inputs
        inFlightPluginIdentity = plugins
        if forcesSynchronous || baseMarkdown.utf8.count <= syncThreshold(for: trigger) {
            syncRenderCount += 1
            renderTrigger = trigger
            controller.renderNow(inputs)
            renderTrigger = nil
        } else {
            asyncRenderCount += 1
            controller.schedule(inputs)
        }
    }

    /// A flush or layout pass can start a background render for a document
    /// over the normal limit before anything measures the view. The empty
    /// view's first measurement must not then report 0 for a document
    /// within its higher limit: it renders the same inputs now, which drops
    /// the background render.
    private func supersedesInFlightRenderForFirstMeasure() -> Bool {
        guard let inputs = inFlightInputs, controller.attributedText.length == 0,
              baseMarkdown.utf8.count <= syncThreshold(for: .measurement)
        else { return false }
        syncRenderCount += 1
        renderTrigger = .measurement
        controller.renderNow(inputs)
        renderTrigger = nil
        return true
    }

    /// A measurement of an empty view gets the higher first-measurement
    /// limit; everything else the normal one.
    /// Enabled plugins can lower the first-measurement limit, never the
    /// normal one.
    private func syncThreshold(for trigger: RenderTrigger) -> Int {
        guard trigger == .measurement, controller.attributedText.length == 0 else { return syncRenderThresholdBytes }
        let firstMeasure = renderPluginFirstMeasureLimits.values.reduce(firstMeasureSyncThresholdBytes, min)
        return max(syncRenderThresholdBytes, firstMeasure)
    }

    // MARK: - Showing updates

    func show(_ update: MarkdownRenderController.Update) {
        switch update {
        case .cleared:
            textViewDelegate.menuBuilder.source = nil
            textView.setMarkdownAttributedText(controller.attributedText)
        case let .rendered(text, source):
            if let inputs = inFlightInputs {
                lastAppliedInputs = inputs
                appliedPluginIdentity = inFlightPluginIdentity
                textView.styleConfig = inputs.config
            }
            inFlightInputs = nil
            isAwaitingNewDocument = false
            textViewDelegate.menuBuilder.source = source
            textView.setMarkdownAttributedText(text)
        case let .revealed(text):
            textView.setMarkdownAttributedText(text)
        case let .toggled(text, source):
            if let source {
                textViewDelegate.menuBuilder.source = source
                renderedMarkdown = source.markdown
            }
            textView.setMarkdownAttributedText(text)
            if inFlightInputs != nil {
                // The toggle dropped the running render; render it again,
                // now with the toggled text.
                inFlightInputs = nil
                setNeedsRender()
            }
        }
    }

    // MARK: - Handlers

    func updateLinkHandlers() {
        textViewDelegate.linkRouter.openURL = onLinkPress
        textViewDelegate.linkRouter.onLinkLongPress = onLinkLongPress
        textView.onLinkPress = onLinkPress ?? urlOpener
    }

    /// Task and spoiler taps go to the controller, except while a new
    /// document is on its way: a tap on the old one must not change it.
    func updateTapHandlers() {
        guard !isAwaitingNewDocument else {
            textView.onSpoilerTap = nil
            textView.onTaskListItemTap = nil
            return
        }
        textView.onSpoilerTap = { [weak self] range in
            guard let self, !isAwaitingNewDocument else { return }
            controller.revealSpoiler(in: range)
        }
        textView.onTaskListItemTap = isTaskListItemToggleEnabled ? { [weak self] hit in
            self?.toggleTaskListItem(hit)
        } : nil
    }

    private func toggleTaskListItem(_ hit: TaskListInteraction.Hit) {
        guard !isAwaitingNewDocument else { return }
        let checked = !hit.checked
        controller.applyTaskListToggle(index: hit.index, checked: checked, config: textView.styleConfig)
        onTaskListItemToggle?(TaskListItemToggle(index: hit.index, isChecked: checked, text: hit.itemText))
    }
}
