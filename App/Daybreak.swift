import SwiftUI
import CoreMotion
import AVFoundation
import WakeCore
import AlarmKit
import UserNotifications

@main struct Daybreak: App {
    @StateObject private var store = AlarmStore.shared
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            Dashboard().environmentObject(store)
                .tint(.orange)
                .preferredColorScheme(.dark)
                .task {
                    store.refresh()
                    for await _ in AlarmManager.shared.alarmUpdates { store.refresh() }
                }
                .onChange(of:phase) { _, p in if p == .active { store.refresh() } }
        }
    }
}

struct Dashboard: View {
    @EnvironmentObject var store: AlarmStore
    @StateObject private var power = Power()
    @Environment(\.scenePhase) var phase
    @State private var editing: Occurrence?
    @State private var adding = false
    @State private var now = Date()
    var body: some View {
        ZStack {
            TabView {
                NavigationStack {
                    List {
                        Section {
                            if let next = store.data.alarms.filter({$0.rule.enabled}).map(\.due).min() {
                                Label("Next · \(next.formatted(date:.abbreviated,time:.shortened))",systemImage:"sunrise.fill").foregroundStyle(.orange)
                            } else { Text("No alarms set").foregroundStyle(.secondary) }
                            Button("Quick alarm in 2 minutes",systemImage:"timer") {
                                var r = Rule(); r.title = "Quick alarm"; r.rounds = 1
                                Task { await store.replace(nil,with:Occurrence(r,at:Date().addingTimeInterval(120)),event:"Quick alarm") }
                            }
                        }
                        ForEach(store.data.alarms.sorted{$0.due < $1.due}) { a in
                            HStack {
                                Button { editing = a } label: {
                                    VStack(alignment:.leading,spacing:5) {
                                        Text(a.due,style:.time).font(.system(size:40,weight:.medium,design:.rounded))
                                        Text(a.checking ? "Wake Up Check" : a.rule.title).font(.headline)
                                        Text(a.rule.missions.map{$0.rawValue.capitalized}.joined(separator:" → ")).foregroundStyle(.secondary)
                                        if a.rule.enabled {
                                            let missing = a.signals.filter{$0.date > now && !store.registered.contains($0.id)}
                                            if !missing.isEmpty { Label("Incomplete schedule",systemImage:"exclamationmark.triangle").foregroundStyle(.red) }
                                            else { Text("\(a.signals.filter{$0.date > now}.count) upcoming signals").foregroundStyle(.secondary) }
                                        }
                                    }.font(.footnote)
                                }.buttonStyle(.plain)
                                Spacer()
                                Toggle("Enabled",isOn:Binding(get:{a.rule.enabled},set:{ enabled in
                                    var r = a.rule; r.enabled = enabled
                                    if let next = r.next(after:Date()) {
                                        Task { await store.replace(a,with:Occurrence(r,at:next),event:enabled ? "Enabled" : "Disabled") }
                                    }
                                })).labelsHidden().fixedSize()
                            }.swipeActions {
                                Button("Delete",role:.destructive){ Task { await store.replace(a,with:nil,event:"Deleted") } }
                            }
                        }
                        Section {
                            Button("Verify and retry schedules",systemImage:"arrow.clockwise"){ Task { await store.repair() } }
                            Text("Test build • Backups are finite. Keep a separate alarm. Repeat alarms schedule their next day on completion.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(store.busy)
                    .navigationTitle("Daybreak")
                    .toolbar { Button("Add alarm",systemImage:"plus"){ adding = true }.disabled(store.busy) }
                    .sheet(isPresented:$adding){ Editor(old:nil) }
                    .sheet(item:$editing){ Editor(old:$0) }
                }.tabItem { Label("Alarms",systemImage:"alarm.fill") }
                SleepView().tabItem { Label("Sleep",systemImage:"moon.stars.fill") }
                NavigationStack {
                    List(Array(store.data.history.enumerated()),id:\.offset) { Text($0.element) }.navigationTitle("History")
                }.tabItem { Label("History",systemImage:"clock.arrow.circlepath") }
            }
            if let a = store.data.alarms.first(where:{$0.id == store.active}) {
                Challenge(a:a,now:now).id("\(a.id)-\(a.stage)-\(a.progress)")
            }
        }
        .onChange(of:phase) { _, p in if p != .active { power.stop() } }
        .onOpenURL { url in if url.host == "quick" && store.active == nil { adding = true } }
        .onChange(of:store.active) { _, value in if value != nil { editing = nil; adding = false } }
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { now = $0; store.tick()
            if phase == .active, let a = store.data.alarms.first(where:{$0.id == store.active}), a.mission != .beat, a.due <= now {
                power.start(a)
            } else { power.stop() } }
        .alert("Daybreak",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) { Button("OK"){} } message:{Text(store.message ?? "")}
    }
}

struct Editor: View {
    let old: Occurrence?
    @EnvironmentObject var store: AlarmStore
    @Environment(\.dismiss) var dismiss
    @State private var r: Rule
    @State private var time: Date
    @State private var preview: Occurrence?
    @State private var issue: String?
    private func validate() -> String? {
        if r.missions.contains(.photo) && !FileManager.default.fileExists(atPath:reference(r.id).path) {
            return "Take a reference photo first."
        }
        if r.missions.contains(.steps) && (!CMPedometer.isStepCountingAvailable() || [.denied,.restricted].contains(CMPedometer.authorizationStatus())) {
            return "Step tracking unavailable. Enable Motion & Fitness or select another challenge."
        }
        if r.missions.contains(.shake) && !CMMotionManager().isDeviceMotionAvailable {
            return "Motion data unavailable. Select another challenge."
        }
        return nil
    }
    init(old: Occurrence?) {
        self.old = old
        _r = State(initialValue:old?.rule ?? Rule())
        _time = State(initialValue:old?.due ?? Rule().next(after:Date())!)
    }
    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Time",selection:$time,displayedComponents:.hourAndMinute).datePickerStyle(.wheel)
                TextField("Label",text:$r.title)
                BackgroundPicker(id:r.id)
                Picker("Sound",selection:$r.tone) {
                    Text("System").tag(String?.none)
                    ForEach(["Pulse","Beacon"],id:\.self){Text($0).tag(Optional($0))}
                }
                Section("Sound Power Pack") {
                    Toggle("30-second crescendo",isOn:Binding(get:{r.crescendo ?? false},set:{r.crescendo = $0}))
                    Toggle("Speak time and label",isOn:Binding(get:{r.spoken ?? false},set:{r.spoken = $0}))
                    Toggle("Beacon for backups",isOn:Binding(get:{r.backupTone ?? false},set:{r.backupTone = $0}))
                    Text("Speech and crescendo run during the in-app challenge.").font(.caption)
                }
                repeatDays
                missions
                actions
            }.navigationTitle("Alarm").navigationBarTitleDisplayMode(.inline)
            .alert("Check your mission",isPresented:Binding(get:{issue != nil},set:{if !$0 {issue = nil}})) { Button("OK"){} } message:{ Text(issue ?? "") }
            .sheet(item:$preview){ sample in Challenge(a:sample,now:Date(),preview:true) }
            .toolbar {
                ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){
                    Button("Save"){
                        if let error = validate() { issue = error; return }
                        r.hour = Calendar.current.component(.hour,from:time)
                        r.minute = Calendar.current.component(.minute,from:time)
                        r.enabled = true
                        if let date = r.next(after:Date()) {
                            let new = Occurrence(r,at:date)
                            dismiss()
                            Task { await store.replace(old,with:new,event:"Saved") }
                        }
                    }.disabled((r.missions.contains(.barcode) && r.code.isEmpty) || (r.missions.contains(.typing) && r.phrase.isEmpty) || r.title.isEmpty)
                }
            }
        }
    }
    private var repeatDays: some View {
                Section("Repeat") {
                    HStack {
                        ForEach(1...7,id:\.self) { d in
                            Button(Calendar.current.veryShortWeekdaySymbols[d-1]) {
                                if !r.weekdays.insert(d).inserted { r.weekdays.remove(d) }
                            }.buttonStyle(.bordered).tint(r.weekdays.contains(d) ? .orange : .gray).frame(maxWidth:.infinity)
                        }
                    }
                }
    }
    private var missions: some View {
                Section("Mission sequence") {
                    ForEach(r.missions.indices,id:\.self) { i in
                        Picker("Step \(i+1)",selection:$r.missions[i]){
                            ForEach(Mission.allCases.filter{$0 != .none},id:\.self){Text($0.rawValue.capitalized).tag($0)}
                        }
                    }
                    Button("Add mission"){r.missions.append(.math)}
                    if !r.missions.isEmpty {
                        Menu("Preview one round") {
                            ForEach(Array(r.missions.enumerated()),id:\.offset) { i,mission in
                                Button("\(i+1). \(mission.rawValue.capitalized)") {
                                    var sample = Occurrence(r,at:Date())
                                    sample.stage = i
                                    preview = sample
                                }
                            }
                        }
                        Button("Remove last"){r.missions.removeLast()}
                        Stepper("Rounds per mission: \(r.rounds)",value:$r.rounds,in:1...50)
                        Stepper("Difficulty: \(r.difficulty)",value:$r.difficulty,in:1...7)
                        if r.missions.contains(.typing) { TextField("Phrase",text:$r.phrase) }
                        if r.missions.contains(.barcode) { TextField("QR or barcode value",text:$r.code) }
                        if r.missions.contains(.hunt) {
                            Picker("Find",selection:Binding(get:{r.objectLabel ?? "cup"},set:{r.objectLabel = $0})) {
                                ForEach(["cup","bottle","chair","shoe","book"],id:\.self){Text($0).tag($0)}
                            }
                        }
                        if r.missions.contains(.photo) { ReferencePhoto(id:r.id) }
                        Stepper("Backups: \(r.retryCount)",value:$r.retryCount,in:1...8)
                        Stepper("Retry every \(r.retrySeconds)s",value:$r.retrySeconds,in:30...300,step:30)
                    }
                }
    }
    private var actions: some View {
                Section("After ringing") {
                    Stepper("Snoozes: \(r.snoozeLimit)",value:$r.snoozeLimit,in:0...10)
                    if r.snoozeLimit > 0 { Stepper("Snooze: \(r.snoozeMinutes) min",value:$r.snoozeMinutes,in:1...30) }
                    Stepper(r.checkMinutes == 0 ? "Wake Up Check off" : "Check after \(r.checkMinutes) min",value:$r.checkMinutes,in:0...30)
                }
    }
}
