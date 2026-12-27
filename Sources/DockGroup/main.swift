// The program behind each group in the Dock.
import AppKit
import DockPopup

guard let url = Bundle.main.url(forResource: GroupContents.fileName, withExtension: nil),
      let data = try? Data(contentsOf: url),
      let contents = try? PropertyListDecoder().decode(GroupContents.self, from: data) else { exit(1) }
let controller = PopupController(contents: contents)
NSApplication.shared.delegate = controller
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
