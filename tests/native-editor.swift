import AppKit

// Local AppKit companion for the same guarded child used by editor.cjs.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let window = NSWindow(contentRect: NSRect(x: 16, y: 110, width: 295, height: 124),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.title = "Glance · Local editor test"
let field = NSTextView(frame: NSRect(x: 8, y: 84, width: 279, height: 32))
field.string = "replace"
let other = NSTextField(frame: NSRect(x: 8, y: 57, width: 279, height: 22))
let password = NSSecureTextField(frame: NSRect(x: 8, y: 30, width: 279, height: 22))
for view in [field, other, password] { window.contentView?.addSubview(view) }
let child = Process()
child.executableURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath+"/build/insert-test")
child.arguments = [String(getpid())]
let input = Pipe(), output = Pipe()
child.standardInput = input
child.standardOutput = output
var stages = 0
func verify(_ success: Bool) {
    if !success { print("AppKit test failed at stage", stages); exit(1) }
}
output.fileHandleForReading.readabilityHandler = { handle in
    let data = handle.availableData
    if data.isEmpty { return }
    let stage = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    DispatchQueue.main.async {
        switch stage {
        case "batch":
            verify(field.string == String(repeating: "QA 🌍 Москва 12:30. ", count: 100))
            field.selectAll(nil)
        case "long": verify(field.string == String(repeating: "abcd", count: 800))
        case "move": field.setSelectedRange(NSRange(location: 0, length: 0))
        case "switch": window.makeFirstResponder(other)
        case "secure": window.makeFirstResponder(password)
        case "button": window.makeFirstResponder(nil)
        case "verify": verify(field.string.count == 3200 && other.stringValue.isEmpty && password.stringValue.isEmpty)
        default: exit(2)
        }
        stages += 1
        input.fileHandleForWriting.write(Data("ok\n".utf8))
    }
}
child.terminationHandler = { driver in
    DispatchQueue.main.async {
        verify(driver.terminationStatus == 0 && stages == 7)
        print("AppKit insertion, focus and secure field checks passed")
        exit(0)
    }
}
DispatchQueue.main.async {
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    window.makeFirstResponder(field)
    field.selectAll(nil)
    do { try child.run() } catch { exit(3) }
}
DispatchQueue.main.asyncAfter(deadline: .now()+18) { exit(4) }
app.run()
