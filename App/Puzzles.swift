import SwiftUI

struct Arithmetic: View {
    let x: Int
    let y: Int
    let multiply: Bool
    let pass: ()->Void
    @State private var digits = ""
    @State private var errors = 0
    @State private var wrong = false
    private var answer: Int { multiply ? x*y : x+y }
    var body: some View {
        VStack(spacing:14) {
            Text("\(x) \(multiply ? "×" : "+") \(y)").font(.system(size:46,weight:.bold,design:.rounded))
            HStack {
                Text("=").foregroundStyle(.secondary)
                Spacer()
                Text(digits.isEmpty ? "?" : digits).foregroundStyle(wrong ? Color.dawn:.orange).contentTransition(.numericText())
            }.font(.system(size:40,weight:.bold,design:.rounded)).padding(.horizontal,12)
            Divider()
            if wrong {Text("Try again").foregroundStyle(Color.dawn).font(.headline)}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:3),spacing:7) {
                ForEach(["7","8","9","4","5","6","1","2","3","⌫","0","✓"],id:\.self) { key in
                    Button {
                        switch key {
                        case "⌫": if !digits.isEmpty { digits.removeLast() }; wrong = false
                        case "✓":
                            if Int(digits) == answer { pass() }
                            else { wrong = true; errors += 1 }
                        default:
                            if wrong { digits = ""; wrong = false }
                            if digits.count < 6 {digits += key}
                        }
                    } label:{
                        Text(key).font(.title2.bold()).frame(maxWidth:.infinity,minHeight:59)
                            .foregroundStyle(.white).background(key == "✓" ? Color.dawn : Color.panel,in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain).accessibilityLabel(key == "✓" ? "Check" : key == "⌫" ? "Delete digit" : key)
                }
            }
        }.sensoryFeedback(.error,trigger:errors)
    }
}

struct GridMemory: View {
    let level: Int
    let pass: ()->Void
    @State private var target = Set<Int>()
    @State private var selected = Set<Int>()
    @State private var round = 0
    @State private var showing = true
    @State private var done = false
    private var width: Int {level > 4 ? 4 : 3}
    var body: some View {
        VStack(spacing:22) {
            Text(showing ? (round == 0 ? "Memorize" : "Try again") : "Tap the lit squares").font(.title2.bold()).foregroundStyle(.mint)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:width)) {
                ForEach(0..<(width*width),id:\.self) { n in
                    Button {
                        if !target.contains(n) {
                            showing = true; round += 1
                        } else {
                            selected.insert(n)
                            if target == selected {done = true;pass()}
                        }
                    } label:{
                        RoundedRectangle(cornerRadius:10).fill((showing ? target : selected).contains(n) ? Color.sky : Color.panel).aspectRatio(1,contentMode:.fit)
                    }.buttonStyle(.plain).accessibilityLabel("Square \(n+1)")
                }
            }.disabled(showing || done)
        }.task(id:round) {
            selected = []
            target = Set((0..<(width*width)).shuffled().prefix(2+level))
            try? await Task.sleep(for:.seconds(2))
            if !Task.isCancelled {showing = false}
        }
    }
}
