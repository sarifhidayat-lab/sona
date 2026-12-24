import WidgetKit
import SwiftUI

private let appGroupId = "group.com.local.sona"

struct SonaEntry: TimelineEntry {
    let date: Date
    let title: String
    let artist: String
    let isPlaying: Bool
    let artworkPath: String
}

struct SonaProvider: TimelineProvider {
    func placeholder(in context: Context) -> SonaEntry {
        SonaEntry(date: Date(), title: "Sona", artist: "Tap to play", isPlaying: false, artworkPath: "")
    }

    func getSnapshot(in context: Context, completion: @escaping (SonaEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SonaEntry>) -> Void) {
        let entry = loadEntry()
        let timeline = Timeline(entries: [entry], policy: .never)
        completion(timeline)
    }

    private func loadEntry() -> SonaEntry {
        let defaults = UserDefaults(suiteName: appGroupId)
        return SonaEntry(
            date: Date(),
            title: defaults?.string(forKey: "title") ?? "Sona",
            artist: defaults?.string(forKey: "artist") ?? "Tap to play",
            isPlaying: defaults?.bool(forKey: "isPlaying") ?? false,
            artworkPath: defaults?.string(forKey: "artworkPath") ?? ""
        )
    }
}

struct SonaWidgetView: View {
    let entry: SonaEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        HStack(spacing: 10) {
            if !entry.artworkPath.isEmpty,
               let uiImage = UIImage(contentsOfFile: entry.artworkPath) {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: family == .systemSmall ? 44 : 56, height: family == .systemSmall ? 44 : 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.accentColor.opacity(0.2))
                    .frame(width: family == .systemSmall ? 44 : 56, height: family == .systemSmall ? 44 : 56)
                    .overlay(Image(systemName: "music.note"))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(entry.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if family != .systemSmall {
                    HStack(spacing: 14) {
                        Link(destination: URL(string: "sona://previous")!) {
                            Image(systemName: "backward.fill")
                        }
                        Link(destination: URL(string: "sona://play_pause")!) {
                            Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill")
                        }
                        Link(destination: URL(string: "sona://next")!) {
                            Image(systemName: "forward.fill")
                        }
                    }
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .containerBackground(.ultraThinMaterial, for: .widget)
    }
}

struct SonaWidget: Widget {
    let kind: String = "SonaWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SonaProvider()) { entry in
            SonaWidgetView(entry: entry)
        }
        .configurationDisplayName("Sona")
        .description("Now playing controls for Sona.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
