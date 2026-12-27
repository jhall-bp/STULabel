import Foundation
import STULabelSwift

@MainActor
func reviewTextWorkloads(roundsIncludingWarmup: Int) -> [ReviewWorkload] {
  let font = UIFont(name: "HelveticaNeue", size: 18)!
  return preparation(font) + rangeQueries(font) + styledLines() + previews(font, roundsIncludingWarmup) + documents(font)
}

@MainActor
private func preparation(_ font: UIFont) -> [ReviewWorkload] {
  let traits = UITraitCollection.current
  let size = CGSize(width: 240, height: 100)
  let plain = NSAttributedString(string: "Small sample")
  let explicit = NSAttributedString(
    string: plain.string, attributes: [.font: font, .foregroundColor: UIColor.black])
  func renderer(_ text: NSAttributedString) -> STULabelPrerenderer {
    let p = STULabelPrerenderer(traitCollection: traits)
    p.setSize(size, contentInsets: .zero)
    p.attributedText = text
    return p
  }

  var jobs = [
    ReviewWorkload("prerender/construct", 30000) {
      STULabelPrerenderer(traitCollection: traits).maximumNumberOfLines
    },
    ReviewWorkload("prerender/configure", 20000) { renderer(explicit).attributedText!.length },
    ReviewWorkload("prerender/abandon", 8000) {
      var work: (() -> Void)?
      autoreleasepool {
        renderer(explicit).render(scheduler: { context, run in work = { run(context) } })
      }
      work!()
      return 1
    },
  ]
  for (name, text) in [("explicit", explicit), ("default", plain)] {
    jobs.append(ReviewWorkload("prerender/layout-" + name, 2000) {
      Int(renderer(text).sizeThatFits.width * 10)
    })
    jobs.append(ReviewWorkload("prerender/render-" + name, 350) {
      let p = renderer(text)
      p.render()
      return Int(p.sizeThatFits.width * 10)
    })
  }

  let small = UITraitCollection(preferredContentSizeCategory: .extraSmall)
  let fixed = [font, UIFont.monospacedSystemFont(ofSize: 15, weight: .bold)]
  let preferred = [UIFont.TextStyle.body, .headline].map {
    UIFont.preferredFont(forTextStyle: $0, compatibleWith: small)
  }
  for (name, fonts, count) in [("single", [font], 1), ("fixed", fixed, 96), ("preferred", preferred, 96)] {
    let text = NSMutableAttributedString()
    for i in 0..<count {
      text.append(NSAttributedString(string: "word ", attributes: [
        .font: fonts[i % fonts.count], .link: "url \(i)", .foregroundColor: UIColor.black,
      ]))
    }
    let source = NSAttributedString(attributedString: text)
    jobs.append(ReviewWorkload("adjust/" + name, count == 1 ? 6000 : 100) {
      source.stu_copyWithFontsAdjusted(forContentSizeCategory: .extraLarge).length
    })
    let label = STULabel()
    label.traitOverrides.preferredContentSizeCategory = .extraLarge
    label.updateTraitsIfNeeded()
    jobs.append(ReviewWorkload("label-adjust/" + name, count == 1 ? 2000 : 60) {
      label.adjustsFontForContentSizeCategory = false
      label.attributedText = source
      label.adjustsFontForContentSizeCategory = true
      return label.attributedText.length
    })
  }

  let unchanged = STULabelLayer()
  unchanged.attributedText = explicit
  jobs.append(ReviewWorkload("assign/unchanged", 30000) {
    unchanged.attributedText = explicit
    return unchanged.attributedText.length
  })
  for (name, count) in [("plain", 1), ("complete", 1), ("links", 96), ("font-only", 96)] {
    let texts = ["A", "B"].map { prefix in
      let text = NSMutableAttributedString()
      for i in 0..<count {
        var attrs = [NSAttributedString.Key: Any]()
        if count > 1 { attrs[.link] = "link \(i)" }
        if name == "complete" || name == "font-only" { attrs[.font] = font }
        if name == "complete" { attrs[.foregroundColor] = UIColor.black }
        text.append(NSAttributedString(string: prefix + " readable ", attributes: attrs))
      }
      return NSAttributedString(attributedString: text)
    }
    let layer = STULabelLayer()
    var i = 0
    jobs.append(ReviewWorkload("assign/" + name, count == 1 ? 5000 : 80) {
      i ^= 1
      layer.attributedText = texts[i]
      return layer.attributedText.length
    })
  }
  return jobs
}

