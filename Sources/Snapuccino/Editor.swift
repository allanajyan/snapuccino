import AppKit
import SwiftUI

enum MarkTool:String,CaseIterable {
    case arrow = "Arrow", rectangle = "Rectangle", ellipse = "Circle", pen = "Pen", highlight = "Highlight", text = "Text", number = "Number", redact = "Redact", blur = "Blur"
    var icon:String {
        switch self {
        case .arrow:return "arrow.up.right"
        case .rectangle:return "rectangle"
        case .ellipse:return "circle"
        case .pen:return "pencil.tip"
        case .highlight:return "highlighter"
        case .text:return "textformat"
        case .number:return "number.circle"
        case .redact:return "rectangle.fill"
        case .blur:return "drop.halffull"
        }
    }
}
struct Mark {
    var tool:MarkTool
    var points:[CGPoint]
    var color:Color
    var width:CGFloat
    var text:String
}
struct EditorView:View {
    let image:NSImage
    @ObservedObject var model:SnapModel
    @State private var tool:MarkTool = .arrow
    @State private var color:Color = .red
    @State private var width:CGFloat = 4
    @State private var label = "Note"
    @State private var marks:[Mark] = []
    @State private var redo:[Mark] = []
    @State private var pending:Mark?
    @State private var message = ""
    private var imageSize:CGSize {
        if let rep = image.representations.max(by: { $0.pixelsWide < $1.pixelsWide }), rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return CGSize(width:rep.pixelsWide,height:rep.pixelsHigh)
        }
        return image.size
    }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:5) {
                ForEach(MarkTool.allCases,id:\.self) { t in
                    Button { tool = t } label: {
                        VStack(spacing:3) { Image(systemName:t.icon).font(.system(size:17)); Text(t.rawValue).font(.caption2) }.frame(width:48,height:42)
                        .background(tool == t ? model.palette.accent.opacity(0.2) : Color.clear,in:RoundedRectangle(cornerRadius:7))
                    }.buttonStyle(.plain).help(t.rawValue)
                }
                Divider().frame(height:32)
                ColorPicker("Color",selection:$color,supportsOpacity:false).labelsHidden()
                Slider(value:$width,in:2...18).frame(width:75).help("Stroke and text size")
                Spacer()
                Button { if let m = marks.popLast() { redo.append(m) } } label:{ Image(systemName:"arrow.uturn.backward") }.disabled(marks.isEmpty)
                Button { if let m = redo.popLast() { marks.append(m) } } label:{ Image(systemName:"arrow.uturn.forward") }.disabled(redo.isEmpty)
            }.padding(10)
            if tool == .text { TextField("Annotation text",text:$label).textFieldStyle(.roundedBorder).padding(.horizontal).padding(.bottom,8) }
            if tool == .blur { Text("Blur is for visual masking only. Use Redact to hide confidential text.").font(.caption).padding(.bottom,6) }
            GeometryReader { proxy in
                let factor = min(proxy.size.width/max(imageSize.width,1),proxy.size.height/max(imageSize.height,1))
                let size = CGSize(width:imageSize.width*factor,height:imageSize.height*factor)
                ZStack {
                    model.palette.bg
                    art(marks + (pending.map{[$0]} ?? []))
                        .frame(width:size.width,height:size.height)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:0).onChanged { event in
                            let pos = normalize(event.location,size)
                            if pending == nil {
                                let text = tool == .number ? String(marks.filter{$0.tool == .number}.count+1) : label
                                pending = Mark(tool:tool,points:[normalize(event.startLocation,size),pos],color:color,width:width,text:text)
                            } else if tool == .pen || tool == .highlight { pending?.points.append(pos) }
                            else { pending?.points = [normalize(event.startLocation,size),pos] }
                        }.onEnded { _ in if let m = pending { marks.append(m); redo = [] }; pending = nil })
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.padding(12)
            HStack {
                Text(message.isEmpty ? "Draw directly on your screenshot." : message).font(.caption).foregroundStyle(model.palette.muted)
                Spacer()
                Button("Copy") { if let result = render() { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([result]); message = "Copied to clipboard." } }
                Button("Save screenshot") { if let result = render() { model.save(result); message = model.status } }.buttonStyle(.borderedProminent).tint(model.palette.accent)
            }.padding(12)
        }.foregroundStyle(model.palette.ink).background(model.palette.panel)
    }
    private func normalize(_ p:CGPoint,_ size:CGSize)->CGPoint {
        CGPoint(x:max(0,min(1,p.x/max(size.width,1))),y:max(0,min(1,p.y/max(size.height,1))))
    }
    private func art(_ marks:[Mark])->some View {
        Canvas { ctx,size in
            let frame = CGRect(origin:.zero,size:size)
            let original = ctx.resolve(Image(nsImage:image))
            ctx.draw(original,in:frame)
            let scale = max(0.5,size.width/800)
            for mark in marks.filter({ $0.tool != .redact }) + marks.filter({ $0.tool == .redact }) {
                guard let first = mark.points.first, let last = mark.points.last else { continue }
                func local(_ p:CGPoint)->CGPoint { CGPoint(x:p.x*size.width,y:p.y*size.height) }
                let a = local(first), b = local(last)
                let rect = CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))
                let stroke = mark.width*scale
                var path = Path()
                switch mark.tool {
                case .arrow:
                    path.move(to:a); path.addLine(to:b)
                    let angle = atan2(b.y-a.y,b.x-a.x), length = max(14*scale,stroke*3)
                    for offset in [-CGFloat.pi/6,CGFloat.pi/6] {
                        path.move(to:b); path.addLine(to:CGPoint(x:b.x-length*cos(angle+offset),y:b.y-length*sin(angle+offset)))
                    }
                case .rectangle: path.addRect(rect)
                case .ellipse: path.addEllipse(in:rect)
                case .pen,.highlight:
                    path.move(to:a); for p in mark.points.dropFirst() { path.addLine(to:local(p)) }
                case .text:
                    ctx.draw(Text(mark.text).font(.system(size:max(14,mark.width*5)*scale,weight:.bold)).foregroundStyle(mark.color),at:b,anchor:.topLeading); continue
                case .number:
                    let d = max(25,mark.width*6)*scale
                    ctx.fill(Path(ellipseIn:CGRect(x:b.x-d/2,y:b.y-d/2,width:d,height:d)),with:.color(mark.color))
                    ctx.draw(Text(mark.text).font(.system(size:d*0.52,weight:.bold)).foregroundStyle(Color.white),at:b); continue
                case .redact:
                    ctx.fill(Path(rect),with:.color(.black)); continue
                case .blur:
                    var masked = ctx; masked.clip(to:Path(rect)); masked.addFilter(.blur(radius:14*scale)); masked.draw(original,in:frame); continue
                }
                ctx.stroke(path,with:.color(mark.tool == .highlight ? mark.color.opacity(0.35) : mark.color),style:StrokeStyle(lineWidth:mark.tool == .highlight ? max(18*scale,stroke*3) : stroke,lineCap:.round,lineJoin:.round))
            }
        }
    }
    @MainActor private func render()->NSImage? {
        let renderer = ImageRenderer(content:art(marks).frame(width:imageSize.width,height:imageSize.height))
        renderer.scale = 1
        return renderer.nsImage
    }
}
