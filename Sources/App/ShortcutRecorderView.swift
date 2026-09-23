import AppKit
import Carbon
import SwiftUI

struct ShortcutRecorderView: NSViewRepresentable {
    @Binding var shortcut: KeyboardShortcut?

    func makeCoordinator() -> Coordinator {
        Coordinator(shortcut: $shortcut)
    }

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.onChange = { context.coordinator.shortcut.wrappedValue = $0 }
        return button
    }

    func updateNSView(_ nsView: ShortcutRecorderButton, context: Context) {
        nsView.shortcut = shortcut
        nsView.updateTitle()
    }

    final class Coordinator {
        var shortcut: Binding<KeyboardShortcut?>
        init(shortcut: Binding<KeyboardShortcut?>) { self.shortcut = shortcut }
    }
}

final class ShortcutRecorderButton: NSButton {
    var shortcut: KeyboardShortcut?
    var onChange: ((KeyboardShortcut?) -> Void)?
    private var recording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        target = self
        action = #selector(beginRecording)
        bezelStyle = .rounded
        focusRingType = .default
        setAccessibilityLabel("Global shortcut recorder")
        updateTitle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    @objc private func beginRecording() {
        recording = true
        title = "Type shortcut…"
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }

        if event.keyCode == 53 { // Escape
            finishRecording()
            return
        }
        if event.keyCode == 51 || event.keyCode == 117 { // Delete / Forward Delete
            shortcut = nil
            onChange?(nil)
            finishRecording()
            return
        }

        let meaningful = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard !meaningful.isEmpty else {
            NSSound.beep()
            title = "Include ⌘, ⌥, ⌃, or ⇧"
            return
        }

        let spec = KeyboardShortcut(
            keyCode: UInt32(event.keyCode),
            carbonModifiers: carbonFlags(for: event.modifierFlags),
            displayName: displayName(for: event, modifiers: meaningful)
        )
        shortcut = spec
        onChange?(spec)
        finishRecording()
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        updateTitle()
        return super.resignFirstResponder()
    }

    func updateTitle() {
        guard !recording else { return }
        title = shortcut?.displayName ?? "Record Shortcut"
        toolTip = shortcut == nil ? "No global shortcut is registered" : "Click to replace. Press Delete while recording to clear."
        setAccessibilityValue(shortcut?.displayName ?? "Not set")
    }

    private func finishRecording() {
        recording = false
        updateTitle()
        window?.makeFirstResponder(nil)
    }

    private func carbonFlags(for modifiers: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    private func displayName(for event: NSEvent, modifiers: NSEvent.ModifierFlags) -> String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        let special: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫",
            53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑"
        ]
        let key = special[event.keyCode]
            ?? event.charactersIgnoringModifiers?.uppercased()
            ?? "Key \(event.keyCode)"
        return result + key
    }
}