@MainActor
private func rangeQueries(_ font: UIFont) -> [ReviewWorkload] {
  var jobs = [ReviewWorkload]()
  for (name, unit, count) in [
    ("short", "readable", 4), ("long", "abcdefgh", 128), ("rtl", "אבגדהוזח", 128),
    ("emoji", "🎁 👩🏿‍🚀 ", 10), ("mixed", "abcd אבגד ", 80),
  ] {
    let text = NSAttributedString(string: String(repeating: unit, count: count), attributes: [.font: font])
    let frame = STUTextFrame(
      STUShapedString(text, defaultBaseWritingDirection: .leftToRight),
      size: CGSize(width: 20000, height: 100), displayScale: 2)
    let range = frame.range(forRangeInOriginalString: NSRange(location: text.length / 2, length: 5))
    let point = CGPoint(x: frame.rects(for: range, frameOrigin: .zero).bounds.midX, y: 10)
    let options = STUTextFrame.DrawingOptions()
    options.highlightRange = STUTextRange(
      range: NSRange(location: text.length / 2 + 2, length: 2), type: .rangeInOriginalString)
    options.highlightStyle = STUTextHighlightStyle {
      $0.setStroke(width: 1.5, color: .red, doNotFill: false)
    }
    let iterations = count < 16 ? 5000 : 900
    func checksum(_ bounds: CGRect) -> Int { Int((bounds.minX + 10 * bounds.width) * 10000) }
    jobs.append(ReviewWorkload("rect/" + name, iterations) {
      checksum(frame.rects(for: range, frameOrigin: .zero).bounds)
    })
    jobs.append(ReviewWorkload("highlight/" + name, iterations) {
      checksum(frame.imageBounds(for: range, frameOrigin: .zero, options: options))
    })
    jobs.append(ReviewWorkload("hit/" + name, iterations) {
      checksum(frame.rangeOfGraphemeCluster(
        closestTo: point, ignoringTrailingWhitespace: true, frameOrigin: .zero).bounds)
    })
  }
  return jobs
}

@MainActor
private func styledLines() -> [ReviewWorkload] {
  let size = CGSize(width: 25000, height: 100)
  let normal = UIFont(name: "HelveticaNeue", size: 15)!
  let mono = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
  var jobs = [ReviewWorkload]()
  for n in [8, 512, 2048] {
    let text = NSMutableAttributedString()
    for i in 0..<n {
      text.append(NSAttributedString(string: "i", attributes: [.font: i.isMultiple(of: 2) ? normal : mono]))
    }
    let frame = STUTextFrame(STUShapedString(text), size: size, displayScale: 2)
    precondition(frame.lines.count == 1)
    let iterations = n == 8 ? 5000 : 160
    for (name, offset) in [("left", 1), ("middle", n / 2), ("right", n - 1)] {
      let range = frame.range(forRangeInOriginalString: NSRange(location: offset, length: 1))
      let point = CGPoint(x: frame.rects(for: range, frameOrigin: .zero).bounds.midX, y: 10)
      jobs.append(ReviewWorkload("runs/rect/\(name)/\(n)", iterations) {
        Int(frame.rects(for: range, frameOrigin: .zero).bounds.midX * 100)
      })
      jobs.append(ReviewWorkload("runs/hit/\(name)/\(n)", iterations) {
        frame.rangeOfGraphemeCluster(
          closestTo: point, ignoringTrailingWhitespace: true, frameOrigin: .zero
        ).range.rangeInTruncatedString.location
      })
    }
  }
  return jobs
}

