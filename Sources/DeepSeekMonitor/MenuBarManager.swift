import Cocoa
import SwiftUI
import Combine

// MARK: - Menu Bar Manager

@MainActor
final class MenuBarManager: NSObject {
    private var statusItem: NSStatusItem!
    private var panel: FloatingPanel!
    private let statusMenu = NSMenu()
    private var monitor: Any?
    private var autoCloseTimer: Timer?
    private var hoverStateTimer: Timer?
    private var isMouseInsidePanel = false
    private var isMouseInsideDetailPanel = false
    private var lastStatusButtonScreenFrame: NSRect?
    private var cancellables = Set<AnyCancellable>()
    private var notificationObservers: [NSObjectProtocol] = []

    let viewModel = DashboardViewModel()
    private let softwareUpdateController = SoftwareUpdateController()

    private lazy var settingsWindowController: SettingsWindowController = {
        SettingsWindowController(
            viewModel: viewModel,
            softwareUpdateController: softwareUpdateController
        )
    }()

    private lazy var modelDetailWindowController: ModelDetailWindowController = {
        ModelDetailWindowController(viewModel: viewModel)
    }()

    // MARK: - Init

    override init() {
        super.init()
        setupStatusItem()
        setupPanel()
        observeViewModel()
        observeUsageExportDownloads()
        startAutoRefresh()
        UsageExportAutomationService.shared.start()
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }

