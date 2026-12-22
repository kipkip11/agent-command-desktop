import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    let defaultSize = NSSize(width: 1360, height: 860)
    self.minSize = NSSize(width: 900, height: 620)
    self.title = "Agent Command"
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

    super.awakeFromNib()
  }
}