@MainActor
private func previews(_ font: UIFont, _ rounds: Int) -> [ReviewWorkload] {
  let size = CGSize(width: 240, height: 100)
  let options = STUTextFrameOptions { $0.maximumNumberOfLines = 1 }
  var jobs = [ReviewWorkload]()
  let sentence = "The quick brown fox jumps over the lazy dog. "
  let long = String(repeating: sentence, count: 1024)
  for (name, string) in [("short", sentence), ("latin", long), ("utf16", long + "Ā"),
                         ("separator", long + "\u{2028}more")] {
    let text = NSAttributedString(string: string, attributes: [.font: font])
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    jobs.append(ReviewWorkload("shape/" + name, name == "short" ? 1000 : 3) {
      STUShapedString(text, defaultBaseWritingDirection: .leftToRight).length
    })
    jobs.append(ReviewWorkload("preview/" + name, name == "short" ? 1500 : 60) {
      STUTextFrame(shaped, size: size, displayScale: 2, options: options).truncatedStringUTF16Length
    })
  }

  for (name, count) in [("short", 3), ("rich", 512), ("paragraphs", 512)] {
    let text = NSMutableAttributedString()
    for i in 0..<count {
      let paragraph = name == "paragraphs"
      let red = paragraph ? i == count - 1 : i.isMultiple(of: 2)
      text.append(NSAttributedString(
        string: "Sample text for an article. " + (paragraph ? "\r\n" : ""),
        attributes: [.font: font, .foregroundColor: red ? UIColor.red : UIColor.black]))
    }
    let shaped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
    func frame() -> STUTextFrame { STUTextFrame(shaped, size: size, displayScale: 2, options: options) }
    jobs.append(ReviewWorkload("layout-and-read/" + name, count == 3 ? 600 : 40) {
      frame().truncatedAttributedString.length
    })
    // Reading the string twice would measure the frame's cached result.
    let iterations = count == 3 ? 300 : 60
    let frames = (0..<(rounds * iterations)).map { _ in frame() }
    var index = 0
    jobs.append(ReviewWorkload("first-read/" + name, iterations) {
      defer { index += 1 }
      return frames[index].truncatedAttributedString.length
    })
  }
  return jobs
}

