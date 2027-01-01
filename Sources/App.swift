import SwiftUI
import WidgetKit
import UniformTypeIdentifiers

enum Size: String, CaseIterable {
    case small = "Small", medium = "Medium", large = "Large"
    var width: CGFloat { switch self { case .small: 166; case .medium: 344; case .large: 284 } }
    var height: CGFloat { self == .large ? 284 : 166 }
}

@MainActor final class Model: ObservableObject {
    @Published var album = Album()
    @Published var now = Date()
    @Published var size: Size = .medium
    @Published var message = ""
    @Published var problem: String?
    @Published var googleHelp = false
    @Published var confirm = false
    @Published var info = false
    @Published var about = false
    @Published var busy = false
    @Published var showing = false
    private var job: Task<Void, Never>?
    private var frame: NSPanel?
    private var client: GoogleClient.Desktop?
    private var timer: Timer?
    private(set) var ready = false
    let root: URL
    var current: Shot? { album.current(now) }

    init() {
        root = Store.shared() ?? URL.applicationSupportDirectory.appendingPathComponent("Dayframe")
        do {
            try Store.prepare(root)
            album = try Store.read(root)
            ready = true
        } catch { problem = "Could not open your collection. " + error.localizedDescription }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
    }
    func apply(_ update: (inout Album) -> Void) {
        guard ready else { return }
        var copy = album
        update(&copy)
        do {
            try Store.write(copy, root)
            album = copy
            now = Date()
            WidgetCenter.shared.reloadTimelines(ofKind: "DayframePhoto")
        } catch { problem = error.localizedDescription }
    }
    func choose(_ shot: Shot) { apply { $0.select(shot) } }
    func advance() {
        apply { value in
            value.start = (value.start + value.tick(Date()) + 1) % max(1, value.matching(Date()).count)
            value.anchor = Date()
        }
    }
    func remove(_ shots: [Shot]) {
        let ids = Set(shots.map(\.id))
        apply {
            $0.shots.removeAll { ids.contains($0.id) }
            $0.start = 0
            $0.anchor = Date()
        }
        for shot in shots where !album.shots.contains(shot) {
            do { try FileManager.default.removeItem(at: shot.url(root)) }
            catch { problem = "Could not remove a preview. " + error.localizedDescription }
        }
        if album.shots.isEmpty { hideFrame() }
        message = ""
    }
    func reveal(_ shot: Shot?) {
        if let shot { NSWorkspace.shared.open(shot.url(root)) }
    }
    func addFiles() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.image]
        picker.allowsMultipleSelection = true
        picker.message = "Select photos to add to Dayframe."
        if picker.runModal() == .OK { start(files: picker.urls) }
    }
    func google() {
        if client == nil {
            let picker = NSOpenPanel()
            picker.allowedContentTypes = [.json]
            picker.message = "Choose your Google Cloud Desktop OAuth JSON. It stays in memory until you quit."
            guard picker.runModal() == .OK, let url = picker.url else { return }
            do { client = try GoogleClient.load(url) }
            catch { problem = error.localizedDescription; return }
        }
        start(files: nil)
    }
    func cancel() { job?.cancel(); message = "Stopping import…" }
    private func start(files: [URL]?) {
        guard !busy, ready else { return }
        busy = true
        job = Task {
            defer { busy = false; job = nil }
            let path = root
            var added = [Shot]()
            var known = Set(album.shots.map(\.id))
            var skipped = 0
            func include(_ shot: Shot) {
                if known.insert(shot.id).inserted { added.append(shot) } else { skipped += 1 }
            }
            var stopped = false
            do {
                if let files {
                    for (index, url) in files.enumerated() {
                        try Task.checkCancellation()
                        message = "Importing \(index + 1) of \(files.count)…"
                        do {
                            let shot = try await Task.detached(priority: .utility) {
                                try autoreleasepool { try Store.save(Data(contentsOf: url, options: .mappedIfSafe), date: nil, root: path) }
                            }.value
                            include(shot)
                        } catch let e as Issue where e.message == "Unsupported image." { skipped += 1 }
                    }
                } else if let client {
                    let ignored = try await GooglePicker().run(client: client, progress: { self.message = $0 }) { data, date in
                        let shot = try await Task.detached(priority: .utility) {
                            try Store.save(data, date: date, root: path)
                        }.value
                        include(shot)
                    }
                    skipped += ignored
                }
            } catch {
                stopped = true
                if !Task.isCancelled { problem = error.localizedDescription; if files == nil { client = nil } }
            }
            if let first = added.first {
                apply { value in
                    value.shots += added
                    if value.rotation != .memory { value.select(first) }
                }
                if !album.shots.contains(first) {
                    for shot in added { try? FileManager.default.removeItem(at: shot.url(root)) }
                    return
                }
            }
            message = (stopped ? "Stopped · " : "") + "\(added.count) added" + (skipped > 0 ? " · \(skipped) skipped" : "")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    func hideFrame() {
        frame?.orderOut(nil)
        frame = nil
        showing = false
    }
    func showFrame() {
        guard current != nil else { return }
        let rect = NSRect(x: 0, y: 0, width: size.width, height: size.height)
        let p = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.hasShadow = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: Floating(model: self))
        p.setFrameAutosaveName("DayframePosition")
        if !p.setFrameUsingName("DayframePosition"), let area = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: area.maxX - size.width - 34, y: area.maxY - size.height - 34))
        }
        p.setContentSize(rect.size)
        p.orderFrontRegardless()
        frame = p
        showing = true
    }
    func resize() { frame?.setContentSize(NSSize(width: size.width, height: size.height)) }
}

