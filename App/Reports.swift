import SwiftUI
import Charts
import PhotosUI
import WakeCore

struct Reports: View {
    let sessions: [Session]
    @State private var span = 7
    var body: some View {
        let today = Calendar.current.startOfDay(for:Date())
        let start = Calendar.current.date(byAdding:.day,value:1-span,to:today)!
        let logs = sessions.filter { ($0.end ?? .distantPast) >= start }
        let groups = Dictionary(grouping:logs) { Calendar.current.startOfDay(for:$0.end!) }
        let dates = groups.keys.sorted()
        let hours = groups.mapValues { $0.reduce(0.0){ $0 + ($1.end ?? $1.start).timeIntervalSince($1.start) / 3600 } }
        let average = hours.values.reduce(0,+) / Double(max(1,hours.count))
        Section("Time in bed") {
            Picker("Period",selection:$span) {
                Text("Week").tag(7)
                Text("Month").tag(30)
            }.pickerStyle(.segmented)
            if dates.isEmpty { Text("End a session to start your report.").foregroundStyle(.secondary) }
            else {
                Text("\(average, specifier:"%.1f") h per recorded day").font(.title2.bold())
                Chart(dates,id:\.self){ day in
                    BarMark(x:.value("Day",day,unit:.day),y:.value("Hours",hours[day] ?? 0))
                        .foregroundStyle(.orange)
                }.frame(height:150)
                Text("Grouped by wake date · \(dates.count) days logged").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct BackgroundPicker: View {
    @State private var item: PhotosPickerItem?
    @State private var status = ""
    let id: UUID
    var body: some View {
        PhotosPicker("Choose alarm background",selection:$item,matching:.images)
            .onChange(of:item) { _,pick in
                Task {
                    do {
                        guard let data = try await pick?.loadTransferable(type:Data.self),
                              let image = UIImage(data:data)?.preparingThumbnail(of:CGSize(width:1440,height:2560)),
                              let bytes = image.jpegData(compressionQuality:0.8) else {return}
                        try bytes.write(to:backgroundURL(id),options:[.atomic,.completeFileProtection])
                        status = "Background saved"
                    } catch {status = error.localizedDescription}
                }
            }
        if !status.isEmpty {Text(status)}
    }
}
func backgroundURL(_ id: UUID)->URL { URL.documentsDirectory.appending(path:"wall-\(id).jpg") }
struct AlarmBackground: View {
    let id: UUID
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { size in
            if let image {
                Image(uiImage:image).resizable().scaledToFill()
                    .frame(width:size.size.width,height:size.size.height).clipped().overlay(.black.opacity(0.63))
            }
        }.ignoresSafeArea().onAppear { image = UIImage(contentsOfFile:backgroundURL(id).path) }
    }
}
