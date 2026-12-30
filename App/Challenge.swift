import SwiftUI
import CoreMotion
import Vision
import WakeCore

struct Challenge: View {
    let a: Occurrence
    let now: Date
    var preview = false
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var store: AlarmStore
    @State private var input = ""
    @State private var feedback = ""
    @State private var left = Int.random(in:2...9)
    @State private var right = Int.random(in:2...9)
    @State private var escape = false
    @State private var camera = false
    @StateObject private var motion = Motion()
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:20) {
                    if a.checking && now < a.due && !preview {
                        VStack(spacing:20) {
                            HStack {
                                Text("Wake Up Check").font(.headline)
                                Spacer()
                                Text("In progress").font(.caption.bold()).foregroundStyle(.blue)
                            }
                        Text("\(Int(ceil(a.due.timeIntervalSince(now))))").font(.system(size:72,weight:.bold)).monospacedDigit()
                        Text("Confirm you’re awake before the next alarm.").multilineTextAlignment(.center)
                        Button("Yes, I’m up!"){Task{await store.finish(a)}}.buttonStyle(Primary())
                        }.padding(20).foregroundStyle(.black).background(.white,in:RoundedRectangle(cornerRadius:22)).padding(.top,90)
                    } else {
                        VStack(spacing:4) {
                            Text(now,style:.time).font(.system(size:a.mission == .none ? 72:32,weight:.bold,design:.rounded))
                            Text(a.rule.title).font(.headline).foregroundStyle(.secondary)
                        }
                        if a.mission == .none {
                            Button(preview ? "Close" : "Dismiss"){
                                if preview {dismiss()} else {Task{await store.finish(a)}}
                            }.buttonStyle(Primary())
                        } else {
                            HStack {
                                Label(a.mission.name,systemImage:a.mission.symbol).foregroundStyle(a.mission.color)
                                Spacer()
                                Text("\(a.progress+1) / \(a.rule.rounds(at:a.stage))").monospacedDigit()
                            }.font(.headline)
                            ProgressView(value:Double(a.progress+1),total:Double(a.rule.rounds(at:a.stage)))
                                .tint(a.mission.color)
                            taskView
                            if !feedback.isEmpty {Text(feedback).foregroundStyle(.orange)}
                        }
                    }
                    if !preview, let snooze = a.snoozed(now:now) {
                        Button("Snooze \(a.rule.snoozeMinutes) min") {
                            Task { await store.replace(a,with:snooze,event:"Snoozed") }
                        }.buttonStyle(.bordered)
                    }
                }.padding(24).frame(maxWidth:.infinity).buttonStyle(.borderedProminent).controlSize(.large)
            }.disabled(store.busy)
            .background { Color.night.ignoresSafeArea(); AlarmBackground(id:a.rule.id) }
            .toolbar {
                if preview { Button("Close"){dismiss()} } else if now >= a.due && (a.mission.canEscape || (a.mission == .math && a.rule.level(at:a.stage) >= 6)) {
                    Button("Emergency Escape"){escape = true}
                }
            }
            .sheet(isPresented:$escape){ Escape(a:a) }
            .sheet(isPresented:$camera){ Camera { image in
                camera = false
                if let image {
                    do {
                        if try matches(image,a.rule,mode:a.mission) { passed() }
                        else { feedback = "No match. Try again." }
                    } catch { feedback = error.localizedDescription }
                }
            } }
        }
    }
    func passed() {
        if preview { dismiss();return }
        Task {
            while store.busy { try? await Task.sleep(for:.milliseconds(100)) }
            guard store.active == a.id else {return}
            await store.passed(a)
        }
    }
    @ViewBuilder var taskView: some View {
        switch a.mission {
        case .beat: Beat { passed() }
        case .barcode,.photo,.hunt:
            if a.mission == .hunt { Text("Find a " + (a.rule.objectLabel ?? "cup")) }
            Button("Take photo") { camera = true }.disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
        case .steps,.squat,.shake:
            Text(motion.status)
                .onAppear { motion.start(a.mission) }
                .onDisappear { motion.stop() }
                .onChange(of:motion.done) { _, ok in if ok { passed() } }
        case .math:
            Arithmetic(x:left*a.rule.level(at:a.stage),y:right*a.rule.level(at:a.stage),multiply:a.rule.level(at:a.stage) >= 4,pass:passed)
        case .memory:
            GridMemory(level:a.rule.level(at:a.stage),pass:passed)
        case .typing:
            Text(a.rule.phrase).font(.title.bold())
            TextField("Type the phrase",text:$input).textFieldStyle(.roundedBorder).autocorrectionDisabled()
            Button("Check") {
                if input == a.rule.phrase { passed() } else { feedback = "Try again"; input = "" }
            }
        case .none: EmptyView()
        }
    }
}