        updateStatusBarButton(button)
        button.action = #selector(togglePanel)
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        configureStatusMenu()
    }

    private func configureStatusMenu() {
        statusMenu.autoenablesItems = false
        statusMenu.removeAllItems()

        addStatusMenuItem(title: "刷新", action: #selector(manualRefresh), keyEquivalent: "r")
        statusMenu.addItem(.separator())
        addStatusMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q")
    }

    private func addStatusMenuItem(title: String, action: Selector, keyEquivalent: String) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        item.isEnabled = true
        statusMenu.addItem(item)
    }

    // MARK: - Panel

    private func setupPanel() {
        let hostingController = NSHostingController(
            rootView: ContentView(
                viewModel: viewModel,
                onOpenSettings: { [weak self] in self?.openSettings() },
                onOpenModelDetail: { [weak self] model in self?.openModelDetail(model) },
                onClose: { [weak self] in self?.closePanel() }
            )
        )

        panel = FloatingPanel(
            contentViewController: hostingController,
            contentSize: desiredPanelSize
        )
    }

    @objc func togglePanel() {
        guard let button = statusItem.button else { return }

        if NSApp.currentEvent?.type == .rightMouseUp ||
            NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showStatusMenu(button: button)
            return
        }

        if panel.isVisible {
            closePanel()
        } else {
            showPanel(button: button)
        }
    }

    private func showStatusMenu(button: NSStatusBarButton) {
        closePanel()
        statusItem.menu = statusMenu
        button.performClick(nil)
        statusItem.menu = nil
    }

    func showPanel(button: NSStatusBarButton) {
        viewModel.recomputeUsageForCurrentDateIfNeeded()

        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }

        if let screen = button.window?.screen ?? NSScreen.main {
            resizePanelToMatchContent(keepingTopEdge: false)
            let buttonRect = button.window?.convertToScreen(button.convert(button.bounds, to: nil)) ?? .zero
            lastStatusButtonScreenFrame = buttonRect

            var origin = NSPoint(
                x: buttonRect.midX - panel.frame.width / 2,
                y: buttonRect.minY - panel.frame.height - Theme.panelTopGap
            )

            if origin.x < screen.visibleFrame.minX + 4 {
                origin.x = screen.visibleFrame.minX + 4
            }
            if origin.x + panel.frame.width > screen.visibleFrame.maxX - 4 {
                origin.x = screen.visibleFrame.maxX - panel.frame.width - 4
            }

            panel.setFrameOrigin(origin)
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        startHoverStateMonitoring()
        refreshHoverState()
        schedulePanelAutoClose()

        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePanel()
        }
    }

    private func closePanel() {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
        hoverStateTimer?.invalidate()
        hoverStateTimer = nil
        isMouseInsidePanel = false
        isMouseInsideDetailPanel = false
        modelDetailWindowController.close()
        panel.orderOut(nil)
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func schedulePanelAutoClose() {
        autoCloseTimer?.invalidate()
        guard panel.isVisible, shouldPausePanelAutoClose == false else { return }
        let duration = max(1, viewModel.panelResidenceSeconds)
        autoCloseTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePanel()
            }
        }
    }

    private func startHoverStateMonitoring() {
        hoverStateTimer?.invalidate()
        hoverStateTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshHoverState()
            }
        }
    }

    private var shouldPausePanelAutoClose: Bool {
        isMouseInsidePanel || isMouseInsideDetailPanel
    }

    private func refreshHoverState() {
        guard panel.isVisible else { return }

        let mouseLocation = NSEvent.mouseLocation
        let wasPaused = shouldPausePanelAutoClose

        isMouseInsidePanel = panel.frame.contains(mouseLocation)
        if let detailFrame = modelDetailWindowController.visibleFrame {
            isMouseInsideDetailPanel = detailFrame.contains(mouseLocation)
        } else {
            isMouseInsideDetailPanel = false
        }

        let isPaused = shouldPausePanelAutoClose
        if isPaused {
            autoCloseTimer?.invalidate()
            autoCloseTimer = nil
        } else if wasPaused != isPaused || autoCloseTimer == nil {
            schedulePanelAutoClose()
        }
    }

    // MARK: - ViewModel

    private func observeViewModel() {
        viewModel.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshStatusBarText()
                Task { @MainActor [weak self] in
                    self?.resizePanelToMatchContent(keepingTopEdge: true)
                }
            }
            .store(in: &cancellables)

    }

    private func refreshStatusBarText() {
        guard let button = statusItem.button else { return }
        updateStatusBarButton(button)
    }

    private func observeUsageExportDownloads() {
        let observer = NotificationCenter.default.addObserver(
            forName: .usageExportDownloadFinished,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let event = notification.object as? UsageExportDownloadEvent {
                    self.viewModel.importAutomaticUsageExport(event)
                } else {
                    self.viewModel.autoImportUsageIfNeeded()
                }
            }
        }
        notificationObservers.append(observer)
    }

    private lazy var menuBarIcon: NSImage? = {
        let image = Bundle.main.image(forResource: NSImage.Name("DeepSeekMenuBarTemplate"))
            ?? NSImage(
                systemSymbolName: "chart.line.uptrend.xyaxis",
                accessibilityDescription: "DeepSeek Monitor"
            )
        image?.isTemplate = true
        return image
    }()

    private func updateStatusBarButton(_ button: NSStatusBarButton) {
        button.image = menuBarIcon
        button.imageScaling = .scaleProportionallyDown
        button.title = menuBarIcon == nil ? "DS" : ""
        button.imagePosition = menuBarIcon == nil ? .noImage : .imageOnly
        button.toolTip = "DeepSeek Monitor"
        button.setAccessibilityLabel("DeepSeek Monitor")
    }

    func startAutoRefresh() { viewModel.startAutoRefresh() }
    func stopAutoRefresh() { viewModel.stopAutoRefresh() }

    func handleSystemWillSleep() {
        stopAutoRefresh()
        UsageExportAutomationService.shared.pauseForSleep()
    }

    func handleSystemDidWake() {
        startAutoRefresh()
        UsageExportAutomationService.shared.resumeAfterWake()
    }

    @objc private func manualRefresh() { Task { await viewModel.refresh() } }
    @objc private func openSettings() {
        presentSettingsWindow()
    }

    private func presentSettingsWindow() {
        if panel.isVisible {
            let frame = panel.frame
            let screen = panel.screen ?? NSScreen.main
            closePanel()
            settingsWindowController.show(anchorFrame: frame, screen: screen)
            return
        }

        if let button = statusItem.button,
           let buttonWindow = button.window {
            let frame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            lastStatusButtonScreenFrame = frame
            settingsWindowController.show(anchorFrame: frame, screen: buttonWindow.screen ?? NSScreen.main)
            return
        }

        settingsWindowController.show(anchorFrame: lastStatusButtonScreenFrame, screen: NSScreen.main)
    }
    func openModelDetail(_ model: DeepSeekModel) {
        guard panel.isVisible else { return }
        modelDetailWindowController.show(for: model, anchoredTo: panel)
    }

    func handleDeepLink(url: URL) {
        guard let host = url.host else { return }

        if host == "settings" {
            presentSettingsWindow()
            return
        }

        let model: DeepSeekModel
        switch host {
        case "flash", "v4-flash": model = .flash
        case "pro": model = .pro
        default: return
        }

        closePanel()
        openModelDetailFromWidget(model)
    }

    private func openModelDetailFromWidget(_ model: DeepSeekModel) {
        let mouseLocation = NSEvent.mouseLocation
        let anchorFrame = widgetFrame(containing: mouseLocation) ?? estimatedWidgetFrame(from: mouseLocation, model: model)
        let screen = NSScreen.screens.first { $0.frame.contains(mouseLocation) } ?? NSScreen.main
        NSApp.activate(ignoringOtherApps: true)
        modelDetailWindowController.show(for: model, anchoredTo: anchorFrame, screen: screen)
    }

    private func widgetFrame(containing point: NSPoint) -> NSRect? {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        let candidates = windows.compactMap { window -> NSRect? in
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? CGFloat,
                  let y = bounds["Y"] as? CGFloat,
                  let width = bounds["Width"] as? CGFloat,
                  let height = bounds["Height"] as? CGFloat else {
                return nil
            }

            let maxScreenY = NSScreen.screens.map(\.frame.maxY).max() ?? 0
            let frame = NSRect(x: x, y: maxScreenY - y - height, width: width, height: height)
            guard frame.contains(point),
                  (300...420).contains(width),
                  (120...210).contains(height) else {
                return nil
            }
            return frame
        }

        return candidates.min { $0.width * $0.height < $1.width * $1.height }
    }

    private func estimatedWidgetFrame(from point: NSPoint, model: DeepSeekModel) -> NSRect {
        let widgetSize = NSSize(width: 344, height: 154)
        let modelRowLeftXOffsetFromWidgetLeft: CGFloat = 188
        let clickYOffsetFromWidgetBottom: CGFloat = model == .flash ? 96 : 50
        return NSRect(
            x: point.x - modelRowLeftXOffsetFromWidgetLeft,
            y: point.y - clickYOffsetFromWidgetBottom,
            width: widgetSize.width,
            height: widgetSize.height
        )
    }
    @objc private func quitApp() { NSApplication.shared.terminate(nil) }

    func cleanup() {
        stopAutoRefresh()
        UsageExportAutomationService.shared.stop()
        UsageExportAutomationService.shared.closeWindow()
        closePanel()
        modelDetailWindowController.close()
        if let monitor = monitor { NSEvent.removeMonitor(monitor) }
        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        notificationObservers.removeAll()
        cancellables.removeAll()
        NotificationCenter.default.removeObserver(self)
        if let button = statusItem.button {
            button.action = nil
            button.target = nil
        }
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}

