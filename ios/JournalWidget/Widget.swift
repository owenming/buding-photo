import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
  let date: Date
  let image: UIImage?
  let label: String
}
private struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry {
    Entry(date: Date(), image: nil, label: "布丁今日 · 打开手账")
  }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : entry(Date()))
  }
  func entry(_ date: Date) -> Entry {
    let suite = UserDefaults(suiteName: "group.com.example.kidPhotoPlayer")
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy.MM.dd"
    let key = formatter.string(from: date)
    let label = suite?.string(forKey: key)
    let url = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: "group.com.example.kidPhotoPlayer")?
      .appendingPathComponent(key)
    let image = label == nil ? nil : url.flatMap { UIImage(contentsOfFile: $0.path) }
    return Entry(date: date, image: image, label: label ?? "布丁今日 · 打开手账")
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let day = Calendar.current.startOfDay(for: Date())
    let items = (0...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: day) }
      .map(entry)
    completion(Timeline(entries: items, policy: .atEnd))
  }
}
private struct Card: View {
  let item: Entry
  var body: some View {
    VStack(spacing: 5) {
      GeometryReader { geo in
        if let photo = item.image {
          Image(uiImage: photo).resizable().scaledToFill().frame(
            width: geo.size.width, height: geo.size.height
          ).clipped().privacySensitive()
        } else {
          Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).frame(
            maxWidth: .infinity, maxHeight: .infinity
          ).background(Color.yellow.opacity(0.22))
        }
      }
      Text(item.label).font(.system(.caption, design: .rounded).bold()).minimumScaleFactor(0.65)
        .multilineTextAlignment(.center).privacySensitive()
    }.foregroundColor(Color(red: 0.12, green: 0.26, blue: 0.1)).padding(6)
  }
}
@main struct JournalWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "BudingJournal", provider: Provider()) { entry in
      let paper = Color(red: 1, green: 0.98, blue: 0.94)
      if #available(iOS 17.0, *) {
        Card(item: entry).containerBackground(for: .widget) { paper }
      } else {
        Card(item: entry).background(paper)
      }
    }.configurationDisplayName("布丁今日").description("每天换一张照片，记录成长和生日倒计时。").supportedFamilies([
      .systemSmall, .systemMedium,
    ])
  }
}
