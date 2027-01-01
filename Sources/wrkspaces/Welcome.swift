import AppKit

/// Shown while macOS does not let wrkspaces move windows: without that nothing works, and a "!" in
/// the menu bar was too easy to miss. Goes away by itself once access is given.
final class Welcome: NSObject {
    let window: NSWindow
    private let onOpenSettings: () -> Void, onRelaunch: () -> Void, onQuit: () -> Void

    init(onOpenSettings: @escaping () -> Void, onRelaunch: @escaping () -> Void, onQuit: @escaping () -> Void) {
        (self.onOpenSettings, self.onRelaunch, self.onQuit) = (onOpenSettings, onRelaunch, onQuit)
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init()
        window.title = "Welcome to wrkspaces"  // read by VoiceOver, not drawn
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)  // like the grid, whatever the system theme
        window.backgroundColor = GridView.Ink.panel

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        let title = label("Welcome to wrkspaces", .systemFont(ofSize: 20, weight: .bold), GridView.Ink.text)
        let why = label("macOS asks for your permission before an app can move windows. Turn on wrkspaces in the Accessibility list.",
                        .systemFont(ofSize: 13), GridView.Ink.dim)
        let open = NSButton(title: "Open System Settings", target: self, action: #selector(openSettings))
        open.controlSize = .large
        open.keyEquivalent = "\r"
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        let waiting = NSStackView(views: [spinner, label("Waiting for permission…", .systemFont(ofSize: 12), GridView.Ink.faint)])
        // macOS may only tell a new process: the way out when it is on and nothing happens.
        let relaunch = link("Already on? Relaunch", #selector(relaunchApp)), quit = link("Quit", #selector(quitApp))
        relaunch.isHidden = Bundle.main.bundleIdentifier == nil  // `swift run`
        let links = NSStackView(views: [relaunch, quit])
        links.spacing = 20

        let stack = NSStackView(views: [icon, title, why, open, waiting, links])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(6, after: title)
        stack.setCustomSpacing(20, after: why)
        stack.setCustomSpacing(16, after: open)
        stack.setCustomSpacing(20, after: waiting)
        stack.edgeInsets = NSEdgeInsets(top: 36, left: 0, bottom: 22, right: 0)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 72), icon.heightAnchor.constraint(equalToConstant: 72),
            why.widthAnchor.constraint(equalToConstant: 320), stack.widthAnchor.constraint(equalToConstant: 400),
        ])
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    func show() {
        if !window.isVisible { window.center() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func label(_ s: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        (l.font, l.textColor, l.alignment, l.isSelectable) = (font, color, .center, false)
        return l
    }

    private func link(_ s: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: s, target: self, action: action)
        b.isBordered = false
        b.attributedTitle = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: GridView.Ink.dim])
        return b
    }

    @objc private func openSettings() { onOpenSettings() }
    @objc private func relaunchApp() { onRelaunch() }
    @objc private func quitApp() { onQuit() }
}
