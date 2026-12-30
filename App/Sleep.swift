import SwiftUI
import AVFoundation
import UserNotifications

struct SleepView: View {
    @EnvironmentObject var store: AlarmStore
    @State private var audio = false
    @State private var recorder: AVAudioRecorder?
    @State private var player: AVAudioPlayer?
    @State private var playing: String?
    @State private var loud = 0
    @State private var bedtime = Date()
    var current: Session? {store.data.sleep.first(where:{$0.end == nil})}
    var body: some View {
        NavigationStack {
            List {
                if let session = current {
                    Section("Recording session") {
                        Text(session.start,style:.timer).font(.largeTitle)
                        if recorder != nil { Text("Above threshold: \(loud) samples") }
                        Button("End session"){end(session)}
                    }
                } else {
                    Toggle("Record audio on device",isOn:$audio)
                    Button("Start sleep session",systemImage:"moon.fill"){Task{await begin()}}
                }
                Section("Sleep sounds") {
                    HStack(spacing:8) {
                        noise("Noise","White noise","waveform",.indigo)
                        noise("Surf","Surf","water.waves",.blue)
                        noise("Breeze","Breeze","wind",.teal)
                    }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section("Daily reminder") {
                    DatePicker("Bedtime",selection:$bedtime,displayedComponents:.hourAndMinute)
                    Button("Set reminder") {Task{await remind()}}
                    Button("Remove reminder"){UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["bedtime"])}
                }
                Section("Sessions") {
                    ForEach(store.data.sleep){ s in
                        if let end = s.end {
                            VStack(alignment:.leading) {
                                Text(s.start.formatted())
                                Text("\(Int(end.timeIntervalSince(s.start)/60)) minutes in bed").foregroundStyle(.secondary)
                                if let file = s.file {
                                    Text("\(s.loudSeconds) loud samples · not a snore diagnosis").font(.caption)
                                    Button("Play / stop") {
                                        if player?.isPlaying == true {player?.stop();playing = nil;return}
                                        do { player = try AVAudioPlayer(contentsOf:URL.documentsDirectory.appending(path:file)); player?.play() }
                                        catch {store.message = error.localizedDescription}
                                    }
                                }
                            }.swipeActions {
                                Button("Delete",role:.destructive) {
                                    do {
                                        player?.stop()
                                        if let file = s.file {try FileManager.default.removeItem(at:URL.documentsDirectory.appending(path:file))}
                                        try store.update{$0.sleep.removeAll{$0.id == s.id}}
                                    } catch {store.message = error.localizedDescription}
                                }
                            }
                        }
                    }
                }
            }.scrollContentBackground(.hidden).background(Color.night).navigationTitle("Sleep")
        }
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { _ in
            recorder?.updateMeters()
            if let level = recorder?.averagePower(forChannel:0), level > -30 {loud += 1}
        }
        .onChange(of:store.active){_,id in if id != nil {player?.stop(); playing = nil; if let s = current {end(s)}}}
    }
    private func noise(_ key:String,_ name:String,_ icon:String,_ color:Color) -> some View {
        Button {
            let stop = playing == key && player?.isPlaying == true
            player?.stop(); playing = nil
            guard !stop, let url = Bundle.main.url(forResource:key,withExtension:"wav") else {return}
            do {
                if recorder == nil {try AVAudioSession.sharedInstance().setCategory(.playback)}
                player = try AVAudioPlayer(contentsOf:url)
                player?.numberOfLoops = -1
                if player?.play() == true {playing = key}
            } catch {store.message = error.localizedDescription}
        } label: {
            VStack(spacing:14){
                Image(systemName:playing == key ? "stop.circle.fill" : icon).font(.title)
                Text(name).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:110)
            .background(LinearGradient(colors:[color.opacity(0.8),color.opacity(0.24)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:17))
            .foregroundStyle(.white)
        }.buttonStyle(.plain)
    }
    func begin() async {
        var s = Session(); loud = 0
        do {
            if audio {
                guard await AVAudioApplication.requestRecordPermission() else {store.message = "Microphone permission denied";return}
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord,options:[.defaultToSpeaker]); try session.setActive(true)
                let file = s.id.uuidString + ".m4a"
                let rec = try AVAudioRecorder(url:URL.documentsDirectory.appending(path:file),settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:16000,AVNumberOfChannelsKey:1])
                rec.isMeteringEnabled = true
                guard rec.record(forDuration:12*3600) else {store.message = "Recording failed";return}
                recorder = rec; s.file = file
            }
            try store.update{$0.sleep.insert(s,at:0)}
            #if WIDGET_BUILD
            publishSleep(s)
            #endif
        } catch {recorder?.stop();recorder = nil; store.message = error.localizedDescription}
    }
    func end(_ s: Session) {
        #if WIDGET_BUILD
        publishSleep(nil)
        #endif
        recorder?.stop(); recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        do {try store.update { ledger in
            if let i = ledger.sleep.firstIndex(where:{$0.id == s.id}) {
                ledger.sleep[i].end = Date(); ledger.sleep[i].loudSeconds = loud
            }
        }} catch {store.message = error.localizedDescription}
    }
    func remind() async {
        do {
            let center = UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options:[.alert,.sound]) else {store.message = "Notifications denied";return}
            let content = UNMutableNotificationContent();content.title = "Time to wind down";content.sound = .default
            let parts = Calendar.current.dateComponents([.hour,.minute],from:bedtime)
            try await center.add(UNNotificationRequest(identifier:"bedtime",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:parts,repeats:true)))
            store.message = "Bedtime reminder scheduled"
        } catch {store.message = error.localizedDescription}
    }
}
