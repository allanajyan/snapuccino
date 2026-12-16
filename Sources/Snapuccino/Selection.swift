import AppKit
import ScreenCaptureKit

enum SelectionMode: Int, CaseIterable {
    case area = 1, window, display
    var title: String {
        switch self { case .area: return "Area"; case .window: return "Window"; case .display: return "Screen" }
    }
}

enum CaptureTarget {
    case display(SCDisplay, CGRect?)
    case window(SCWindow)

    func configuration(recording: Bool) -> (SCContentFilter, SCStreamConfiguration) {
        let filter: SCContentFilter
        let region: CGRect?
        switch self {
        case let .display(display, rect):
            filter = SCContentFilter(display: display, excludingWindows: [])
            region = rect
        case let .window(window):
            filter = SCContentFilter(desktopIndependentWindow: window)
            region = nil
        }
        let config = SCStreamConfiguration()
        let size = region?.size ?? filter.contentRect.size
        if let region { config.sourceRect = region }
        let nativeScale = max(1, CGFloat(filter.pointPixelScale))
        let scale = recording ? min(nativeScale, 2560 / max(size.width, 1), 1440 / max(size.height, 1)) : nativeScale
        func pixels(_ value: CGFloat) -> Int {
            let n = max(2, Int((value * scale).rounded()))
            return recording ? n / 2 * 2 : n
        }
        config.width = pixels(size.width)
        config.height = pixels(size.height)
        config.showsCursor = recording
        config.ignoreShadowsSingleWindow = true
        return (filter, config)
    }
}

@MainActor final class CapturePicker {
    private let content: SCShareableContent
    private let recording: Bool
    private let onDone: (CaptureTarget?) -> Void
    private var panels: [PickerPanel] = []
    private var views: [SelectionView] = []
    private var windows: [SCWindow] = []
    private var mode: SelectionMode
    private var selectedWindow: SCWindow?
    private var monitor: Any?
    private var screenObserver: NSObjectProtocol?
    private var finished = false

    init(content: SCShareableContent, initialMode: SelectionMode, recording: Bool, onDone: @escaping (CaptureTarget?) -> Void) {
        self.content = content
        self.mode = initialMode
        self.recording = recording
        self.onDone = onDone

        // CG window order is front to back; get it before adding our own overlays.
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let orderedIDs = info.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
        let allowed = content.windows.filter { $0.isOnScreen && $0.owningApplication != nil && $0.frame.width >= 20 && $0.frame.height >= 20 }
        let byID = Dictionary(allowed.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        windows = orderedIDs.compactMap { byID[$0] }
        let remaining = allowed.filter { candidate in !orderedIDs.contains(candidate.windowID) }
        windows.append(contentsOf: remaining)

        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let panel = PickerPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false, screen: screen)
            panel.setFrame(screen.frame, display: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            panel.acceptsMouseMovedEvents = true
            let view = SelectionView(screen: screen, display: display, recording: recording)
            view.picker = self
            view.mode = initialMode
            panel.contentView = view
            panels.append(panel)
            views.append(view)
        }
    }

