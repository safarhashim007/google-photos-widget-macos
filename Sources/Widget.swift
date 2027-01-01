import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    var shot: Shot?
    var caption = false
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(entries()[0])
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: entries(), policy: .atEnd))
    }
    func entries() -> [Entry] {
        let now = Date()
        guard let root = Store.shared(), let album = try? Store.read(root), !album.shots.isEmpty else {
            return [Entry(date: now)]
        }
        return album.timeline(from: now).map { Entry(date: $0, shot: album.current($0), caption: album.caption) }
    }
}
struct WidgetFace: View {
    let entry: Entry
    @Environment(\.widgetFamily) var family
    var body: some View {
        ZStack {
            if let shot = entry.shot, let root = Store.shared(),
               let image = Store.thumbnail(shot.url(root), size: family == .systemSmall ? 460 : 860) {
                GeometryReader { geo in
                    Image(decorative: image, scale: 2)
                        .resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                }
                if entry.caption && !shot.caption.isEmpty {
                    LinearGradient(colors: [.clear, .black.opacity(0.58)], startPoint: .center, endPoint: .bottom)
                    Text(shot.caption).font(.system(.caption, design: .rounded, weight: .semibold)).foregroundStyle(.white)
                        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled").font(.largeTitle)
                    Text("Dayframe").font(.headline)
                    Text("Open to add photos").font(.caption)
                }.foregroundStyle(.white)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .widgetURL(URL(string: "dayframe://photo/" + (entry.shot?.id ?? "")))
    }
}
@main struct DayframeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayframePhoto", provider: Provider()) { WidgetFace(entry: $0) }
            .configurationDisplayName("Dayframe")
            .description("A rotating collection of your favourite photos.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
