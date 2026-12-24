import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    let defaultSize = NSSize(width: 1360, height: 860)
    self.minSize = NSSize(width: 900, height: 620)
    self.title = "HQ AI Studio"
    // Seamless macOS Sequoia chrome: integrate sidebar & toolbar cleanly under traffic lights
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.isMovableByWindowBackground = false

    if let screenFrame = NSScreen.main?.visibleFrame {
      let width = min(defaultSize.width, screenFrame.width - 48)
      let height = min(defaultSize.height, screenFrame.height - 48)
      let originX = screenFrame.origin.x + (screenFrame.width - width) / 2.0
      let originY = screenFrame.origin.y + (screenFrame.height - height) / 2.0
      self.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
    } else {
      self.setContentSize(defaultSize)
      self.center()
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
    AgentVoicePlugin.register(
      with: flutterViewController.registrar(forPlugin: "AgentVoicePlugin")
    )

    let clipChannel = FlutterMethodChannel(
      name: "hq.clipboard/image",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    clipChannel.setMethodCallHandler { call, result in
      if call.method == "readImage" {
        let pb = NSPasteboard.general
        // 1. Check copied image files from Finder first
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
          let exts: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "bmp"]
          let paths = urls.filter { exts.contains($0.pathExtension.lowercased()) }.map { $0.path }
          if !paths.isEmpty {
            result(["files": paths])
            return
          }
        }
        // 2. Check raw clipboard image (Screenshots, Chrome/Safari Copy Image, Preview)
        if let pngData = pb.data(forType: .png) {
          result(["bytes": FlutterStandardTypedData(bytes: pngData)])
          return
        }
        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
          result(["bytes": FlutterStandardTypedData(bytes: pngData)])
          return
        }
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let pngData = rep.representation(using: .png, properties: [:]) {
          result(["bytes": FlutterStandardTypedData(bytes: pngData)])
          return
        }
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
}
