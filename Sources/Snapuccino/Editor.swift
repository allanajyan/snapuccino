import AppKit
import SwiftUI

enum MarkTool: String, CaseIterable {
    case select = "Select", arrow = "Arrow", rectangle = "Rectangle", ellipse = "Circle", pen = "Pen", highlight = "Highlight", text = "Text", number = "Number", redact = "Redact", solid = "Solid"
    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .pen: return "pencil.tip"
        case .highlight: return "highlighter"
        case .text: return "textformat"
        case .number: return "number.circle"
        case .redact: return "drop.halffull"
        case .solid: return "rectangle.fill"
        }
    }
}

struct Mark: Identifiable, Equatable {
    let id = UUID()
    var tool: MarkTool
    var points: [CGPoint]
    var color: Color
    var width: CGFloat
    var text: String
}

private struct MarkDrag {
    let mark: Mark
    let before: [Mark]
    let start: CGPoint
    let resize: Bool
}

struct EditorView: View {
    let image: NSImage
    @ObservedObject var model: SnapModel
    @State private var tool: MarkTool = .select
    @State private var color: Color = .red
    @State private var width: CGFloat = 4
    @State private var marks: [Mark] = []
    @State private var undoStack: [[Mark]] = []
    @State private var redoStack: [[Mark]] = []
    @State private var pending: Mark?
    @State private var selected: UUID?
    @State private var drag: MarkDrag?
    @State private var gestureStarted = false
    @State private var sliderBefore: [Mark]?
    @State private var textMark: Mark?
    @State private var textDraft = ""
    @State private var showText = false
    @FocusState private var textFocused: Bool
    @State private var message = ""