@MainActor
private func documents(_ font: UIFont) -> [ReviewWorkload] {
  let size = CGSize(width: 240, height: 100)
  let preview = STUTextFrameOptions { $0.maximumNumberOfLines = 1 }
  let clip = STUTextFrameOptions {
    $0.maximumNumberOfLines = 1
    $0.lastLineTruncationMode = .clip
  }
  let scale = STUTextFrameOptions { $0.minimumTextScaleFactor = 0.5 }
  let line = "A short line.\r\n"
  var jobs = [ReviewWorkload]()
  for n in [8, 512, 16384] {
    let string = String(repeating: line, count: n)
    let plain = NSAttributedString(string: string, attributes: [.font: font])
    let shaped = STUShapedString(plain, defaultBaseWritingDirection: .leftToRight)
    let last = NSRange((plain.length - line.utf16.count)..<plain.length)
    jobs.append(ReviewWorkload("slice/\(n)", 500) {
      STUTextFrame(shaped, stringRange: last, size: size, displayScale: 2).truncatedStringUTF16Length
    })
    jobs.append(ReviewWorkload("clip/\(n)", n == 8 ? 1000 : 100) {
      STUTextFrame(shaped, size: size, displayScale: 2, options: clip).truncatedStringUTF16Length
    })
    let full = STUTextFrame(shaped, size: CGSize(width: 260, height: 500000), displayScale: 2)
    let rects = full.rects(for: full.indices, frameOrigin: .zero)
    let lastRect = rects.rect(at: n - 1)
    let point = CGPoint(x: lastRect.midX, y: lastRect.midY)
    jobs.append(ReviewWorkload("rects/\(n)", max(8, 30000 / n)) {
      full.rects(for: full.indices, frameOrigin: .zero).rectCount
    })
    jobs.append(ReviewWorkload("closest/\(n)", max(500, 100000 / n)) {
      rects.findRect(closestTo: point, maxDistance: .greatestFiniteMagnitude)!.index
    })
    jobs.append(ReviewWorkload("no-links/\(n)", max(500, 100000 / n)) {
      full.rectsForAllLinksInTruncatedString(frameOrigin: .zero).count
    })
    let frame = STUTextFrame(shaped, size: size, displayScale: 2, options: preview)
    let token = frame.rangeOfLastTruncationToken
    let iterations = n == 8 ? 20000 : 1000
    jobs.append(ReviewWorkload("preview/paragraphs/\(n)", max(12, 10000 / n)) {
      STUTextFrame(shaped, size: size, displayScale: 2, options: preview).truncatedStringUTF16Length
    })
    jobs.append(ReviewWorkload("map/last-token/\(n)", iterations) {
      frame.rangeOfLastTruncationToken.rangeInTruncatedString.location
    })
    jobs.append(ReviewWorkload("map/to-token/\(n)", iterations) {
      frame.range(forRangeInOriginalString: last).rangeInTruncatedString.length
    })
    jobs.append(ReviewWorkload("map/from-token/\(n)", iterations) {
      frame.rangeInOriginalString(for: token).length
    })

    for limit in [1, n - 1] {
      let scope = STUTruncationScope(
        maximumNumberOfLines: Int32(limit), lastLineTruncationMode: .end,
        truncationToken: NSAttributedString(string: "!", attributes: [.link: "first"]))
      let text = NSMutableAttributedString(
        string: string, attributes: [.font: font, .link: "first", .stuTruncationScope: scope])
      text.append(NSAttributedString(
        string: "More words and a second link.", attributes: [.font: font, .link: "next"]))
      let scoped = STUShapedString(text, defaultBaseWritingDirection: .leftToRight)
      if limit == 1 {
        let frame = STUTextFrame(scoped, size: size, displayScale: 2)
        jobs.append(ReviewWorkload("map/scope/\(n)", iterations) {
          frame.rangeOfLastTruncationToken.rangeInTruncatedString.location
        })
        jobs.append(ReviewWorkload("links/\(n)", 1000) {
          frame.rectsForAllLinksInTruncatedString(frameOrigin: .zero).count
        })
        jobs.append(ReviewWorkload("scale/\(n)", max(5, 1000 / n)) {
          let frame = STUTextFrame(
            scoped, size: CGSize(width: 220, height: 50), displayScale: 2, options: scale)
          return frame.lines.count + Int(frame.textScaleFactor * 10000)
        })
      } else {
        jobs.append(ReviewWorkload("scope/\(n)", max(1, 3000 / n)) {
          let frame = STUTextFrame(scoped, size: CGSize(width: 260, height: 500000), displayScale: 2)
          return frame.lines.count + frame.truncatedStringUTF16Length
        })
      }
    }
  }
  return jobs
}

