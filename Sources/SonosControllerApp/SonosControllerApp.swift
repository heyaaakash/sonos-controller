import SwiftUI
import AppKit
import SonosKit

#if !SCREENSHOT_RENDERER
@main
struct SonosControllerEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
#endif

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let controller = SonosController()
    private var statusItem: NSStatusItem!
    private var panelController: MenuBarPanelController!
    private var mainWindow: NSWindow?
    private var statusObservationTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller.start()

        setupStatusItemAndPanel()
        observeStreamingStateForIcon()

        // Show the anchored menu bar panel right beneath the menu icon on launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, let button = self.statusItem.button else { return }
            self.panelController.show(relativeTo: button)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusObservationTask?.cancel()
        panelController?.close()
        controller.shutdown()
    }

    // MARK: - Status Bar & Space-Independent Menu Panel

    private func setupStatusItemAndPanel() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.action = #selector(handleStatusItemClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            updateStatusIcon()
        }

        let rootView = MenuBarPopoverView(
            controller: controller,
            onOpenFullController: { [weak self] in
                self?.panelController.close()
                self?.showMainWindow()
            },
            onQuit: { [weak self] in
                self?.panelController.close()
                self?.controller.shutdown()
                NSApp.terminate(nil)
            }
        )
        panelController = MenuBarPanelController(rootView: rootView)
    }

    private func observeStreamingStateForIcon() {
        statusObservationTask = Task { [weak self] in
            var lastStreaming: Bool?
            while !Task.isCancelled {
                guard let self else { break }
                let current = self.controller.isStreamingMacAudio
                if current != lastStreaming {
                    lastStreaming = current
                    self.updateStatusIcon()
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let symbolName = controller.isStreamingMacAudio ? "hifispeaker.2.fill" : "hifispeaker.fill"
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Sonos Controller")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image
        button.title = controller.isStreamingMacAudio ? " Live" : ""
        button.imagePosition = .imageLeading
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Open Full Controller", action: #selector(menuOpenMainWindow), keyEquivalent: "")
            menu.addItem(withTitle: controller.isStreamingMacAudio ? "Stop Mac Audio Stream" : "Stream Mac Audio", action: #selector(menuToggleStream), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Sonos Controller", action: #selector(menuQuit), keyEquivalent: "q")
            menu.items.forEach { $0.target = self }
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }

        panelController.toggle(relativeTo: sender)
    }

    @objc private func menuOpenMainWindow() {
        showMainWindow()
    }

    @objc private func menuToggleStream() {
        Task { await controller.toggleMacAudioStream() }
    }

    @objc private func menuQuit() {
        panelController.close()
        controller.shutdown()
        NSApp.terminate(nil)
    }

    // MARK: - Full Controller Window

    private func showMainWindow() {
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let content = FullControllerView(controller: controller)
        let hosting = NSHostingController(rootView: content)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Sonos Controller"
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 840, height: 560)
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.mainWindow = window
    }

    func windowWillClose(_ notification: Notification) {
        // Keep accessory policy so menu bar clicks never trigger Space switching.
    }
}
