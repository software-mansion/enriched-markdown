import Combine
import UIKit
import XCTest
@testable import EnrichedMarkdown

final class MarkdownRenderControllerTests: XCTestCase {
    private var config: MarkdownStyleConfiguration!

    override func setUp() {
        super.setUp()
        config = MarkdownStyleConfiguration.baseline()
    }

    // MARK: - Updates

    @MainActor
    func testRenderReportsTextAndSource() throws {
        let controller = MarkdownRenderController()
        let updates = record(controller)

        renderSynchronously(controller, markdown: "Hello **world**")

        guard case let .rendered(text, source) = try XCTUnwrap(updates.values.last) else {
            return XCTFail("expected a render, got \(updates.values)")
        }
        XCTAssertTrue(text === controller.attributedText)
        XCTAssertEqual(source, controller.source)
        XCTAssertEqual(source.markdown, "Hello **world**")
        XCTAssertEqual(updates.values.count, 1)
    }

    @MainActor
    func testBlankMarkdownReportsCleared() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "Hello")
        let updates = record(controller)

        controller.schedule(MarkdownRenderInputs(markdown: " \n\t", config: config))

        XCTAssertEqual(updates.values.count, 1)
        guard case .cleared = updates.values.first else {
            return XCTFail("expected cleared, got \(updates.values)")
        }
        XCTAssertEqual(controller.attributedText.length, 0)
        XCTAssertNil(controller.source)
    }

    @MainActor
    func testRevealReportsTextOnly() throws {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "||hidden|| shown")
        let updates = record(controller)

        controller.revealSpoiler(in: try range(of: "hidden", in: controller.attributedText))

        XCTAssertEqual(updates.values.count, 1)
        guard case let .revealed(text) = updates.values.first else {
            return XCTFail("expected a reveal, got \(updates.values)")
        }
        XCTAssertTrue(text === controller.attributedText)
        XCTAssertTrue(SpoilerInteraction.concealedRanges(in: text).isEmpty)
    }

    @MainActor
    func testRevealOutsideASpoilerReportsNothing() throws {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "||hidden|| shown")
        let updates = record(controller)

        controller.revealSpoiler(in: try range(of: "shown", in: controller.attributedText))

        XCTAssertTrue(updates.values.isEmpty)
    }

    @MainActor
    func testToggleReportsTextAndToggledSource() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "- [ ] todo")
        let updates = record(controller)

        controller.applyTaskListToggle(index: 0, checked: true, config: config)

        XCTAssertEqual(updates.values.count, 1)
        guard case let .toggled(text, source) = updates.values.first else {
            return XCTFail("expected a toggle, got \(updates.values)")
        }
        XCTAssertTrue(text === controller.attributedText)
        XCTAssertEqual(source?.markdown, "- [x] todo")
        XCTAssertEqual(source, controller.source)
    }

    @MainActor
    func testToggleWithoutATaskItemReportsNothing() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "plain")
        let updates = record(controller)

        controller.applyTaskListToggle(index: 0, checked: true, config: config)

        XCTAssertTrue(updates.values.isEmpty)
    }

    // MARK: - Synchronous render

    @MainActor
    func testRenderNowKeepsAToggle() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "- [ ] todo")
        controller.applyTaskListToggle(index: 0, checked: true, config: config)

        controller.renderNow(MarkdownRenderInputs(markdown: "- [ ] todo", config: config))

        XCTAssertEqual(controller.source?.markdown, "- [x] todo")
    }

    @MainActor
    func testRenderNowKeepsARevealedSpoiler() throws {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "||hidden|| shown")
        controller.revealSpoiler(in: try range(of: "hidden", in: controller.attributedText))

        var restyled = config!
        restyled.paragraph.foregroundColor = .systemRed
        controller.renderNow(MarkdownRenderInputs(markdown: "||hidden|| shown", config: restyled))

        XCTAssertTrue(SpoilerInteraction.concealedRanges(in: controller.attributedText).isEmpty)
    }

    @MainActor
    func testRenderNowForANewBaseDropsTogglesAndReveals() throws {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "- [ ] todo ||hidden||")
        controller.applyTaskListToggle(index: 0, checked: true, config: config)
        controller.revealSpoiler(in: try range(of: "hidden", in: controller.attributedText))

        controller.renderNow(MarkdownRenderInputs(markdown: "- [ ] other ||hidden||", config: config))

        XCTAssertEqual(controller.source?.markdown, "- [ ] other ||hidden||")
        XCTAssertEqual(SpoilerInteraction.concealedRanges(in: controller.attributedText).count, 1)
    }

    @MainActor
    func testRenderNowOfBlankMarkdownReportsCleared() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "Hello")
        let log = record(controller)

        controller.renderNow(MarkdownRenderInputs(markdown: "  \n", config: config))

        XCTAssertEqual(controller.attributedText.length, 0)
        XCTAssertNil(controller.source)
        guard case .cleared? = log.values.last else {
            return XCTFail("expected .cleared, got \(log.values)")
        }
    }

    /// A background render scheduled before a synchronous one must not land
    /// on top of it, for a new document and for a blank one.
    @MainActor
    func testRenderNowDropsAnInFlightRender() {
        for later in ["Second", ""] {
            let controller = MarkdownRenderController()
            let stale = expectation(description: "earlier render never lands before \(later.debugDescription)")
            stale.isInverted = true

            controller.schedule(MarkdownRenderInputs(markdown: "First", config: config))
            controller.renderNow(MarkdownRenderInputs(markdown: later, config: config))
            controller.onUpdate = { update in
                if case .rendered = update { stale.fulfill() }
            }
            wait(for: [stale], timeout: 0.5)

            XCTAssertEqual(controller.source?.markdown, later.isEmpty ? nil : later)
            XCTAssertFalse(controller.attributedText.string.contains("First"))
        }
    }

    // MARK: - Store publishing

    @MainActor
    func testStorePublishesExactlyTheFieldsEachUpdateCarries() throws {
        let store = MarkdownRenderStore()
        let texts = Counter()
        let sources = Counter()
        let subscriptions = [
            store.$attributedText.dropFirst().sink { _ in texts.count += 1 },
            store.$source.dropFirst().sink { _ in sources.count += 1 }
        ]
        defer { subscriptions.forEach { $0.cancel() } }

        renderSynchronously(store, markdown: "- [ ] todo ||hidden||")
        XCTAssertEqual([texts.count, sources.count], [1, 1], "render")

        store.revealSpoiler(in: try range(of: "hidden", in: store.attributedText))
        XCTAssertEqual([texts.count, sources.count], [2, 1], "reveal")

        store.applyTaskListToggle(index: 0, checked: true, config: config)
        XCTAssertEqual([texts.count, sources.count], [3, 2], "toggle")
        XCTAssertEqual(store.source?.markdown, "- [x] todo ||hidden||")

        store.schedule(MarkdownRenderInputs(markdown: "", config: config))
        XCTAssertEqual([texts.count, sources.count], [4, 3], "clear")
        XCTAssertEqual(store.attributedText.length, 0)
        XCTAssertNil(store.source)
    }

    @MainActor
    func testStorePublishesTextBeforeSource() {
        let store = MarkdownRenderStore()
        var order: [String] = []
        let subscriptions = [
            store.$attributedText.dropFirst().sink { _ in order.append("text") },
            store.$source.dropFirst().sink { _ in order.append("source") }
        ]
        defer { subscriptions.forEach { $0.cancel() } }

        renderSynchronously(store, markdown: "Hello")

        XCTAssertEqual(order, ["text", "source"])
    }

    @MainActor
    func testStoreMirrorsTheRenderedInstance() {
        let store = MarkdownRenderStore()
        var published: [NSAttributedString] = []
        let subscription = store.$attributedText.dropFirst().sink { published.append($0) }
        defer { subscription.cancel() }

        renderSynchronously(store, markdown: "Hello")

        XCTAssertEqual(published.count, 1)
        XCTAssertTrue(published.first === store.attributedText)
    }

    /// Known SwiftUI bug, kept because this refactor changes no SwiftUI
    /// behaviour: a blank schedule clears at once but leaves an in-flight
    /// render alone, so "Hello" → "" before the first render ends up showing
    /// "Hello". `renderNow` does not share it
    /// (`testRenderNowDropsAnInFlightRender`). When the SwiftUI path is fixed,
    /// this test flips to assert the store stays empty.
    @MainActor
    func testStoreBlankScheduleLeavesAnInFlightRenderAlone() {
        let store = MarkdownRenderStore()
        let landed = expectation(description: "in-flight render applied")
        let subscription = store.$source.dropFirst().sink { source in
            if source != nil { landed.fulfill() }
        }
        defer { subscription.cancel() }

        store.schedule(MarkdownRenderInputs(markdown: "Hello", config: config))
        store.schedule(MarkdownRenderInputs(markdown: "", config: config))
        XCTAssertNil(store.source)
        wait(for: [landed], timeout: 10)

        XCTAssertEqual(store.source?.markdown, "Hello")
    }

    // MARK: - Invalidation and ordering

    /// A toggle drops the render in flight, so it can't land and revert the
    /// toggled text.
    @MainActor
    func testToggleDropsAnInFlightRender() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "- [ ] todo")
        let stale = expectation(description: "dropped render never lands")
        stale.isInverted = true
        controller.onUpdate = { update in
            if case .rendered = update { stale.fulfill() }
        }

        controller.schedule(MarkdownRenderInputs(markdown: "Another document", config: config))
        controller.applyTaskListToggle(index: 0, checked: true, config: config)
        wait(for: [stale], timeout: 0.5)

        XCTAssertTrue(controller.attributedText.string.contains("todo"))
        XCTAssertFalse(controller.attributedText.string.contains("Another document"))
    }

    /// Only the newest schedule is applied; an older render that finishes
    /// later is discarded.
    @MainActor
    func testLaterScheduleSupersedesAnEarlierOne() {
        let controller = MarkdownRenderController()
        let log = record(controller)
        let second = expectation(description: "second render applied")
        let previous = controller.onUpdate
        controller.onUpdate = { update in
            previous?(update)
            if case let .rendered(_, source) = update, source.markdown == "Second" {
                second.fulfill()
            }
        }

        controller.schedule(MarkdownRenderInputs(markdown: "First", config: config))
        controller.schedule(MarkdownRenderInputs(markdown: "Second", config: config))
        wait(for: [second], timeout: 10)
        let late = expectation(description: "first render never lands")
        late.isInverted = true
        controller.onUpdate = { update in
            if case let .rendered(_, source) = update, source.markdown == "First" { late.fulfill() }
        }
        wait(for: [late], timeout: 0.5)

        let rendered = log.values.compactMap { update -> String? in
            if case let .rendered(_, source) = update { return source.markdown }
            return nil
        }
        XCTAssertEqual(rendered, ["Second"])
    }

    @MainActor
    func testStorePublishesTextBeforeSourceForToggleAndClear() {
        let store = MarkdownRenderStore()
        renderSynchronously(store, markdown: "- [ ] todo")
        var order: [String] = []
        let subscriptions = [
            store.$attributedText.dropFirst().sink { _ in order.append("text") },
            store.$source.dropFirst().sink { _ in order.append("source") }
        ]
        defer { subscriptions.forEach { $0.cancel() } }

        store.applyTaskListToggle(index: 0, checked: true, config: config)
        XCTAssertEqual(order, ["text", "source"], "toggle")

        order.removeAll()
        store.schedule(MarkdownRenderInputs(markdown: "", config: config))
        XCTAssertEqual(order, ["text", "source"], "clear")
    }

    /// A subscriber that toggles a task from its `attributedText` sink, while a
    /// render is being published, must leave the store with the toggled source.
    @MainActor
    func testStoreSourceStaysCurrentWhenASinkReenters() {
        let store = MarkdownRenderStore()
        var reentered = false
        let subscription = store.$attributedText.dropFirst().sink { [config] text in
            guard !reentered, text.length > 0 else { return }
            reentered = true
            store.applyTaskListToggle(index: 0, checked: true, config: config!)
        }
        let settled = expectation(description: "render and nested toggle published")
        settled.assertForOverFulfill = false
        var pairs: [(checked: Bool?, source: String?)] = []
        let sourceSubscription = store.$source.dropFirst().sink { source in
            // The text published with this source, which is stored by now.
            pairs.append((self.firstTaskChecked(in: store.attributedText), source?.markdown))
            if source?.markdown == "- [x] todo" { settled.fulfill() }
        }
        defer {
            subscription.cancel()
            sourceSubscription.cancel()
        }

        store.schedule(MarkdownRenderInputs(markdown: "- [ ] todo", config: config))
        wait(for: [settled], timeout: 10)

        XCTAssertTrue(reentered)
        XCTAssertEqual(store.source?.markdown, "- [x] todo")
        XCTAssertEqual(
            firstTaskChecked(in: store.attributedText), true,
            "the store must show the toggled text, not the render it was publishing"
        )
        // Each source is published after, and alongside, the text it belongs to.
        XCTAssertEqual(pairs.map(\.checked), [false, true])
        XCTAssertEqual(pairs.map(\.source), ["- [ ] todo", "- [x] todo"])
    }

    /// A nested update that names the source publishes it even when its
    /// value is unchanged (here, unchecking a task that is already
    /// unchecked), exactly as it would outside a sink: one source emission
    /// per update.
    @MainActor
    func testStoreReentrantUpdatePublishesAnUnchangedSource() {
        let store = MarkdownRenderStore()
        var reentered = false
        let subscription = store.$attributedText.dropFirst().sink { [config] text in
            guard !reentered, text.length > 0 else { return }
            reentered = true
            store.applyTaskListToggle(index: 0, checked: false, config: config!)
        }
        var sources: [String?] = []
        let settled = expectation(description: "render and nested toggle published")
        settled.expectedFulfillmentCount = 2
        let sourceSubscription = store.$source.dropFirst().sink { source in
            sources.append(source?.markdown)
            settled.fulfill()
        }
        defer {
            subscription.cancel()
            sourceSubscription.cancel()
        }

        store.schedule(MarkdownRenderInputs(markdown: "- [ ] todo", config: config))
        wait(for: [settled], timeout: 10)

        XCTAssertTrue(reentered)
        XCTAssertEqual(sources, ["- [ ] todo", "- [ ] todo"])
    }

    /// Two nested updates from one sink are published one after the other,
    /// each with its own state, not merged into the controller's final
    /// state: checking then unchecking a task publishes the checked source.
    @MainActor
    func testStoreQueuesEachNestedUpdateInOrder() {
        let store = MarkdownRenderStore()
        var reentered = false
        let subscription = store.$attributedText.dropFirst().sink { [config] text in
            guard !reentered, text.length > 0 else { return }
            reentered = true
            store.applyTaskListToggle(index: 0, checked: true, config: config!)
            store.applyTaskListToggle(index: 0, checked: false, config: config!)
        }
        var pairs: [(checked: Bool?, source: String?)] = []
        let settled = expectation(description: "render and both nested toggles published")
        settled.expectedFulfillmentCount = 3
        let sourceSubscription = store.$source.dropFirst().sink { source in
            pairs.append((self.firstTaskChecked(in: store.attributedText), source?.markdown))
            settled.fulfill()
        }
        defer {
            subscription.cancel()
            sourceSubscription.cancel()
        }

        store.schedule(MarkdownRenderInputs(markdown: "- [ ] todo", config: config))
        wait(for: [settled], timeout: 10)

        XCTAssertTrue(reentered)
        XCTAssertEqual(pairs.map(\.source), ["- [ ] todo", "- [x] todo", "- [ ] todo"])
        XCTAssertEqual(pairs.map(\.checked), [false, true, false])
        XCTAssertEqual(store.source?.markdown, "- [ ] todo")
        XCTAssertEqual(firstTaskChecked(in: store.attributedText), false)
    }

    // MARK: - Helpers

    private final class Counter {
        var count = 0
    }

    private final class UpdateLog {
        var values: [MarkdownRenderController.Update] = []
    }

    @MainActor
    private func record(_ controller: MarkdownRenderController) -> UpdateLog {
        let log = UpdateLog()
        controller.onUpdate = { log.values.append($0) }
        return log
    }

    @MainActor
    private func renderSynchronously(_ controller: MarkdownRenderController, markdown: String) {
        let previous = controller.onUpdate
        let rendered = expectation(description: "render applied for \(markdown)")
        controller.onUpdate = { update in
            previous?(update)
            if case .rendered = update { rendered.fulfill() }
        }
        controller.schedule(MarkdownRenderInputs(markdown: markdown, config: config))
        wait(for: [rendered], timeout: 10)
        controller.onUpdate = previous
    }

    @MainActor
    private func renderSynchronously(_ store: MarkdownRenderStore, markdown: String) {
        let rendered = expectation(description: "render applied for \(markdown)")
        let cancellable = store.$source
            .dropFirst()
            .sink { source in
                if source != nil { rendered.fulfill() }
            }
        store.schedule(MarkdownRenderInputs(markdown: markdown, config: config))
        wait(for: [rendered], timeout: 10)
        cancellable.cancel()
    }

    private func firstTaskChecked(in text: NSAttributedString) -> Bool? {
        var checked: Bool?
        text.enumerateAttribute(
            MarkdownAttribute.taskListItem,
            in: NSRange(location: 0, length: text.length)
        ) { value, _, stop in
            guard let value = value as? NSNumber else { return }
            checked = value.boolValue
            stop.pointee = true
        }
        return checked
    }

    private func range(of word: String, in text: NSAttributedString) throws -> NSRange {
        let range = (text.string as NSString).range(of: word)
        return try XCTUnwrap(range.location == NSNotFound ? nil : range, "\(word) not found")
    }
}
