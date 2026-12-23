import AppKit
import LociModel
import SwiftUI

/// Brand and system app artwork, loaded once per image.
@MainActor
enum MarkArt {
  private static var loaded: [String: NSImage] = [:]

  static func model(_ preset: ModelPreset, in scheme: ColorScheme) -> NSImage? {
    let name = "model-" + preset.rawValue
    let suffix = scheme == .dark ? "-dark" : ""
    return switch preset {
    case .openAI: image(name + suffix, extension: "png")
    case .anthropic, .openRouter, .kimi, .siliconFlow: image(name + suffix, extension: "svg")
    case .deepSeek, .volcengine: image(name, extension: "svg")
    case .zhipu, .qwen, .miniMax: image(name, extension: "png")
    case .custom: nil
    }
  }

  static func component(_ component: Component, in scheme: ColorScheme) -> NSImage? {
    switch component {
    case .ytDlp: image("component-yt-dlp", extension: "png")
    case .ffmpeg: image("component-ffmpeg", extension: "png")
    case .quickJS: nil
    }
  }

  private static func image(_ name: String, extension fileType: String) -> NSImage? {
    if let image = loaded[name] { return image }
    guard let url = Bundle.module.url(forResource: name, withExtension: fileType),
      let image = NSImage(contentsOf: url)
    else { return nil }
    loaded[name] = image
    return image
  }
}
