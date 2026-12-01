import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = NSSize(width: 600, height: 490)
    if let available = (self.screen ?? NSScreen.main)?.visibleFrame {
      self.setContentSize(NSSize(
        width: min(1280, available.width),
        height: min(800, available.height - 32)
      ))
      self.center()
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