final class Thumbnail: ObservableObject { @Published var loaded: (String, CGImage)? }
struct Picture: View {
    let shot: Shot
    let root: URL
    let caption: Bool
    var pixels = 900
    @StateObject private var thumbnail = Thumbnail()
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                Color.indigo.opacity(0.3)
                if let (id, image) = thumbnail.loaded, id == shot.id {
                    Image(decorative: image, scale: 2).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                }
                if caption && !shot.caption.isEmpty {
                    LinearGradient(colors: [.clear, .black.opacity(0.60)], startPoint: .center, endPoint: .bottom)
                    Text(shot.caption).font(.system(.callout, design: .rounded, weight: .semibold)).foregroundStyle(.white).padding(14)
                }
            }
        }
        .task(id: shot.id) {
            let url = shot.url(root), limit = pixels
            let image = await Task.detached { Store.thumbnail(url, size: limit) }.value
            if let image, !Task.isCancelled { thumbnail.loaded = (shot.id, image) }
        }
    }
}

struct Floating: View {
    @ObservedObject var model: Model
    var body: some View {
        Group {
            if let shot = model.current {
                Picture(shot: shot, root: model.root, caption: model.album.caption)
                    .contentShape(Rectangle()).onTapGesture(count: 2) { model.reveal(shot) }
                    .contextMenu {
                        Button("Next photo") { model.advance() }
                        Button("Open preview") { model.reveal(shot) }
                        Button("Hide desktop frame") { model.hideFrame() }
                    }
            } else { Color.clear }
        }.frame(width: model.size.width, height: model.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct GoogleHelp: View {
    @ObservedObject var model: Model
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Add from Google Photos", systemImage: "photo.badge.plus").font(.title2.bold())
            Text("Dayframe imports only the pictures you select and their capture dates. It keeps resized copies on this Mac for offline rotation. Anyone who sees your desktop can see the photos.")
            Text("No photos are uploaded or shared. Remove a preview from the filmstrip to delete the local copy. Your originals stay in Google Photos.")
            Divider()
            Text("One-time Google Cloud setup").font(.headline)
            Text("Enable the Photos Picker API, configure the consent screen and add your Google account as a test user. Create a Desktop app OAuth client and download its JSON file.")
            HStack {
                Link("Enable Picker API ↗", destination: URL(string: "https://console.cloud.google.com/apis/library/photospicker.googleapis.com")!)
                Spacer()
                Link("OAuth clients ↗", destination: URL(string: "https://console.cloud.google.com/auth/clients")!)
            }
            Text("Choose the JSON when prompted. Dayframe keeps it in memory for this run. You can also download photos from Google Photos and add them with From Mac.").foregroundStyle(.secondary)
            Text("Dayframe follows the Google API Services User Data Policy, including Limited Use requirements.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Link("Google Photos ↗", destination: URL(string: "https://photos.google.com/")!)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Continue with Google") {
                    dismiss()
                    DispatchQueue.main.async { model.google() }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width: 480).fixedSize(horizontal: false, vertical: true)
    }
}

struct AppMark: View {
    @Environment(\.colorScheme) var scheme
    var size: CGFloat
    var body: some View {
        let name = scheme == .dark ? "Dayframe-Dark" : "Dayframe-Light"
        Group {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"),
               let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit()
            }
        }.frame(width: size, height: size)
    }
}

struct AboutDayframe: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 13) {
            AppMark(size: 112)
            VStack(spacing: 4) {
                Text("Dayframe").font(.system(.largeTitle, weight: .semibold))
                Text("Version " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text("Your favourite memories, right on your desktop.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Divider().padding(.vertical, 5)
            VStack(spacing: 5) {
                Text("Developed by").font(.caption).foregroundStyle(.secondary)
                Text("Muhammed Safar H").font(.headline)
                Link("github.com/safarhashim007", destination: URL(string: "https://github.com/safarhashim007")!)
            }
            Text("Built for macOS with SwiftUI and WidgetKit. Independent of Google and Apple.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.top, 5)
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                .padding(.top, 6)
        }
        .padding(28).frame(width: 390)
    }
}

struct Home: View {
    @ObservedObject var model: Model
    @Environment(\.colorScheme) private var scheme

    var photoCount: String {
        model.album.shots.count == 1 ? "1 photo" : "\(model.album.shots.count) photos"
    }

    var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor))
            if let shot = model.current {
                Picture(shot: shot, root: model.root, caption: model.album.caption)
                    .frame(width: model.size.width, height: model.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.13), radius: 14, y: 6)
                    .onTapGesture { model.reveal(shot) }
                    .help("Open this preview")
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 42, weight: .light)).foregroundStyle(.secondary)
                    Text("No Photos Yet").font(.title2.weight(.semibold))
                    Text("Add photos from your Mac or Google Photos.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Add Photos…") { model.addFiles() }.buttonStyle(.bordered)
                        .disabled(model.busy || !model.ready)
                }.padding(20)
            }
        }
        .frame(height: 345)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.07)))
        .animation(.easeInOut(duration: 0.22), value: model.size)
    }

    var filmstrip: some View {
        let selected = model.current
        return ScrollView(.horizontal, showsIndicators: true) {
            LazyHStack(spacing: 7) {
                ForEach(model.album.shots) { shot in
                    Button { model.choose(shot) } label: {
                        Picture(shot: shot, root: model.root, caption: false, pixels: 160)
                            .frame(width: 68, height: 58).clipShape(RoundedRectangle(cornerRadius: 7))
                            .padding(3).overlay(RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(selected == shot ? Color.accentColor : Color.clear, lineWidth: 2))
                    }.buttonStyle(.plain).disabled(model.busy)
                    .contextMenu {
                        Button("Open Preview") { model.reveal(shot) }
                        Button("Remove from Dayframe", role: .destructive) { model.remove([shot]) }
                    }.help(shot.caption.isEmpty ? "Click to show now. Right-click to remove." : shot.caption)
                }
            }.padding(2)
        }.frame(height: 78)
    }

    var collection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Library").font(.title2.weight(.semibold))
                    Text(photoCount + " stored on this Mac").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.advance() } label: { Label("Next Photo", systemImage: "forward.end.fill").labelStyle(.iconOnly) }
                    .help("Next Photo").disabled(model.album.shots.count < 2)
            }
            stage
            if model.current != nil {
                HStack {
                    Text("Photos").font(.headline)
                    Spacer()
                    if let shot = model.current, !shot.caption.isEmpty { Text(shot.caption).font(.caption).foregroundStyle(.secondary) }
                }
                filmstrip
            } else {
                Spacer(minLength: 5)
            }
            HStack {
                if model.busy {
                    ProgressView().controlSize(.small)
                    Text(model.message).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { model.cancel() }
                } else {
                    Text(model.message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    if !model.album.shots.isEmpty {
                        Button("Remove All…", role: .destructive) { model.confirm = true }
                            .buttonStyle(.bordered)
                    }
                }
            }.frame(height: 24)
        }.padding(22).frame(width: 470, alignment: .topLeading)
    }

    var preferences: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
                Text("Widget Settings").font(.headline)
                Spacer()
            }.padding(.horizontal, 18).padding(.top, 20)
            Form {
                Section("Photos") {
                    Picker("Rotation", selection: Binding(get: { model.album.rotation }, set: { mode in
                        model.apply { $0.rotation = mode; $0.start = 0; $0.anchor = Date(); $0.seed = .random(in: 1 ... .max) }
                    })) {
                        ForEach(Rotation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Refresh", selection: Binding(get: { model.album.minutes }, set: { minutes in
                        // Preserve the current photo and the chosen rotation mode.
                        let old = model.current
                        model.apply { $0.minutes = minutes; if let old { $0.select(old) } }
                    })) {
                        Text("15 minutes").tag(15)
                        Text("30 minutes").tag(30)
                        Text("Hourly").tag(60)
                        Text("6 hours").tag(360)
                        Text("Daily").tag(1440)
                    }
                    Toggle("Show date", isOn: Binding(get: { model.album.caption }, set: { flag in model.apply { $0.caption = flag } }))
                        .toggleStyle(.switch)
                }
                Section("Preview") {
                    Picker("Size", selection: $model.size) {
                        ForEach(Size.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                }
                Section("Desktop") {
                    Button {
                        model.info.toggle()
                    } label: {
                        Label("Add Native Widget…", systemImage: "square.grid.2x2")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    .popover(isPresented: $model.info, arrowEdge: .leading) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Add Dayframe").font(.headline)
                            Text("Right-click your desktop, choose Edit Widgets, then drag Dayframe onto your desktop.")
                            Text("macOS manages the refresh schedule and native widget size.").foregroundStyle(.secondary)
                        }.padding(18).frame(width: 290)
                    }
                    Toggle("Desktop frame", isOn: Binding(get: { model.showing }, set: { show in
                        if show { model.showFrame() } else { model.hideFrame() }
                    })).toggleStyle(.switch).disabled(model.current == nil)
                    Text("Optional standalone photo frame. Keep Dayframe running to display it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
                .disabled(model.busy || !model.ready)
            Spacer(minLength: 0)
            Divider().padding(.horizontal, 16)
            Button { model.about = true } label: {
                HStack(spacing: 8) {
                    AppMark(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("About Dayframe").font(.callout.weight(.medium))
                        Text("Muhammed Safar H").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }.buttonStyle(.plain).padding(.horizontal, 18).padding(.bottom, 14)
        }.frame(width: 300)
        .background(.regularMaterial)
    }

    var body: some View {
        HStack(spacing: 0) {
            collection
            Divider()
            preferences
        }
        .frame(height: 570)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { model.googleHelp = true } label: { Label("Google Photos…", systemImage: "cloud") }
                    Button { model.addFiles() } label: { Label("From Mac…", systemImage: "folder") }
                } label: {
                    Label("Add Photos", systemImage: "plus")
                }.disabled(model.busy || !model.ready)
                    .help("Add photos")
            }
        }
        .onChange(of: model.size) { _, _ in model.resize() }
        .sheet(isPresented: $model.googleHelp) { GoogleHelp(model: model) }
        .sheet(isPresented: $model.about) { AboutDayframe() }
        .alert("Remove all previews?", isPresented: $model.confirm) {
            Button("Remove all", role: .destructive) { model.remove(model.album.shots) }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Your original photos will stay on your Mac or in Google Photos.") }
        .alert("Dayframe", isPresented: Binding(get: { model.problem != nil }, set: { _ in model.problem = nil })) {
            Button("OK") { model.problem = nil }
        } message: { Text(model.problem ?? "") }
        .onOpenURL { url in
            guard url.scheme == "dayframe", url.host == "photo" else { return }
            model.reveal(model.album.shots.first { $0.id == url.lastPathComponent })
        }
    }
}