struct Escape: View {
    let a: Occurrence
    @EnvironmentObject var store: AlarmStore
    @State private var taps = 0
    @State private var completed = 0
    @State private var entry = ""
    let pledge = "I am awake and will reset my mission."
    var month: String {
        let c = Calendar.current
        return "\(c.component(.year,from:Date()))-\(c.component(.month,from:Date()))"
    }
    var body: some View {
        let count = (store.data.escapeMonth == month ? store.data.escapes : 0) + 1
        VStack(spacing:24) {
            Text("Emergency Escape").font(.title)
            if taps < 10 {
                Button("Tap \(10-taps) more times"){taps += 1}
            } else {
                Text(pledge)
                TextField("Type the pledge",text:$entry,axis:.vertical).textFieldStyle(.roundedBorder)
                Button("Confirm \(completed+1) of \(count)") {
                    completed += 1; entry = ""
                    if completed >= count {
                        do {
                            try store.update { $0.escapeMonth = month; $0.escapes = count }
                            Task { await store.finish(a,escaped:true) }
                        } catch { store.message = error.localizedDescription }
                    }
                }.disabled(entry != pledge || store.busy)
            }
        }.buttonStyle(.borderedProminent).padding()
    }
}

final class Motion: ObservableObject {
    @Published var status = "Starting sensor…"
    @Published var done = false
    let meter = CMPedometer(), sensor = CMMotionManager()
    var down = false
    func start(_ mode: Mission) {
        if mode == .steps {
            status = "Walk five steps"
            guard CMPedometer.isStepCountingAvailable() else { status = "Steps unavailable"; return }
            meter.startUpdates(from:Date()) { [weak self] data,error in
                let n = data?.numberOfSteps.intValue ?? 0
                DispatchQueue.main.async {
                    self?.status = error?.localizedDescription ?? "\(n) / 5 steps"
                    self?.done = n >= 5
                }
            }
        } else {
            status = mode == .shake ? "Shake the phone" : "Hold phone upright and squat"
            guard sensor.isDeviceMotionAvailable else { status = "Motion unavailable"; return }
            sensor.deviceMotionUpdateInterval = 0.05
            sensor.startDeviceMotionUpdates(to:.main) { [weak self] value,error in
                guard let self, let value else { return }
                let v = value.userAcceleration
                if mode == .shake { self.done = v.x*v.x + v.y*v.y + v.z*v.z > 4 }
                else {
                    if v.y < -0.22 { self.down = true }
                    if self.down && v.y > 0.22 { self.done = true }
                }
            }
        }
    }
    func stop(){ meter.stopUpdates(); sensor.stopDeviceMotionUpdates() }
}

func reference(_ id: UUID) -> URL { URL.documentsDirectory.appending(path:id.uuidString+".jpg") }
struct ReferencePhoto: View {
    let id: UUID
    @State private var open = false
    @State private var note = ""
    var body: some View {
        Button("Capture reference photo"){open = true}.disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            .sheet(isPresented:$open){ Camera { image in
                open = false
                do {
                    if let data = image?.jpegData(compressionQuality:0.8) {
                        try data.write(to:reference(id),options:[.atomic,.completeFileProtection]); note = "Photo saved"
                    }
                } catch { note = error.localizedDescription }
            } }
        Text(note)
    }
}
struct Camera: UIViewControllerRepresentable {
    var receive: (UIImage?)->Void
    func makeCoordinator() -> Delegate { Delegate(receive) }
    func makeUIViewController(context:Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ controller:UIImagePickerController,context:Context){}
    class Delegate: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let receive: (UIImage?)->Void
        init(_ f:@escaping (UIImage?)->Void){receive = f}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController){receive(nil)}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){ receive(info[.originalImage] as? UIImage) }
    }
}
func matches(_ image: UIImage,_ rule: Rule,mode: Mission) throws -> Bool {
    guard let cg = image.cgImage else {return false}
    if mode == .hunt {
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage:cg).perform([request])
        return request.results?.contains { $0.confidence > 0.25 && $0.identifier.lowercased().contains(rule.objectLabel ?? "cup") } == true
    }
    if mode == .barcode {
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage:cg).perform([request])
        return request.results?.contains{$0.payloadStringValue == rule.code} == true
    }
    func printOf(_ image: CGImage) throws -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage:image).perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }
    guard let saved = UIImage(contentsOfFile:reference(rule.id).path)?.cgImage,
          let first = try printOf(saved), let second = try printOf(cg) else {return false}
    var distance: Float = 0
    try first.computeDistance(&distance,to:second)
    return distance < 0.6
}
