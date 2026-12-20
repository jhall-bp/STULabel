import Foundation
import STULabelSwift
import Testing

@MainActor
func reviewLayoutWorkloads() -> [ReviewWorkload] {
  var workloads = [ReviewWorkload]()
  let font = UIFont(name: "HelveticaNeue", size: 18)!

  // #4. Reuse shaping and layout options. The second fixture exercises all three
  // measurements as the token alternately inherits the large and small font.
  let small = UIFont.monospacedSystemFont(ofSize: 16, weight: .regular)
  let large = UIFont.monospacedSystemFont(ofSize: 32, weight: .regular)
  let alternating = NSMutableAttributedString(string: "XXXXX", attributes: [.font: small])
  for index in [1, 3] {
    alternating.addAttribute(.font, value: large, range: NSRange(location: index, length: 1))
  }
  let ordinary = NSAttributedString(
    string: "A short preview of a longer article in the reading list.", attributes: [.font: font])
  let advance = ("X" as NSString).size(withAttributes: [.font: small]).width
  let truncations: [(String, NSAttributedString, CGFloat, String, Int)] = [
    ("stable", ordinary, 180, "[more]", 3_000),
    ("alternating-font", alternating, 5.25 * advance, "XX", 1_000),
  ]
  for (name, text, width, token, iterations) in truncations {
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    let options = STUTextFrameOptions {
      $0.maximumNumberOfLines = 1
      $0.truncationToken = NSAttributedString(string: token)
    }
    let size = CGSize(width: width, height: 100)
    workloads.append(ReviewWorkload("04/truncate-" + name, iterations) {
      let frame = STUTextFrame(shaped, size: size, displayScale: 2, options: options)
      return frame.truncatedStringUTF16Length + Int(frame.lines[0].tokenWidth * 100)
    })
  }

  // #5. Include thread CPU time for the same layout inputs as the longer benchmark.
  for (name, shaped) in TextFrameLayoutBenchmarks.preshapedSamples() {
    workloads.append(ReviewWorkload("05/layout-" + name, 300) {
      STUTextFrame(shaped, size: CGSize(width: 120, height: 10000), displayScale: 2).lines.count
    })
  }

  // Fresh frames force bounds measurement. Reuse the drawing frame and
  // bitmap, overriding color to exercise direct glyph drawing for each run.
  let mixed = NSAttributedString(
    string: String(repeating: "A中BかなC 😃 مرحبا ", count: 6), attributes: [.font: font])
  let shaped = STUShapedString(mixed, defaultBaseWritingDirection: .leftToRight)
  let size = CGSize(width: 320, height: 160)
  workloads.append(ReviewWorkload("05/fallback-layout-only", 400) {
    STUTextFrame(shaped, size: size, displayScale: 1).lines.count
  })
  workloads.append(ReviewWorkload("05/fallback-layout-and-bounds", 400) {
    let frame = STUTextFrame(shaped, size: size, displayScale: 1)
    let bounds = frame.imageBounds(frameOrigin: .zero)
    return Int(bounds.width * 100) + Int(bounds.height * 100)
  })
  let frame = STUTextFrame(shaped, size: size, displayScale: 1)
  let options = STUTextFrame.DrawingOptions()
  options.overrideTextColor = .black
  let context = CGContext(
    data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
    bytesPerRow: Int(size.width) * 4, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.translateBy(x: 0, y: size.height)
  context.scaleBy(x: 1, y: -1)
  func draw() {
    context.clear(CGRect(origin: .zero, size: size))
    frame.draw(in: context, contextBaseCTM_d: 1, pixelAlignBaselines: false, options: options)
  }
  draw()
  let pixels = UnsafeRawBufferPointer(start: context.data!, count: context.bytesPerRow * context.height)
  let sample = pixels.firstIndex(where: { $0 != 0 })!
  workloads.append(ReviewWorkload("05/fallback-draw-override", 180) {
    draw()
    return Int(pixels[sample])
  })

  // #12. Construct a new typesetter each time. Each scalar in this fixture
  // occupies one UTF-16 unit, making the boundary lengths exact.
  let source = String(repeating: "Hello مرحبا 漢字 ", count: 300)
  for length in [64, 4_095, 4_096, 4_097] {
    let text = NSAttributedString(string: String(source.prefix(length)), attributes: [.font: font])
    #expect(text.length == length)
    workloads.append(ReviewWorkload("12/shape-\(length)", length == 64 ? 400 : 8) {
      STUShapedString(text, defaultBaseWritingDirection: .leftToRight).attributedString.length
    })
  }
  // Compare the same bounds path across working sets smaller and larger than the local cache.
  let fonts = ["HelveticaNeue", "Georgia", "Courier", "TimesNewRomanPSMT",
               "AvenirNext-Regular", "Menlo-Regular", "Palatino-Roman", "Didot"]
    .map { UIFont(name: $0, size: 18)! }
  let overflow = fonts + ["AmericanTypewriter", "Baskerville", "Futura-Medium", "Verdana"]
    .map { UIFont(name: $0, size: 18)! }
  func cyclingFonts(_ faces: [UIFont]) -> NSAttributedString {
    NSAttributedString((0..<48).map { ("AB", [.font: faces[$0 % faces.count]]) })
  }
  for (name, text) in [
    ("latin", NSAttributedString(string: String(repeating: "A quick brown fox. ", count: 5),
                                 attributes: [.font: font])),
    ("emoji", NSAttributedString(string: String(repeating: "Hello 😃 hello 🌎 ", count: 5),
                                 attributes: [.font: font])),
    ("many", cyclingFonts(fonts)),
    ("overflow", cyclingFonts(overflow)),
  ] {
    let input = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    workloads.append(ReviewWorkload("05/bounds-" + name, 500) {
      let frame = STUTextFrame(input, size: size, displayScale: 1)
      let bounds = frame.imageBounds(frameOrigin: .zero)
      return Int(bounds.width * 100) + Int(bounds.height * 100)
    })
  }

  return workloads
}