@MainActor
func reviewInteractionWorkloads() -> [ReviewWorkload] {
  let font = UIFont(name: "HelveticaNeue", size: 15)!
  let line = "A short line.\n"
  let size = CGSize(width: 240, height: 500000)
  var jobs = [ReviewWorkload]()
  for n in [8, 512, 4096] {
    let text = NSMutableAttributedString()
    for i in 0..<n {
      text.append(NSAttributedString(string: line, attributes: [.font: font, .link: "link \(i)"]))
    }
    let single = NSAttributedString(string: text.string, attributes: [.font: font, .link: "all"])
    let one = STUTextFrame(STUShapedString(single), size: size, displayScale: 2)
    let many = STUTextFrame(STUShapedString(text), size: size, displayScale: 2)
    jobs.append(ReviewWorkload("links/one/\(n)", max(3, 20000 / n)) {
      one.rectsForAllLinksInTruncatedString(frameOrigin: .zero)[0].rectCount
    })
    jobs.append(ReviewWorkload("links/each/\(n)", max(3, 12000 / n)) {
      many.rectsForAllLinksInTruncatedString(frameOrigin: .zero).count
    })

    let links = many.rectsForAllLinksInTruncatedString(frameOrigin: .zero)
    precondition(links.count == n)
    let rect = links[n - 1].bounds
    let point = CGPoint(x: rect.midX, y: rect.midY)
    let gap = CGPoint(x: rect.maxX + 5, y: rect.midY)
    let queries: [(String, CGPoint, CGFloat)] = [
      ("touch", point, 0), ("near", point, 10),
      ("any", point, .greatestFiniteMagnitude), ("gap", gap, .greatestFiniteMagnitude),
    ]
    for (name, point, distance) in queries {
      let iterations = distance > 10 ? max(100, 100000 / n) : 20000
      jobs.append(ReviewWorkload("closest-link/\(name)/\(n)", iterations) {
        links.link(closestTo: point, maxDistance: distance)!.rangeInOriginalString.location
      })
    }

    // Move between lines and occasionally just outside the text. Each sample
    // visits the same sequence of points a whole number of times.
    let points = (0..<256).map { i in
      let r = links[(i * 17713 + 17) % n].bounds
      return CGPoint(x: i.isMultiple(of: 5) ? r.maxX + 3 : r.midX, y: r.midY)
    }
    for (name, distance) in [("near", CGFloat(10)), ("any", .greatestFiniteMagnitude)] {
      var i = 0
      jobs.append(ReviewWorkload("moving-link/\(name)/\(n)", distance > 10 ? 1024 : 16384) {
        let point = points[i]
        i = (i + 1) % points.count
        return links.link(closestTo: point, maxDistance: distance)!.rangeInOriginalString.location
      })
    }

    // Rebuild just the accessibility elements for a one-line preview.
    let label = STULabel(frame: CGRect(x: 0, y: 0, width: 220, height: 40))
    label.isEnabled = false
    label.maximumNumberOfLines = 1
    label.accessibilityElementRepresentsUntruncatedText = false
    label.accessibilityElementParagraphSeparationCharacterThreshold = 0
    label.text = text.string
    label.layer.display()
    jobs.append(ReviewWorkload("accessibility/preview/\(n)", n == 8 ? 1000 : 100) {
      label.accessibilityElementSeparatesLinkElements.toggle()
      return label.accessibilityElement.accessibilityElements.count
    })

    // Use a single line. The warm-up fills the displayed document's caret cache.
    let wide = STULabel(frame: CGRect(x: 0, y: 0, width: CGFloat(n * 4 + 10), height: 24))
    wide.contentScaleFactor = 1
    wide.isSelectable = true
    wide.maximumNumberOfLines = 1
    wide.attributedText = NSAttributedString(
      string: String(repeating: "a", count: n), attributes: [.font: UIFont.systemFont(ofSize: 6)])
    wide.layoutIfNeeded()
    wide.layer.display()
    let input: any UITextInput = wide
    let first = input.beginningOfDocument
    precondition(input.offset(from: first, to: input.endOfDocument) == n)
    let a = input.position(from: first, offset: n / 4)!
    let b = input.position(from: first, offset: n * 3 / 4)!
    let range = input.textRange(from: a, to: b)!
    jobs.append(ReviewWorkload("selection/closest/\(n)", 3000) {
      let p = input.closestPosition(to: CGPoint(x: 0, y: 12), within: range)!
      return input.offset(from: first, to: p)
    })
    jobs.append(ReviewWorkload("selection/farthest/\(n)", 3000) {
      input.offset(from: first, to: input.position(within: range, farthestIn: .right)!)
    })
    jobs.append(ReviewWorkload("selection/caret/\(n)", 3000) {
      Int(input.caretRect(for: b).midX * 100)
    })
  }
  return jobs
}
