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

    // MARK: - Prepare and apply

    @MainActor
    func testSynchronousPrepareAndApplyKeepsAToggle() {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "- [ ] todo")
        controller.applyTaskListToggle(index: 0, checked: true, config: config)

        let prepared = controller.prepare(MarkdownRenderInputs(markdown: "- [ ] todo", config: config))
        XCTAssertTrue(prepared.keepsReveals)
        XCTAssertEqual(prepared.markdown, "- [x] todo")
        controller.apply(prepared.render(), for: prepared)

        XCTAssertEqual(controller.source?.markdown, "- [x] todo")
    }

    @MainActor
    func testSynchronousPrepareAndApplyKeepsARevealedSpoiler() throws {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "||hidden|| shown")
        controller.revealSpoiler(in: try range(of: "hidden", in: controller.attributedText))

        var restyled = config!
        restyled.paragraph.foregroundColor = .systemRed
        let prepared = controller.prepare(MarkdownRenderInputs(markdown: "||hidden|| shown", config: restyled))
        controller.apply(prepared.render(), for: prepared)

        XCTAssertTrue(SpoilerInteraction.concealedRanges(in: controller.attributedText).isEmpty)
    }

    @MainActor
    func testPrepareForANewBaseDropsTogglesAndReveals() throws {
        let controller = MarkdownRenderController()
        renderSynchronously(controller, markdown: "- [ ] todo ||hidden||")
        controller.applyTaskListToggle(index: 0, checked: true, config: config)
        controller.revealSpoiler(in: try range(of: "hidden", in: controller.attributedText))

        let prepared = controller.prepare(MarkdownRenderInputs(markdown: "- [ ] other ||hidden||", config: config))
        XCTAssertFalse(prepared.keepsReveals)
        controller.apply(prepared.render(), for: prepared)

        XCTAssertEqual(controller.source?.markdown, "- [ ] other ||hidden||")
        XCTAssertEqual(SpoilerInteraction.concealedRanges(in: controller.attributedText).count, 1)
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

    /// Today's behaviour, kept: a blank schedule clears at once but leaves an
    /// in-flight render alone, so that render still lands afterwards.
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
        wait(for: [landed], timeout: 2)

        XCTAssertEqual(store.source?.markdown, "Hello")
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
        wait(for: [rendered], timeout: 2)
        controller.onUpdate = previous
    }

    @MainActor
    private func renderSynchronously(_ store: MarkdownRenderStore, markdown: String) {
        let rendered = expectation(description: "render applied for \(markdown)")
        let cancellable = store.$source
            .dropFirst()
            .sink { _ in rendered.fulfill() }
        store.schedule(MarkdownRenderInputs(markdown: markdown, config: config))
        wait(for: [rendered], timeout: 2)
        cancellable.cancel()
    }

    private func range(of word: String, in text: NSAttributedString) throws -> NSRange {
        let range = (text.string as NSString).range(of: word)
        return try XCTUnwrap(range.location == NSNotFound ? nil : range, "\(word) not found")
    }
}
