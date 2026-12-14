import AppKit
import SwiftUI

private final class NonActivatingMenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

/// Hosts the SwiftUI menu bar UI in a non-activating NSPanel that opens in the active Space or over full-screen apps without switching desktops.
@MainActor
final class MenuBarPanelController: NSObject {
    private let panel: NonActivatingMenuBarPanel
    private let hostingController: NSHostingController<MenuBarPopoverView>
    private let visualEffectView: NSVisualEffectView
    private weak var statusButton: NSStatusBarButton?

    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var sizeObserverTask: Task<Void, Never>?
    private var lastHeight: CGFloat = 0

    var isShown: Bool { panel.isVisible }

    init(rootView: MenuBarPopoverView) {
        self.hostingController = NSHostingController(rootView: rootView)
        self.hostingController.sizingOptions = [.preferredContentSize]

        let vev = NSVisualEffectView()
        vev.material = .popover
        vev.blendingMode = .behindWindow
        vev.state = .active
        vev.wantsLayer = true
        vev.layer?.cornerRadius = 16
        vev.layer?.masksToBounds = true
        vev.layer?.borderWidth = 0.75
        vev.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
        self.visualEffectView = vev

        let initialSize = hostingController.view.fittingSize
        let panel = NonActivatingMenuBarPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        self.panel = panel

        super.init()

        vev.frame = NSRect(origin: .zero, size: initialSize)
        vev.autoresizingMask = [.width, .height]

        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        vev.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: vev.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: vev.trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: vev.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: vev.bottomAnchor)
        ])

        panel.contentView = vev
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if panel.isVisible {
            close()
        } else {
            show(relativeTo: button)
        }
    }

    func show(relativeTo button: NSStatusBarButton) {
        self.statusButton = button
        repositionPanel(relativeTo: button, animated: false)
        panel.orderFrontRegardless()
        panel.makeKey()
        startMonitors()
        startSizeTracking()
    }

    func close() {
        sizeObserverTask?.cancel()
        sizeObserverTask = nil
        stopMonitors()
        panel.orderOut(nil)
    }

    private func repositionPanel(relativeTo button: NSStatusBarButton, animated: Bool) {
        guard let buttonWindow = button.window else { return }
        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)

        hostingController.view.layoutSubtreeIfNeeded()
        let contentSize = hostingController.view.fittingSize
        let width = max(340, contentSize.width)
        let height = max(120, contentSize.height)
        lastHeight = height

        let screenFrame = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = buttonScreenRect.midX - (width / 2)
        x = min(x, screenFrame.maxX - width - 8)
        x = max(x, screenFrame.minX + 8)

        let y = buttonScreenRect.minY - height - 6
        let targetFrame = NSRect(x: round(x), y: round(y), width: round(width), height: round(height))
        panel.setFrame(targetFrame, display: true, animate: animated)
    }

    private func startSizeTracking() {
        sizeObserverTask?.cancel()
        sizeObserverTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.panel.isVisible, let button = self.statusButton else { break }
                self.hostingController.view.layoutSubtreeIfNeeded()
                let newHeight = self.hostingController.view.fittingSize.height
                if abs(newHeight - self.lastHeight) > 1.0 {
                    self.repositionPanel(relativeTo: button, animated: false)
                }
            }
        }
    }

    private func startMonitors() {
        if globalMouseMonitor == nil {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.panel.isVisible else { return }
                    let mouseLoc = NSEvent.mouseLocation
                    if let button = self.statusButton, let bWin = button.window {
                        let bRect = bWin.convertToScreen(button.convert(button.bounds, to: nil))
                        if bRect.contains(mouseLoc) {
                            return
                        }
                    }
                    self.close()
                }
            }
        }

        if localKeyMonitor == nil {
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 { // Escape
                    self?.close()
                    return nil
                }
                return event
            }
        }
    }

    private func stopMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
