import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Keeps the native channel alive for the lifetime of the window.
  private var assetPackStorageChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setFrame(MainFlutterWindow.initialFrame(for: self.screen ?? NSScreen.main), display: true)
    // The editor's timeline, preview and inspector need room; match the
    // Linux/Windows desktop minimum so panels never collapse.
    self.contentMinSize = NSSize(width: 960, height: 620)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerAssetPackStorageChannel(
      messenger: flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
  }

  /// 1360x860 (the Linux default), clamped to and centred on the visible
  /// screen area so small displays still get the whole window.
  private static func initialFrame(for screen: NSScreen?) -> NSRect {
    let preferred = NSSize(width: 1360, height: 860)
    guard let visible = screen?.visibleFrame else {
      return NSRect(origin: NSPoint(x: 80, y: 80), size: preferred)
    }
    let width = min(preferred.width, visible.width)
    let height = min(preferred.height, visible.height)
    return NSRect(
      x: visible.minX + (visible.width - width) / 2,
      y: visible.minY + (visible.height - height) / 2,
      width: width,
      height: height
    )
  }

  /// Mirrors the iOS, Android and Windows runners: reports free space so
  /// asset-pack downloads can fail early instead of filling the disk.
  private func registerAssetPackStorageChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "captioncraft/asset_pack_storage",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "availableBytes" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String,
        !path.isEmpty
      else {
        result(
          FlutterError(
            code: "invalid_path",
            message: "A storage path is required.",
            details: nil
          )
        )
        return
      }
      do {
        let attributes = try FileManager.default.attributesOfFileSystem(
          forPath: path
        )
        let freeBytes = attributes[.systemFreeSize] as? NSNumber
        result(freeBytes?.int64Value)
      } catch {
        result(
          FlutterError(
            code: "storage_probe_failed",
            message: error.localizedDescription,
            details: nil
          )
        )
      }
    }
    assetPackStorageChannel = channel
  }
}
