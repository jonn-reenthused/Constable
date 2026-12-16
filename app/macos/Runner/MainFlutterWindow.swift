import Cocoa
import FlutterMacOS

/// Creates and resolves security-scoped bookmarks so the sandboxed app can
/// reopen recent files across launches.
class BookmarksChannel {
  private var accessed: [URL] = []

  func register(with controller: FlutterViewController) {
    let channel = FlutterMethodChannel(name: "constable/bookmarks", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "save":
        guard let path = call.arguments as? String else {
          result(FlutterError(code: "bad_args", message: "expected path", details: nil))
          return
        }
        do {
          let data = try URL(fileURLWithPath: path)
            .bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
          result(data.base64EncodedString())
        } catch {
          result(FlutterError(code: "bookmark", message: error.localizedDescription, details: nil))
        }
      case "resolve":
        guard let b64 = call.arguments as? String, let data = Data(base64Encoded: b64) else {
          result(FlutterError(code: "bad_args", message: "expected bookmark data", details: nil))
          return
        }
        do {
          var stale = false
          let url = try URL(
            resolvingBookmarkData: data, options: .withSecurityScope,
            relativeTo: nil, bookmarkDataIsStale: &stale)
          if url.startAccessingSecurityScopedResource() {
            self?.accessed.append(url)
          }
          result(url.path)
        } catch {
          result(FlutterError(code: "resolve", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

class MainFlutterWindow: NSWindow {
  private var bookmarksChannel: BookmarksChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    bookmarksChannel = BookmarksChannel()
    bookmarksChannel?.register(with: flutterViewController)

    super.awakeFromNib()
  }
}
