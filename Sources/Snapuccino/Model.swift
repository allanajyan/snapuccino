import AppKit
import SwiftUI
import Carbon
import ScreenCaptureKit
import UniformTypeIdentifiers

enum CaptureAction: Int, CaseIterable, Identifiable {
    case annotate = 1, quick, full, window, recordArea, recordFull, stop
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .annotate: return "Capture & annotate"
        case .quick: return "Quick screenshot"
        case .full: return "Full screen"
        case .window: return "Capture window"
        case .recordArea: return "Record area"
        case .recordFull: return "Record screen"
        case .stop: return "Stop recording"
        }
    }
    var icon: String {
        switch self {
        case .annotate: return "crop"
        case .quick: return "camera"
        case .full: return "display"
        case .window: return "macwindow"
        case .recordArea: return "video"
        case .recordFull: return "record.circle"
        case .stop: return "stop.circle"
        }
    }
}

struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var label: String
    static func standard(_ a: CaptureAction) -> Shortcut {
        let keys: [UInt32] = [18, 19, 20, 21, 23, 22, 26]
        return Shortcut(key: keys[a.rawValue - 1], modifiers: UInt32(controlKey | optionKey), label: "⌃⌥\(a.rawValue)")
    }
    static func from(_ event: NSEvent) -> Shortcut? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) || flags.contains(.control) || flags.contains(.option) else { return nil }
        var m: UInt32 = 0
        var names = ""
        for (flag, bit, glyph) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] {
            if flags.contains(flag) { m |= UInt32(bit); names += glyph }
        }
        let special: [UInt16: String] = [36:"Return",48:"Tab",49:"Space",51:"Delete",123:"←",124:"→",125:"↓",126:"↑",122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12"]
        guard let character = special[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased(), !character.isEmpty else { return nil }
        return Shortcut(key: UInt32(event.keyCode), modifiers: m, label: names + character)
    }
}

final class HotKeys {
    private var refs: [Int: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    var onFire: ((Int) -> Void)?
    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr else { return result }
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { owner.onFire?(Int(id.id)) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func clear(_ id: Int) { if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) } }
    func register(_ id: Int, _ shortcut: Shortcut) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.key, shortcut.modifiers, EventHotKeyID(signature: 0x534E4150, id: UInt32(id)), GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs[id] = ref; return true }
        return false
    }
    deinit { for ref in refs.values { UnregisterEventHotKey(ref) }; if let handler { RemoveEventHandler(handler) } }
}

struct Palette {
    let dark: Bool
    var bg: Color { dark ? Color(red:0.15,green:0.10,blue:0.085) : Color(red:0.96,green:0.91,blue:0.84) }
    var panel: Color { dark ? Color(red:0.24,green:0.16,blue:0.13) : Color(red:1,green:0.98,blue:0.94) }
    var ink: Color { dark ? Color(red:0.98,green:0.9,blue:0.8) : Color(red:0.24,green:0.16,blue:0.13) }
    var accent: Color { Color(red:0.68,green:0.39,blue:0.23) }
    var muted: Color { dark ? Color(red:0.81,green:0.68,blue:0.58) : Color(red:0.46,green:0.32,blue:0.26) }
}

@MainActor final class SnapModel: ObservableObject {
    @Published var shortcuts: [Int: Shortcut] = [:]
    @Published var disabled: Set<Int> = []
    @Published var status = "Ready to capture"
    @Published var recent: [URL] = []
    @Published var capturing = false
    @Published var dark = UserDefaults.standard.bool(forKey: "dark") { didSet { UserDefaults.standard.set(dark, forKey: "dark") } }
    @Published var copy = UserDefaults.standard.object(forKey: "copy") as? Bool ?? true { didSet { UserDefaults.standard.set(copy, forKey: "copy") } }
    @Published var microphone = UserDefaults.standard.bool(forKey: "mic") { didSet { UserDefaults.standard.set(microphone, forKey: "mic") } }
    @Published var systemAudio = UserDefaults.standard.bool(forKey: "audio") { didSet { UserDefaults.standard.set(systemAudio, forKey: "audio") } }
    @Published var folder: URL
    @Published var recording = false
    @Published var format = UserDefaults.standard.string(forKey: "format") ?? "png" { didSet { UserDefaults.standard.set(format, forKey: "format") } }
    let hotKeys = HotKeys()
    let recorder = ScreenRecorder()
    private var overlay: CapturePicker?
    private var editorWindows: [NSWindow] = []
    var palette: Palette { Palette(dark: dark) }