    func show() {
        guard !panels.isEmpty else { finish(nil); return }
        for panel in panels { panel.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        if let key = panels.first(where: { $0.frame.contains(mouse) }) ?? panels.first {
            key.makeKeyAndOrderFront(nil)
            key.makeFirstResponder(key.contentView)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.handleKey(event) { return nil }
            return event
        }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finish(nil) }
        }
        updateHover()
    }

    func setMode(_ mode: SelectionMode) {
        self.mode = mode
        selectedWindow = nil
        for view in views { view.mode = mode; view.resetSelection() }
        updateHover()
    }

    private func updateHover() {
        let global = NSEvent.mouseLocation
        if let view = views.first(where: { $0.screen.frame.contains(global) }) {
            let point = CGPoint(x: global.x - view.screen.frame.minX, y: view.screen.frame.maxY - global.y)
            hover(view: view, point: point)
        }
    }

    func hover(view: SelectionView, point: CGPoint) {
        guard mode == .window else { return }
        let cg = CGDisplayBounds(view.display.displayID)
        let absolute = CGPoint(x: cg.minX + point.x, y: cg.minY + point.y)
        selectedWindow = windows.first(where: { $0.frame.contains(absolute) })
        redrawWindows()
    }

    private func redrawWindows() {
        for view in views { view.highlight(window: selectedWindow) }
    }

    func click(view: SelectionView, point: CGPoint) {
        switch mode {
        case .area: break
        case .display: finish(.display(view.display, nil))
        case .window:
            hover(view: view, point: point)
            if let selectedWindow { finish(.window(selectedWindow)) }
        }
    }

    func select(view: SelectionView, rect: CGRect) {
        guard mode == .area, rect.width >= 8, rect.height >= 8 else { return }
        finish(.display(view.display, rect))
    }

    func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: finish(nil); return true
        case 18: setMode(.area); return true
        case 19: setMode(.window); return true
        case 20: setMode(.display); return true
        case 49: setMode(SelectionMode(rawValue: mode.rawValue % 3 + 1) ?? .area); return true
        case 48 where mode == .window:
            guard !windows.isEmpty else { return true }
            let index = selectedWindow.flatMap { selected in windows.firstIndex(where: { $0.windowID == selected.windowID }) }
            let direction = event.modifierFlags.contains(.shift) ? -1 : 1
            let next = ((index ?? (direction == 1 ? -1 : 0)) + direction + windows.count) % windows.count
            selectedWindow = windows[next]
            redrawWindows()
            return true
        case 36, 76:
            if mode == .window, let selectedWindow { finish(.window(selectedWindow)); return true }
            if mode == .display, let v = views.first(where: { $0.screen.frame.contains(NSEvent.mouseLocation) }) {
                finish(.display(v.display, nil)); return true
            }
            return true
        default: return false
        }
    }

    private func finish(_ target: CaptureTarget?) {
        guard !finished else { return }
        finished = true
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver); self.screenObserver = nil }
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        views.removeAll()
        onDone(target)
    }
}

final class PickerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor final class SelectionView: NSView {
    let screen: NSScreen
    let display: SCDisplay
    let recording: Bool
    weak var picker: CapturePicker?
    var mode: SelectionMode = .area { didSet { needsDisplay = true; window?.invalidateCursorRects(for: self) } }
    private var start: CGPoint?
    private var end: CGPoint?
    private var windowRect: CGRect?
    private var windowTitle = ""
    private var tracking: NSTrackingArea?
    private let accent = NSColor(srgbRed: 0.93, green: 0.57, blue: 0.29, alpha: 1)
    private var toolbarRect: CGRect { CGRect(x: max(8, (bounds.width - 334) / 2), y: 25, width: 334, height: 44) }