private extension MenuBarManager {
    var desiredPanelSize: NSSize {
        NSSize(
            width: Theme.panelWidth,
            height: viewModel.hasAPIKey ? Theme.panelDashboardHeight : Theme.panelEmptyHeight
        )
    }

    func resizePanelToMatchContent(keepingTopEdge: Bool) {
        guard panel != nil else { return }
        let newSize = desiredPanelSize
        guard panel.frame.size != newSize else { return }

        let oldFrame = panel.frame
        var newOrigin = oldFrame.origin
        if keepingTopEdge {
            newOrigin.y = oldFrame.maxY - newSize.height
        }

        panel.setFrame(NSRect(origin: newOrigin, size: newSize), display: true, animate: panel.isVisible)
    }
}

// MARK: - Floating Panel

private final class FloatingPanel: NSWindow {
    init(contentViewController: NSViewController, contentSize: NSSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.contentViewController = contentViewController
        self.setContentSize(contentSize)
        self.contentViewController?.view.wantsLayer = true
        self.contentViewController?.view.layer?.cornerRadius = Theme.panelCornerRadius
        self.contentViewController?.view.layer?.masksToBounds = true
        self.contentView?.wantsLayer = true
        self.contentView?.layer?.cornerRadius = Theme.panelCornerRadius
        self.contentView?.layer?.masksToBounds = true
        self.contentView?.superview?.wantsLayer = true
        self.contentView?.superview?.layer?.cornerRadius = Theme.panelCornerRadius

        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isReleasedWhenClosed = false
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
