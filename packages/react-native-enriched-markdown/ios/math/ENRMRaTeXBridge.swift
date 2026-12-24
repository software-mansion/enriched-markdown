import Foundation
import CoreGraphics
import CoreText
// RaTeX's core Swift sources (RaTeXEngine/RaTeXRenderer/RaTeXFontLoader/DisplayList) are
// vendored into this pod's own module (ios/vendor), so there is no external RaTeX module
// to import; they resolve as same-module symbols. The vendored files import the RaTeXFFI
// binary module from the XCFramework themselves.

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
private typealias UIColor = NSColor
#endif

@objc(ENRMRaTeXRenderResult)
public final class ENRMRaTeXRenderResult: NSObject {
  private let renderer: RaTeXRenderer

  @objc public let width: CGFloat
  @objc public let ascent: CGFloat
  @objc public let descent: CGFloat
  @objc public var totalHeight: CGFloat { ascent + descent }

  init(renderer: RaTeXRenderer) {
    self.renderer = renderer
    self.width = renderer.width
    self.ascent = renderer.height
    self.descent = renderer.depth
    super.init()
  }

  @objc public func draw(in context: CGContext) {
    renderer.draw(in: context)
  }
}

// What a formula was parsed with: the formula, its mode, size and color as RaTeX resolves it.
private final class ParseKey: NSObject {
  // Compared code unit by code unit, as RaTeX reads it: Swift strings compare canonically equivalent
  // forms (a precomposed and a decomposed é) as equal.
  let latex: NSString
  let displayMode: Bool
  let fontSize: CGFloat
  let rgba: [CGFloat]

  init(latex: String, displayMode: Bool, fontSize: CGFloat, rgba: [CGFloat]) {
    self.latex = latex as NSString
    self.displayMode = displayMode
    self.fontSize = fontSize
    self.rgba = rgba
  }

  override func isEqual(_ object: Any?) -> Bool {
    guard let other = object as? ParseKey else { return false }
    return latex.isEqual(to: other.latex as String) && displayMode == other.displayMode && fontSize == other.fontSize
      && rgba == other.rgba
  }

  override var hash: Int {
    var hasher = Hasher()
    hasher.combine(latex.hash)
    hasher.combine(displayMode)
    hasher.combine(fontSize)
    hasher.combine(rgba)
    return hasher.finalize()
  }
}

// A formula parsed, or the error RaTeX gave for it.
private final class ParseOutcome {
  let result: ENRMRaTeXRenderResult?
  let error: NSError?
  let isParseError: Bool
  // The display list's items, what a parse holds.
  let items: Int

  init(result: ENRMRaTeXRenderResult?, items: Int = 0, error: Error?) {
    self.result = result
    self.items = items
    self.error = error.map { $0 as NSError }
    if case .parseError? = error as? RaTeXError {
      self.isParseError = true
    } else {
      self.isParseError = false
    }
  }
}

@objc(ENRMRaTeXBridge)
public final class ENRMRaTeXBridge: NSObject {

  // Formulas parsed, shared by every text and math block showing one: a text is measured and then
  // rendered, and rendered again on every mount and every streamed chunk, and each time it parsed its
  // formulas anew. A parse runs RaTeX's layout and decodes its display list from JSON, the most of
  // what math cost; a result is immutable and drawn as often as asked. NSCache is thread safe. Bounded
  // by the items of the display lists (a big matrix holds many more than an inline formula), and
  // emptied when the app is asked to free memory.
  private static let parsed: NSCache<ParseKey, ParseOutcome> = {
    let cache = NSCache<ParseKey, ParseOutcome>()
    // An item is a glyph, line or rect, a few hundred bytes with its font name, and the formula's source
    // costs one per 256 characters (a long formula that fails to parse holds only its source): this holds
    // the formulas of many long answers in a few MB.
    cache.totalCostLimit = 20_000
    cache.countLimit = 512
    #if canImport(UIKit)
    memoryWarningObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
    ) { _ in cache.removeAllObjects() }
    #endif
    return cache
  }()
  private static var memoryWarningObserver: NSObjectProtocol?

  @objc public static func ensureFontsLoaded() {
    RaTeXFontLoader.ensureLoaded()
  }

  @objc public static func parse(
    _ latex: String,
    displayMode: Bool,
    fontSize: CGFloat,
    color: UIColor
  ) -> ENRMRaTeXRenderResult? {
    parse(latex, displayMode: displayMode, fontSize: fontSize, color: color, error: nil)
  }

  @objc(parse:displayMode:fontSize:color:error:)
  public static func parse(
    _ latex: String,
    displayMode: Bool,
    fontSize: CGFloat,
    color: UIColor,
    error: NSErrorPointer
  ) -> ENRMRaTeXRenderResult? {
    let key = cacheKey(latex, displayMode: displayMode, fontSize: fontSize, color: color)
    if let key, let outcome = parsed.object(forKey: key) {
      error?.pointee = outcome.error
      return outcome.result
    }
    let outcome = parseAnew(latex, displayMode: displayMode, fontSize: fontSize, color: color)
    // A formula RaTeX cannot parse stays one it cannot. The engine reports every failure as a parse
    // error today; another kind would be tried again.
    if let key, outcome.result != nil || outcome.isParseError {
      parsed.setObject(outcome, forKey: key, cost: max(1, outcome.items + latex.utf16.count / 256))
    }
    error?.pointee = outcome.error
    return outcome.result
  }

  /// Drops the parsed formulas: when the app is asked to free memory, and between tests.
  @objc public static func clearCache() {
    parsed.removeAllObjects()
  }

  private static func parseAnew(
    _ latex: String,
    displayMode: Bool,
    fontSize: CGFloat,
    color: UIColor
  ) -> ParseOutcome {
    RaTeXFontLoader.ensureLoaded()
    do {
      let displayList = try RaTeXEngine.shared.parse(latex, displayMode: displayMode, color: color)
      let renderer = RaTeXRenderer(displayList: displayList, fontSize: fontSize)
      return ParseOutcome(
        result: ENRMRaTeXRenderResult(renderer: renderer), items: displayList.items.count, error: nil)
    } catch let parseError {
      NSLog("[RaTeX] Failed to parse LaTeX: %@", parseError.localizedDescription)
      return ParseOutcome(result: nil, error: parseError)
    }
  }

  // The color as RaTeX resolves it (a dynamic color in the current appearance), or nil for one that has
  // no RGB components, which is parsed anew each time.
  private static func cacheKey(
    _ latex: String,
    displayMode: Bool,
    fontSize: CGFloat,
    color: UIColor
  ) -> ParseKey? {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    #if canImport(UIKit)
    guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    #else
    guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
    rgb.getRed(&r, green: &g, blue: &b, alpha: &a)
    #endif
    return ParseKey(latex: latex, displayMode: displayMode, fontSize: fontSize, rgba: [r, g, b, a])
  }
}