    init(screen: NSScreen, display: SCDisplay, recording: Bool) {
        self.screen = screen; self.display = display; self.recording = recording
        super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: mode == .area ? .crosshair : .pointingHand) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t); tracking = t
    }
    func resetSelection() { start = nil; end = nil; windowRect = nil; windowTitle = ""; needsDisplay = true }
    func highlight(window target: SCWindow?) {
        guard let target else { windowRect = nil; windowTitle = ""; needsDisplay = true; return }
        let displayBounds = CGDisplayBounds(display.displayID)
        let localRect = target.frame.offsetBy(dx: -displayBounds.minX, dy: -displayBounds.minY)
        windowRect = localRect.intersection(bounds)
        let title = target.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let app = target.owningApplication?.applicationName ?? "Window"
        windowTitle = title.isEmpty ? app : "\(app) · \(title)"
        needsDisplay = true
    }
    private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private var region: CGRect? {
        guard let a = start, let b = end else { return nil }
        return CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y)).intersection(bounds)
    }
    override func mouseMoved(with event: NSEvent) { picker?.hover(view: self, point: location(event)) }
    override func mouseEntered(with event: NSEvent) { picker?.hover(view: self, point: location(event)) }
    override func mouseDown(with event: NSEvent) {
        let p = location(event)
        window?.makeKey(); window?.makeFirstResponder(self)
        if toolbarRect.contains(p) {
            let index = min(2, max(0, Int((p.x - toolbarRect.minX) / (toolbarRect.width / 3))))
            picker?.setMode(SelectionMode(rawValue: index + 1) ?? .area)
            return
        }
        if mode == .area { start = p; end = p; needsDisplay = true }
        else { picker?.click(view: self, point: p) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard mode == .area, start != nil else { return }
        let p = location(event)
        end = CGPoint(x: min(bounds.maxX, max(bounds.minX,p.x)), y: min(bounds.maxY,max(bounds.minY,p.y)))
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard mode == .area, start != nil else { return }
        mouseDragged(with: event)
        if let rect = region, rect.width >= 8, rect.height >= 8 { picker?.select(view: self, rect: rect) }
        else { resetSelection() }
    }
    override func keyDown(with event: NSEvent) { if picker?.handleKey(event) != true { super.keyDown(with: event) } }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // Clear the backing pixels on every redraw. Never paint an opaque gray sheet.
        context.clear(bounds)
        // A tiny alpha accepts mouse events without visibly hiding the desktop.
        context.setFillColor(NSColor.black.withAlphaComponent(0.015).cgColor)
        context.fill(bounds)
        var rect: CGRect?
        switch mode {
        case .area: rect = region
        case .window: rect = windowRect
        case .display: rect = bounds.insetBy(dx: 3, dy: 3)
        }
        if let r = rect, !r.isNull, !r.isEmpty {
            if mode != .display {
                let mask = CGMutablePath()
                mask.addRect(bounds); mask.addRect(r)
                context.addPath(mask); context.setFillColor(NSColor.black.withAlphaComponent(0.23).cgColor)
                context.fillPath(using: .evenOdd)
            }
            context.setStrokeColor(accent.cgColor); context.setLineWidth(2)
            context.stroke(r.insetBy(dx: 1, dy: 1))
            if mode == .area {
                context.setFillColor(accent.cgColor)
                for p in [CGPoint(x:r.minX,y:r.minY), CGPoint(x:r.maxX,y:r.minY), CGPoint(x:r.minX,y:r.maxY), CGPoint(x:r.maxX,y:r.maxY)] {
                    context.fill(CGRect(x:p.x-3,y:p.y-3,width:6,height:6))
                }
                let scale = screen.backingScaleFactor
                badge("\(Int((r.width * scale).rounded())) × \(Int((r.height * scale).rounded())) px", at: CGPoint(x: r.midX, y: max(80, r.minY - 26)))
            } else if mode == .window {
                badge(windowTitle, at: CGPoint(x: r.midX, y: max(80, r.minY + 8)))
            } else {
                badge(screen.localizedName, at: CGPoint(x: bounds.midX, y: bounds.midY))
            }
        }

        NSColor(srgbRed: 0.20, green: 0.13, blue: 0.10, alpha: 0.96).setFill()
        NSBezierPath(roundedRect: toolbarRect, xRadius: 12, yRadius: 12).fill()
        for option in SelectionMode.allCases {
            let w = toolbarRect.width / 3
            let tab = CGRect(x: toolbarRect.minX + CGFloat(option.rawValue-1)*w+4, y: toolbarRect.minY+4, width:w-8, height:toolbarRect.height-8)
            if option == mode {
                accent.setFill(); NSBezierPath(roundedRect:tab,xRadius:8,yRadius:8).fill()
            }
            let title = "\(option.rawValue)  \(option.title)"
            let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:13,weight:.semibold), .foregroundColor:option == mode ? NSColor.black : NSColor.white]
            let size = title.size(withAttributes:attrs)
            title.draw(at: CGPoint(x:tab.midX-size.width/2,y:tab.midY-size.height/2),withAttributes:attrs)
        }
        let verb = recording ? "record" : "capture"
        let instruction: String
        switch mode {
        case .area: instruction = "Drag on any screen to \(verb)  ·  Esc cancels"
        case .window: instruction = "Click a window or Tab to cycle + Return  ·  Esc cancels"
        case .display: instruction = "Click any display to \(verb)  ·  Esc cancels"
        }
        badge(instruction,at:CGPoint(x:bounds.midX,y:toolbarRect.maxY+7))
    }
    private func badge(_ text: String, at center: CGPoint) {
        guard !text.isEmpty else { return }
        let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:12,weight:.medium),.foregroundColor:NSColor.white]
        let value = String(text.prefix(80))
        let s = value.size(withAttributes:attrs)
        let width = s.width+18
        let r = CGRect(x:max(4,min(bounds.width-width-4,center.x-width/2)),y:min(bounds.height-s.height-12,center.y),width:width,height:s.height+8)
        NSColor.black.withAlphaComponent(0.82).setFill(); NSBezierPath(roundedRect:r,xRadius:6,yRadius:6).fill()
        value.draw(at:CGPoint(x:r.minX+9,y:r.minY+4),withAttributes:attrs)
    }
}
