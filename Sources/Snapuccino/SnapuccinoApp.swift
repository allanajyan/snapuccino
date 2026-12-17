import AppKit
import SwiftUI

@main @MainActor struct SnapuccinoApp:App {
    @StateObject private var model = SnapModel()
    var body: some Scene {
        Window("Snapuccino",id:"home") {
            HomeView(model:model)
                .frame(minWidth:480,minHeight:590)
                .preferredColorScheme(model.dark ? .dark : .light)
        }.defaultSize(width:520,height:660)
        MenuBarExtra {
            MenuView(model:model)
        } label: {
            if model.recording { Image(systemName:"record.circle.fill") }
            else { Image(systemName:"cat") }
        }.menuBarExtraStyle(.menu)
    }
}
@MainActor struct MenuView:View {
    @ObservedObject var model:SnapModel
    @Environment(\.openWindow) var openWindow
    var body:some View {
        ForEach(CaptureAction.allCases) { action in
            Button(action.name + "   " + (model.disabled.contains(action.id) ? "" : model.shortcuts[action.id]?.label ?? "")) { model.perform(action) }
                .disabled(action == .stop ? !model.recording : model.capturing || model.recording)
        }
        Divider()
        Button("Open Snapuccino") { openWindow(id:"home"); NSApp.activate(ignoringOtherApps:true) }
        Button("Open save folder") { try? FileManager.default.createDirectory(at:model.folder,withIntermediateDirectories:true); NSWorkspace.shared.open(model.folder) }
        Divider()
        Button("Quit Snapuccino") { NSApp.terminate(nil) }.disabled(model.recording || model.capturing)
    }
}
@MainActor struct HomeView:View {
    @ObservedObject var model:SnapModel
    @State private var page = "Capture"
    let tabs = ["Capture","History","Settings"]
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                if let url = Bundle.main.url(forResource:"Snapuccino",withExtension:"png"), let icon = NSImage(contentsOf:url) {
                    Image(nsImage:icon).resizable().scaledToFit().frame(width:66,height:66).clipShape(RoundedRectangle(cornerRadius:16))
                } else { Image(systemName:"cup.and.saucer.fill").font(.system(size:42)).foregroundStyle(model.palette.accent) }
                VStack(alignment:.leading,spacing:3) {
                    Text("Snapuccino").font(.system(size:30,weight:.bold,design:.rounded))
                    Text("Capture. Annotate. Sip.").font(.subheadline).foregroundStyle(model.palette.muted)
                }
                Spacer()
                if model.recording { Label("Recording",systemImage:"record.circle.fill").foregroundStyle(.red).font(.caption.bold()) }
            }
            Picker("Page",selection:$page) { ForEach(tabs,id:\.self){ Text($0).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                if page == "Capture" { capturePage }
                if page == "History" { historyPage }
                if page == "Settings" { PreferencesView(model:model) }
            }
            Text(model.status).font(.caption).foregroundStyle(model.palette.muted).lineLimit(3)
            Divider()
            VStack(spacing:4) {
                Link("Made with caffeine by The Geekly Gal",destination:URL(string:"https://projects.thegeeklygal.com/")!).font(.caption)
                HStack(spacing:5) {
                    Text("Enjoying Snapuccino?").foregroundStyle(model.palette.muted)
                    Link(destination:URL(string:"https://buymeacoffee.com/thegeeklygal")!) {
                        Label("Buy me a coffee",systemImage:"cup.and.saucer.fill")
                    }.foregroundStyle(model.palette.accent)
                }.font(.caption)
            }.frame(maxWidth:.infinity)
        }.padding(20).foregroundStyle(model.palette.ink).background(model.palette.bg).tint(model.palette.accent)
    }
    var capturePage:some View {
        VStack(alignment:.leading,spacing:14) {
            if model.recording {
                Button { model.perform(.stop) } label: { Label("Stop recording",systemImage:"stop.circle.fill").frame(maxWidth:.infinity).padding(8) }.buttonStyle(.borderedProminent).tint(.red)
            }
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                ForEach(CaptureAction.allCases.filter{$0 != .stop}) { a in
                    Button {
                        // Let the capture tool see the desktop, not this control window.
                        NSApp.keyWindow?.orderOut(nil)
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.2) { model.perform(a) }
                    } label: {
                        VStack(alignment:.leading,spacing:8) {
                            Image(systemName:a.icon).font(.system(size:23,weight:.medium)).foregroundStyle(model.palette.accent)
                            Text(a.name).font(.system(size:14,weight:.semibold))
                            Text(model.disabled.contains(a.id) ? "Shortcut off" : model.shortcuts[a.id]?.label ?? "").font(.caption).foregroundStyle(model.palette.muted)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(model.palette.panel,in:RoundedRectangle(cornerRadius:14))
                    }.buttonStyle(.plain).disabled(model.recording || model.capturing)
                }
            }
            Text("Switch between Area, Window and Screen in the capture picker.").font(.caption).foregroundStyle(model.palette.muted)
            HStack {
                Image(systemName:"folder.fill").foregroundStyle(model.palette.accent)
                VStack(alignment:.leading) {
                    Text("Save location").font(.subheadline.bold())
                    Text(model.folder.path).font(.caption).foregroundStyle(model.palette.muted).lineLimit(2)
                }
                Spacer()
                Button("Change") { model.chooseFolder() }
            }.padding(12).background(model.palette.panel,in:RoundedRectangle(cornerRadius:12))
            if !model.recent.isEmpty {
                HStack { Text("Latest capture").font(.headline); Spacer(); Button("View all"){ page = "History" } }
                if let url = model.recent.first { recentRow(url) }
            }
        }
    }
    var historyPage:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack { Text("Recent captures").font(.headline); Spacer(); Button("Refresh"){model.refresh()}; Button("Open folder"){ NSWorkspace.shared.open(model.folder) } }
            if model.recent.isEmpty { Text("Your screenshots and recordings will appear here.").padding(.vertical,25).foregroundStyle(model.palette.muted) }
            ForEach(model.recent,id:\.self) { url in recentRow(url) }
        }.onAppear { model.refresh() }
    }
    func recentRow(_ url:URL)->some View {
        HStack(spacing:12) {
            if ["png","jpg","jpeg"].contains(url.pathExtension),let img = NSImage(contentsOf:url) { Image(nsImage:img).resizable().scaledToFit().frame(width:58,height:44).background(.black.opacity(0.1),in:RoundedRectangle(cornerRadius:5)) }
            else { Image(systemName:"film").font(.title2).frame(width:58,height:44).foregroundStyle(model.palette.accent) }
            Text(url.lastPathComponent).font(.caption).lineLimit(2)
            Spacer()
            Button{NSWorkspace.shared.open(url)} label:{Image(systemName:"arrow.up.right.square")}.help("Open file")
            Button{NSWorkspace.shared.activateFileViewerSelecting([url])} label:{Image(systemName:"folder")}.help("Reveal in Finder")
            if ["png","jpg","jpeg"].contains(url.pathExtension) {
                Button{ if let image = NSImage(contentsOf:url) { model.openEditor(image) } } label:{Image(systemName:"pencil")}.help("Annotate")
            }
        }.padding(10).background(model.palette.panel,in:RoundedRectangle(cornerRadius:10))
    }
}

