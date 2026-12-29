import SwiftUI
import WidgetKit

/// From iOS 18 on, a button that takes a photo without unlocking. Before that, iOS has no such thing: there it
/// is a widget that opens the camera in the app, after Face ID.
@main
enum Widgets {
    static func main() {
        if #available(iOS 18, *) { ControlBundle.main() } else { WidgetsBeforeControls.main() }
    }
}

@available(iOS 18, *)
struct ControlBundle: WidgetBundle {
    var body: some Widget { TakePhotoControl() }
}

@available(iOS 18, *)
struct TakePhotoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "land.procrastination.and-again.take-photo") {
            ControlWidgetButton(action: TakePhotoIntent()) {
                Label("Take a photo", systemImage: "camera.fill")
            }
        }
        .displayName("Take a photo")
        .description("Opens the & again camera, also while the iPhone is locked.")
    }
}

struct WidgetsBeforeControls: WidgetBundle {
    var body: some Widget { TakePhotoWidget() }
}

struct TakePhotoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "land.procrastination.and-again.take-photo-widget", provider: Provider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "camera.fill").font(.title2)
            }
            .accessibilityElement()
            .accessibilityLabel("Take a photo")
            .containerBackground(.clear, for: .widget)
            .widgetURL(URL(string: "and-again://camera"))
        }
        .configurationDisplayName("Take a photo")
        .description("Opens the & again camera.")
        .supportedFamilies([.accessoryCircular])
    }

    struct Entry: TimelineEntry { let date: Date }

    /// It never changes.
    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry(date: .now)], policy: .never))
        }
    }
}