    private var selection: Mark? { marks.first { $0.id == selected } }
    private var imageSize: CGSize {
        if let rep = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide }), rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }
    private var colorBinding: Binding<Color> {
        Binding(get: { selection?.color ?? color }, set: { new in
            color = new
            if let index = marks.firstIndex(where: { $0.id == selected }), marks[index].color != new {
                remember(marks); marks[index].color = new
            }
        })
    }
    private var widthBinding: Binding<CGFloat> {
        Binding(get: { selection?.width ?? width }, set: { new in
            width = new
            if let index = marks.firstIndex(where: { $0.id == selected }) {
                if sliderBefore == nil && marks[index].width != new { remember(marks) }
                marks[index].width = new
            }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(MarkTool.allCases, id: \.self) { t in
                    Button {
                        tool = t
                        if t != .select { selected = nil }
                        message = ""
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.icon).font(.system(size: 17))
                            Text(t.rawValue).font(.caption2)
                        }.frame(width: 46, height: 42)
                         .background(tool == t ? model.palette.accent.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).help(t == .redact ? "Visual blur" : t == .solid ? "Opaque privacy mask" : t.rawValue)
                }
                Divider().frame(height: 32)
                ColorPicker("Color", selection: colorBinding, supportsOpacity: false).labelsHidden()
                    .disabled(selection.map { $0.tool == .redact || $0.tool == .solid } ?? false)
                Slider(value: widthBinding, in: 2...18, onEditingChanged: { editing in
                    if editing { sliderBefore = selection == nil ? nil : marks }
                    else { if let before = sliderBefore, before != marks { remember(before) }; sliderBefore = nil }
                }).frame(width: 75).help("Stroke, text size or blur strength")
                Spacer(minLength: 4)
                Button(action: undo) { Image(systemName: "arrow.uturn.backward") }
                    .disabled(undoStack.isEmpty).keyboardShortcut("z", modifiers: .command).help("Undo")
                Button(action: redo) { Image(systemName: "arrow.uturn.forward") }
                    .disabled(redoStack.isEmpty).keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo")
            }.padding(10)
            HStack(spacing: 12) {
                if let mark = selection {
                    Text("Selected: " + mark.tool.rawValue).font(.caption.bold())
                    if mark.tool == .text || mark.tool == .number {
                        Button("Edit text") { beginText(mark) }
                    }
                    Button(action: deleteSelection) {
                        Image(systemName: "trash.fill").foregroundStyle(Color.red)
                    }.buttonStyle(.bordered)
                        .help("Delete selected annotation").accessibilityLabel("Delete selected annotation")
                        .keyboardShortcut(.delete, modifiers: [])
                    Text("Drag to move. Drag the corner handle to resize shapes; use the size slider for text.")
                        .font(.caption).foregroundStyle(model.palette.muted)
                } else {
                    Text(tool == .text ? "Click the image, then type your annotation." :
                         tool == .select ? "Click any annotation to select it." :
                         tool == .number ? "Click to place a number. Select it to edit." : "Drag to draw.")
                        .font(.caption).foregroundStyle(model.palette.muted)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).padding(.bottom, 8)
            if tool == .redact || selection?.tool == .redact {
                Text("Redact blurs visually. For private or confidential text, use Solid instead.")
                    .font(.caption).foregroundStyle(model.palette.muted).padding(.bottom, 6)
            }
            GeometryReader { proxy in
                let factor = min(proxy.size.width / max(imageSize.width, 1), proxy.size.height / max(imageSize.height, 1))
                let size = CGSize(width: imageSize.width * factor, height: imageSize.height * factor)
                ZStack {
                    model.palette.bg
                    art(marks + (pending.map { [$0] } ?? []), showSelection: true)
                        .frame(width: size.width, height: size.height)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                            .onChanged { change($0, size: size) }
                            .onEnded { finish($0, size: size) })
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.padding(12)
            HStack {
                Text(message.isEmpty ? "Select, edit, or draw on your screenshot." : message)
                    .font(.caption).foregroundStyle(model.palette.muted)
                Spacer()
                Button("Copy") {
                    if let result = render() {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects([result])
                        message = "Copied to clipboard."
                    }
                }
                Button("Save screenshot…") {
                    if let result = render(), let status = model.saveNamed(result) { message = status }
                }.buttonStyle(.borderedProminent).tint(model.palette.accent)
            }.padding(12)
        }
        .foregroundStyle(model.palette.ink).background(model.palette.panel)
        .sheet(isPresented: $showText, onDismiss: { textMark = nil }) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Edit annotation").font(.headline)
                TextField("Type your text here", text: $textDraft)
                    .textFieldStyle(.roundedBorder).focused($textFocused)
                    .onSubmit { commitText() }
                HStack {
                    Spacer()
                    Button("Cancel") { showText = false }.keyboardShortcut(.cancelAction)
                    Button("Apply") { commitText() }.keyboardShortcut(.defaultAction)
                        .disabled(textDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(20).frame(width: 380)
                .onAppear { textFocused = true }
        }
    }

    private func remember(_ before: [Mark]) {
        undoStack.append(before)
        if undoStack.count > 50 { undoStack.removeFirst() }
        redoStack.removeAll()
    }
    private func undo() {
        guard let before = undoStack.popLast() else { return }
        redoStack.append(marks); marks = before; reconcileSelection()
    }
    private func redo() {
        guard let after = redoStack.popLast() else { return }
        undoStack.append(marks); marks = after; reconcileSelection()
    }
    private func reconcileSelection() {
        if selection == nil { selected = nil }
    }
    private func deleteSelection() {
        guard let id = selected, marks.contains(where: { $0.id == id }) else { return }
        remember(marks); marks.removeAll { $0.id == id }; selected = nil
    }
    private func beginText(_ mark: Mark) {
        textMark = mark; textDraft = mark.text; showText = true
    }
    private func commitText() {
        guard var mark = textMark, !textDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        mark.text = textDraft
        if let index = marks.firstIndex(where: { $0.id == mark.id }) {
            if marks[index] != mark { remember(marks); marks[index] = mark }
        } else { remember(marks); marks.append(mark) }
        selected = mark.id; tool = .select; showText = false
    }
    private func normalize(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: max(0, min(1, p.x / max(size.width, 1))), y: max(0, min(1, p.y / max(size.height, 1))))
    }
    private func local(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: p.x * size.width, y: p.y * size.height)
    }
    private func artScale(_ size: CGSize) -> CGFloat { max(0.01, size.width / 800) }
    private func pointBounds(_ points: [CGPoint], _ size: CGSize) -> CGRect {
        let p = points.map { local($0, size) }
        let minX = p.map(\.x).min() ?? 0, maxX = p.map(\.x).max() ?? 0
        let minY = p.map(\.y).min() ?? 0, maxY = p.map(\.y).max() ?? 0
        return CGRect(x: minX, y: minY, width: maxX-minX, height: maxY-minY)
    }
    private func textSize(_ mark: Mark, _ size: CGSize) -> CGFloat { max(14, mark.width * 5) * artScale(size) }
    private func bounds(_ mark: Mark, _ size: CGSize) -> CGRect {
        guard let last = mark.points.last else { return .zero }
        let p = local(last, size), scale = artScale(size)
        switch mark.tool {
        case .text:
            let font = NSFont.systemFont(ofSize: textSize(mark, size), weight: .bold)
            let measured = (mark.text as NSString).size(withAttributes: [.font: font])
            return CGRect(x: p.x, y: p.y, width: max(10, measured.width + 4), height: max(10, measured.height + 4))
        case .number:
            let d = max(25, mark.width * 6) * scale
            return CGRect(x: p.x-d/2, y: p.y-d/2, width: d, height: d)
        default: return pointBounds(mark.points, size)
        }
    }
    private func canResize(_ mark: Mark) -> Bool { mark.tool != .text && mark.tool != .number }
    private func selectionBox(_ mark: Mark, _ size: CGSize) -> CGRect { bounds(mark, size).insetBy(dx: -5, dy: -5) }
    private func handle(_ mark: Mark, _ size: CGSize) -> CGRect {
        let box = selectionBox(mark, size)
        return CGRect(x: box.maxX-5, y: box.maxY-5, width: 10, height: 10)
    }
    private func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x-a.x, dy = b.y-a.y
        let t = max(0, min(1, ((p.x-a.x)*dx+(p.y-a.y)*dy)/max(dx*dx+dy*dy, 0.0001)))
        return hypot(p.x-a.x-t*dx, p.y-a.y-t*dy)
    }
    private func hit(_ mark: Mark, at p: CGPoint, size: CGSize) -> Bool {
        let tolerance = max(9, mark.width * artScale(size) * 1.5)
        let rect = bounds(mark, size)
        guard rect.insetBy(dx: -tolerance, dy: -tolerance).contains(p) else { return false }
        switch mark.tool {
        case .pen, .arrow, .highlight:
            let points = mark.points.map { local($0, size) }
            return zip(points, points.dropFirst()).contains { distance(p, $0.0, $0.1) <= tolerance } ||
                (points.last.map { hypot(p.x-$0.x, p.y-$0.y) <= tolerance } ?? false)
        default: return true
        }
    }
    private func ordered(_ list: [Mark]) -> [Mark] {
        // Solid masks are always composited last so later marks cannot uncover them.
        list.filter { $0.tool != .solid } + list.filter { $0.tool == .solid }
    }

    private func change(_ event: DragGesture.Value, size: CGSize) {
        let p = normalize(event.location, size)
        if !gestureStarted {
            gestureStarted = true
            if tool == .select {
                let resize = selection.map { canResize($0) && handle($0, size).insetBy(dx: -5, dy: -5).contains(event.startLocation) } ?? false
                let target = resize ? selection : ordered(marks).reversed().first { hit($0, at: event.startLocation, size: size) }
                selected = target?.id
                if let mark = target {
                    drag = MarkDrag(mark: mark, before: marks, start: normalize(event.startLocation, size), resize: resize)
                }
            } else {
                let value = tool == .number ? String((marks.filter { $0.tool == .number }.compactMap { Int($0.text) }.max() ?? 0) + 1) : ""
                let start = normalize(event.startLocation, size)
                if tool != .text { pending = Mark(tool: tool, points: [start, p], color: color, width: width, text: value) }
            }
        }
        if let d = drag, let index = marks.firstIndex(where: { $0.id == d.mark.id }) {
            let dx = p.x-d.start.x, dy = p.y-d.start.y
            let original = d.mark.points
            let minX = original.map(\.x).min() ?? 0, maxX = original.map(\.x).max() ?? 0
            let minY = original.map(\.y).min() ?? 0, maxY = original.map(\.y).max() ?? 0
            if d.resize {
                if abs(dx) + abs(dy) < 0.000001 { return }
                let w = maxX-minX, h = maxY-minY
                let newW = min(1-minX, max(0.001, w+dx)), newH = min(1-minY, max(0.001, h+dy))
                marks[index].points = original.enumerated().map { offset, q in
                    CGPoint(x: w > 0.0001 ? minX+(q.x-minX)*newW/w : minX + (offset == 0 ? 0 : newW),
                            y: h > 0.0001 ? minY+(q.y-minY)*newH/h : minY + (offset == 0 ? 0 : newH))
                }
            } else {
                // Clamp the translation as a whole, rather than distorting each individual point.
                let box = bounds(d.mark, size)
                let tx = min(max(dx, min(0,-box.minX/max(size.width,1))), max(0,1-box.maxX/max(size.width,1)))
                let ty = min(max(dy, min(0,-box.minY/max(size.height,1))), max(0,1-box.maxY/max(size.height,1)))
                marks[index].points = original.map { CGPoint(x: $0.x+tx, y: $0.y+ty) }
            }
        } else if pending != nil {
            if tool == .pen || tool == .highlight { pending?.points.append(p) }
            else { pending?.points = [normalize(event.startLocation, size), p] }
        }
    }
    private func finish(_ event: DragGesture.Value, size: CGSize) {
        defer { pending = nil; drag = nil; gestureStarted = false }
        if let d = drag {
            if d.before != marks { remember(d.before) }
            return
        }
        if tool == .text {
            let p = normalize(event.location, size)
            beginText(Mark(tool: .text, points: [p], color: color, width: width, text: ""))
            return
        }
        if let mark = pending {
            if mark.tool != .number && hypot(event.translation.width, event.translation.height) < 2 { return }
            remember(marks); marks.append(mark); selected = mark.id; tool = .select
        }
    }

    private func art(_ list: [Mark], showSelection: Bool = false) -> some View {
        Canvas { ctx, size in
            let frame = CGRect(origin: .zero, size: size)
            let original = ctx.resolve(Image(nsImage: image))
            ctx.draw(original, in: frame)
            let scale = artScale(size)
            for mark in ordered(list) {
                guard let first = mark.points.first, let last = mark.points.last else { continue }
                let a = local(first, size), b = local(last, size)
                let rect = pointBounds(mark.points, size), stroke = mark.width*scale
                var path = Path()
                switch mark.tool {
                case .select: continue
                case .arrow:
                    path.move(to: a); path.addLine(to: b)
                    let angle = atan2(b.y-a.y,b.x-a.x), length = max(14*scale,stroke*3)
                    for offset in [-CGFloat.pi/6, CGFloat.pi/6] {
                        path.move(to: b); path.addLine(to: CGPoint(x: b.x-length*cos(angle+offset), y: b.y-length*sin(angle+offset)))
                    }
                case .rectangle: path.addRect(rect)
                case .ellipse: path.addEllipse(in: rect)
                case .pen, .highlight:
                    path.move(to: a); for p in mark.points.dropFirst() { path.addLine(to: local(p,size)) }
                case .text:
                    ctx.draw(Text(mark.text).font(.system(size: textSize(mark,size),weight: .bold)).foregroundStyle(mark.color), at: b, anchor: .topLeading)
                    continue
                case .number:
                    let d = max(25,mark.width*6)*scale
                    ctx.fill(Path(ellipseIn: CGRect(x: b.x-d/2,y: b.y-d/2,width: d,height: d)), with: .color(mark.color))
                    ctx.draw(Text(mark.text).font(.system(size: d*0.52,weight: .bold)).foregroundStyle(Color.white), at: b)
                    continue
                case .solid: ctx.fill(Path(rect), with: .color(.black)); continue
                case .redact:
                    var clipped = ctx
                    clipped.clip(to: Path(rect))
                    clipped.drawLayer { layer in
                        layer.addFilter(.blur(radius: max(16,mark.width*4)*scale))
                        layer.draw(original, in: frame)
                    }
                    continue
                }
                ctx.stroke(path, with: .color(mark.tool == .highlight ? mark.color.opacity(0.35) : mark.color),
                           style: StrokeStyle(lineWidth: mark.tool == .highlight ? max(18*scale,stroke*3) : stroke, lineCap: .round, lineJoin: .round))
            }
            if showSelection, let selectedMark = list.first(where: { $0.id == selected }) {
                let box = selectionBox(selectedMark,size)
                ctx.stroke(Path(box), with: .color(.white), lineWidth: 3)
                ctx.stroke(Path(box), with: .color(.blue), style: StrokeStyle(lineWidth: 1.5,dash: [4,3]))
                if canResize(selectedMark) {
                    let knob = Path(handle(selectedMark,size))
                    ctx.fill(knob,with: .color(.white)); ctx.stroke(knob,with: .color(.blue),lineWidth: 2)
                }
            }
        }
    }
    @MainActor private func render() -> NSImage? {
        let renderer = ImageRenderer(content: art(marks).frame(width: imageSize.width,height: imageSize.height))
        renderer.scale = 1
        return renderer.nsImage
    }
}
