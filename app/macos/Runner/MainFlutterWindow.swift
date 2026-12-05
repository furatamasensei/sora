import Cocoa
import CoreGraphics
import FlutterMacOS
import ScreenCaptureKit

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // sora/screen: the screen as a JPEG (see ScreenShot), for the lihat_layar tool.
    let screen = FlutterMethodChannel(
      name: "sora/screen",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    screen.setMethodCallHandler { call, result in
      guard call.method == "capture" else {
        result(FlutterMethodNotImplemented)
        return
      }
      ScreenShot.capture(result)
    }

    super.awakeFromNib()
  }
}

/// The screen as a JPEG under 1.1 MB (its base64 stays inside the chat's 1.5 MB limit), like the host's Rust screenshot.
private enum ScreenShot {
  static func capture(_ result: @escaping FlutterResult) {
    guard CGPreflightScreenCaptureAccess() else {
      CGRequestScreenCaptureAccess()
      result(FlutterError(code: "denied", message: "izin tangkapan layar ditolak", details: nil))
      return
    }
    SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
      guard let display = content?.displays.first else {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "capture", message: "layar ini tidak bisa dilihat",
              details: error?.localizedDescription))
        }
        return
      }
      let config = SCStreamConfiguration()
      config.width = display.width
      config.height = display.height
      config.showsCursor = false
      SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: display, excludingWindows: []),
        configuration: config
      ) { image, error in
        let jpeg = image.flatMap(encode)
        DispatchQueue.main.async {
          if let jpeg = jpeg {
            result(FlutterStandardTypedData(bytes: jpeg))
          } else {
            result(
              FlutterError(
                code: "encode", message: "tangkapan layar gagal",
                details: error?.localizedDescription))
          }
        }
      }
    }
  }

  /// Full size first, then 3/4 each round until it fits the size limit.
  private static func encode(_ shot: CGImage) -> Data? {
    var scale: CGFloat = 1
    while true {
      let width = max(Int(CGFloat(shot.width) * scale), 1)
      let height = max(Int(CGFloat(shot.height) * scale), 1)
      guard
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0)
      else { return nil }
      rep.size = NSSize(width: width, height: height)
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
      NSGraphicsContext.current?.imageInterpolation = .high
      NSImage(cgImage: shot, size: rep.size).draw(in: NSRect(x: 0, y: 0, width: width, height: height))
      NSGraphicsContext.restoreGraphicsState()
      guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
      else { return nil }
      if data.count <= 1_100_000 || width <= 640 { return data }
      scale *= 0.75
    }
  }
}
