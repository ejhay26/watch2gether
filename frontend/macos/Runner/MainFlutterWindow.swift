import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.title = "JakiFlix"
    self.backgroundColor = NSColor.black
    self.titlebarAppearsTransparent = true
    self.isOpaque = true
    self.collectionBehavior.insert(.fullScreenPrimary)
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
