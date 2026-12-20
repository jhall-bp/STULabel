// Copyright 2018 Stephan Tolksdorf

import Foundation
import SnapshotTesting
import STULabel.ImageUtils
import STULabelSwift
import Testing

extension Snapshotting where Value == UIImage, Format == UIImage {
  /// Use a separate reference only for images that render differently on Catalyst.
  var platformReference: Self {
    #if targetEnvironment(macCatalyst)
      var strategy = self
      strategy.pathExtension = "macCatalyst.png"
      return strategy
    #else
      return self
    #endif
  }
}

extension Trait where Self == ConditionTrait {
  // SnapshotTesting also creates a UIWindow when capturing a UIView.
  static var requiresWindow: Self {
    .disabled(if: ProcessInfo.processInfo.isMacCatalystApp, "The hostless Catalyst runner cannot create a UIWindow.")
  }
}

typealias StringAttributes = [NSAttributedString.Key: Any]

func firstAccessibilitySubelement(of container: UIAccessibilityElement) -> UIAccessibilityElement? {
  container.accessibilityElements?.first as? UIAccessibilityElement
}

extension NSAttributedString {
  convenience init(_ strings: [(String, StringAttributes)], _ attributes: StringAttributes = [:]) {
    let string = NSMutableAttributedString()
    for (str, attr) in strings {
      string.append(NSAttributedString(string: str, attributes: attr))
    }
    string.addAttributes(attributes, range: NSRange(0..<string.length))
    self.init(attributedString: string)
  }
}

func createImage(
  _ size: CGSize, scale: CGFloat, backgroundColor: UIColor? = nil,
  _ format: STUCGImageFormat.Predefined,
  _ closure: @convention(block) (CGContext) -> Void
)
  -> UIImage
{

  let options: STUCGImageFormat.Options = backgroundColor == nil ? [] : [.withoutAlphaChannel]
  let cgImage = stu_createCGImage(
    size: size, scale: scale, backgroundColor: backgroundColor?.cgColor,
    STUCGImageFormat(format, options), closure)!
  return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
}

extension CGPoint {
  static prefix func - (_ point: CGPoint) -> CGPoint {
    return CGPoint(x: -point.x, y: -point.y)
  }
}

extension CGRect {
  func insetBy(_ value: CGFloat) -> CGRect {
    return self.insetBy(dx: value, dy: value)
  }
}

func ceilToScale(_ value: CGFloat, _ scale: CGFloat) -> CGFloat {
  return ceil(value * scale) / scale
}

func floorToScale(_ value: CGFloat, _ scale: CGFloat) -> CGFloat {
  return floor(value * scale) / scale
}

func ceilToScale(_ rect: CGRect, _ scale: CGFloat) -> CGRect {
  let minX = floorToScale(rect.origin.x, scale)
  let minY = floorToScale(rect.origin.y, scale)
  let maxX = ceilToScale(rect.origin.x + rect.size.width, scale)
  let maxY = ceilToScale(rect.origin.y + rect.size.height, scale)
  return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}