    init() {
        let path = UserDefaults.standard.string(forKey: "folder")
        folder = path.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/Snapuccino", isDirectory: true)
        if let data = UserDefaults.standard.data(forKey: "shortcuts"), let saved = try? JSONDecoder().decode([Int:Shortcut].self, from: data) { shortcuts = saved }
        disabled = Set(UserDefaults.standard.array(forKey: "disabled") as? [Int] ?? [])
        hotKeys.onFire = { [weak self] id in Task { @MainActor in if let a = CaptureAction(rawValue:id) { self?.perform(a) } } }
        for a in CaptureAction.allCases {
            let s = shortcuts[a.id] ?? .standard(a)
            shortcuts[a.id] = s
            if !disabled.contains(a.id), !hotKeys.register(a.id,s) { disabled.insert(a.id); status = "A system shortcut is unavailable; change it in Settings." }
        }
        refresh()
    }
    func persist() {
        if let data = try? JSONEncoder().encode(shortcuts) { UserDefaults.standard.set(data, forKey:"shortcuts") }
        UserDefaults.standard.set(Array(disabled), forKey:"disabled")
    }
    func assign(_ a: CaptureAction, _ s: Shortcut) {
        if shortcuts.contains(where: { $0.key != a.id && $0.value.key == s.key && $0.value.modifiers == s.modifiers }) { status = "That shortcut already belongs to another action."; return }
        let old = shortcuts[a.id] ?? .standard(a)
        let wasDisabled = disabled.contains(a.id)
        hotKeys.clear(a.id)
        guard hotKeys.register(a.id,s) else {
            if !wasDisabled, !hotKeys.register(a.id,old) { disabled.insert(a.id) }
            status = "That shortcut is unavailable. Try another combination."; persist(); return
        }
        shortcuts[a.id] = s; disabled.remove(a.id); persist(); status = "Shortcut updated."
    }
    func toggle(_ a: CaptureAction) {
        if disabled.contains(a.id) { assign(a,shortcuts[a.id] ?? .standard(a)) }
        else { hotKeys.clear(a.id); disabled.insert(a.id); persist() }
    }
    func reset() {
        for a in CaptureAction.allCases { hotKeys.clear(a.id) }
        shortcuts = [:]; disabled = []; status = "Default shortcuts restored."
        for a in CaptureAction.allCases {
            let s = Shortcut.standard(a); shortcuts[a.id] = s
            if !hotKeys.register(a.id,s) { disabled.insert(a.id); status = "Some default shortcuts are unavailable." }
        }
        persist()
    }
    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.directoryURL = folder
        if p.runModal() == .OK, let u = p.url { folder = u; UserDefaults.standard.set(u.path, forKey:"folder"); refresh() }
    }
    func refresh() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        recent = urls.filter { ["png","jpg","jpeg","mp4","mov"].contains($0.pathExtension.lowercased()) }.sorted {
            let l = (try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let r = (try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return l > r
        }.prefix(12).map { $0 }
    }
    func destination(_ ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories:true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        return folder.appendingPathComponent("Snapuccino_" + f.string(from:Date()) + "." + ext)
    }
    func perform(_ a: CaptureAction) {
        if a == .stop { stop(); return }
        guard !capturing, !recording else { status = "Finish your current capture first."; return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            status = "Allow Screen & System Audio Recording in System Settings, then relaunch."; return
        }
        let isRecording = a == .recordArea || a == .recordFull
        let initial: SelectionMode = a == .window ? .window : (a == .full || a == .recordFull ? .display : .area)
        capturing = true
        status = "Select an area, window or screen."
        Task { @MainActor in
            do {
                // Allow the menu or main-window close animation to finish before listing windows.
                try await Task.sleep(nanoseconds: 180_000_000)
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                overlay = CapturePicker(content: content, initialMode: initial, recording: isRecording) { [weak self] target in
                    guard let self else { return }
                    self.overlay = nil
                    guard let target else { self.capturing = false; self.status = "Capture cancelled."; return }
                    Task { @MainActor in
                        // Wait for every selection panel to disappear before capturing.
                        try? await Task.sleep(nanoseconds: 180_000_000)
                        if isRecording { self.beginRecording(target: target) }
                        else { await self.takeScreenshot(target: target, annotate: a == .annotate) }
                    }
                }
                overlay?.show()
            } catch { capturing = false; status = "Could not list screens and windows: " + error.localizedDescription }
        }
    }
    private func takeScreenshot(target: CaptureTarget, annotate: Bool) async {
        defer { capturing = false }
        do {
            let (filter, config) = target.configuration(recording: false)
            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let image = NSImage(cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
            if annotate { openEditor(image); status = "Ready to annotate." }
            else { save(image) }
        } catch { status = "Capture failed: " + error.localizedDescription }
    }
    func saveNamed(_ image: NSImage) -> String? {
        let ext = format == "jpg" ? "jpg" : "png"
        let panel = NSSavePanel()
        panel.title = "Save screenshot"
        panel.prompt = "Save"
        panel.allowedContentTypes = [ext == "jpg" ? .jpeg : .png]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.directoryURL = folder
        panel.nameFieldStringValue = (try? destination(ext).lastPathComponent) ?? "Snapuccino.\(ext)"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        save(image, to: url)
        return status
    }
    @discardableResult
    func save(_ image: NSImage, to customURL: URL? = nil) -> Bool {
        do {
            guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data:data), let encoded = bitmap.representation(using: format == "jpg" ? .jpeg : .png, properties:[.compressionFactor:0.9]) else { throw NSError(domain:"Snapuccino",code:1,userInfo:[NSLocalizedDescriptionKey:"Could not encode image."]) }
            let url = try customURL ?? destination(format == "jpg" ? "jpg" : "png")
            try encoded.write(to:url,options:.atomic)
            if copy { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image]) }
            refresh(); status = "Saved " + url.lastPathComponent
            return true
        } catch { status = error.localizedDescription; return false }
    }
    func openEditor(_ image: NSImage) {
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:980,height:680), styleMask:[.titled,.closable,.resizable,.miniaturizable], backing:.buffered,defer:false)
        window.title = "Snapuccino • Annotate"; window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: EditorView(image:image,model:self)); window.center()
        editorWindows.removeAll { !$0.isVisible }; editorWindows.append(window)
        NSApp.activate(ignoringOtherApps:true); window.makeKeyAndOrderFront(nil)
    }
    func beginRecording(target:CaptureTarget) {
        Task {
            do {
                let url = try destination("mp4")
                try await recorder.start(target:target,url:url,mic:microphone,audio:systemAudio) { [weak self] message in
                    Task { @MainActor in self?.recording = false; self?.capturing = false; self?.status = message; self?.refresh() }
                }
                recording = true; status = "Recording • use your stop shortcut or menu."
            } catch { status = "Recording failed: " + error.localizedDescription }
            capturing = false
        }
    }
    func stop() {
        guard recording else { status = "No recording in progress."; return }
        Task { do { try await recorder.stop(); status = "Finishing recording…" } catch { recording = false; status = error.localizedDescription } }
    }
}