@MainActor struct PreferencesView:View {
    @ObservedObject var model:SnapModel
    @State private var pending:CaptureAction?
    @State private var monitor:Any?
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Appearance & storage").font(.headline)
            VStack(alignment:.leading,spacing:12) {
                Toggle("Dark Roast theme",isOn:$model.dark)
                Toggle("Copy screenshots to clipboard after saving",isOn:$model.copy)
                Picker("Image format",selection:$model.format){Text("PNG").tag("png");Text("JPEG").tag("jpg")}
                HStack { Text(model.folder.path).font(.caption).lineLimit(2); Spacer(); Button("Choose folder"){model.chooseFolder()} }
            }.padding(12).background(model.palette.panel,in:RoundedRectangle(cornerRadius:12))
            Text("Recording").font(.headline)
            VStack(alignment:.leading,spacing:10) {
                Toggle("Microphone",isOn:$model.microphone)
                Toggle("System audio",isOn:$model.systemAudio)
                Text("MP4 · 30 fps · up to 1440p").font(.caption).foregroundStyle(model.palette.muted)
            }.padding(12).background(model.palette.panel,in:RoundedRectangle(cornerRadius:12))
            HStack { Text("Keyboard shortcuts").font(.headline); Spacer(); Button("Reset"){cancel();model.reset()} }
            VStack(spacing:10) {
                ForEach(CaptureAction.allCases) { a in
                    HStack {
                        Toggle(a.name,isOn:Binding(get:{!model.disabled.contains(a.id)},set:{_ in cancel();model.toggle(a)}))
                        Spacer()
                        Button(pending == a ? "Press keys…" : model.shortcuts[a.id]?.label ?? "Set") { begin(a) }.frame(width:110)
                    }
                    if a != .stop { Divider() }
                }
                Text("Select a shortcut, then press a modifier and key. Esc cancels.").font(.caption).foregroundStyle(model.palette.muted)
            }.padding(12).background(model.palette.panel,in:RoundedRectangle(cornerRadius:12))
        }.onDisappear{cancel()}
    }
    func begin(_ action:CaptureAction) {
        cancel()
        pending = action
        for a in CaptureAction.allCases { model.hotKeys.clear(a.id) }
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { e in
            if e.keyCode == 53 { cancel(); return nil }
            guard let s = Shortcut.from(e) else { model.status = "Use Command, Control or Option with a key."; return nil }
            cancel(); model.assign(action,s); return nil
        }
    }
    func cancel() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if pending != nil {
            for a in CaptureAction.allCases where !model.disabled.contains(a.id) {
                _ = model.hotKeys.register(a.id,model.shortcuts[a.id] ?? .standard(a))
            }
        }
        pending = nil
    }
}