@MainActor final class DayframeDelegate: NSObject, NSApplicationDelegate {
    private var appearanceObservation: NSKeyValueObservation?
    func applicationDidFinishLaunching(_ notification: Notification) {
        // The system manages the icon if the Icon Composer asset catalog compiled.
        guard Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") == nil else { return }
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { _, _ in
            Task { @MainActor in
                let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let name = dark ? "Dayframe-Dark" : "Dayframe-Light"
                if let url = Bundle.main.url(forResource: name, withExtension: "png"),
                   let icon = NSImage(contentsOf: url) {
                    NSApp.applicationIconImage = icon
                }
            }
        }
    }
}

@main struct DayframeApp: App {
    @NSApplicationDelegateAdaptor(DayframeDelegate.self) private var delegate
    @StateObject private var model = Model()
    var body: some Scene {
        Window("Dayframe", id: "main") { Home(model: model) }
            .windowResizability(.contentSize)
            .windowStyle(.automatic)
            .windowToolbarStyle(.unified)
            .commands {
                CommandGroup(replacing: .appInfo) {
                    Button("About Dayframe") { model.about = true }
                }
                CommandGroup(after: .newItem) {
                    Button("Add Photos from Mac…") { model.addFiles() }
                        .keyboardShortcut("o", modifiers: .command)
                        .disabled(model.busy || !model.ready)
                    Button("Add from Google Photos…") { model.googleHelp = true }
                        .disabled(model.busy || !model.ready)
                }
            }
    }
}
