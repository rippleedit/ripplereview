// RippleDrop: the window. Drop an export in; it says where it's going, shows
// the review copy and the upload as two bars, and says when it's done.
// The work itself is in Engine.swift.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - The RippleReview look

extension Color {
    static let stage = Color(red: 5 / 255, green: 5 / 255, blue: 5 / 255)
    static let panel = Color(red: 16 / 255, green: 16 / 255, blue: 16 / 255)
    static let signal = Color(red: 1, green: 61 / 255, blue: 23 / 255)
    // Muted green, as for "Approved" in RippleReview: settled, finished.
    static let settled = Color(red: 86 / 255, green: 220 / 255, blue: 180 / 255)
    static func ink(_ opacity: Double = 1) -> Color { Color(red: 242 / 255, green: 240 / 255, blue: 234 / 255).opacity(opacity) }
}

extension Font {
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

struct Kicker: View {
    let text: String
    var color: Color = .ink(0.52)
    var body: some View {
        Text(text.uppercased()).font(.mono(10.5, .medium)).tracking(1.4).foregroundStyle(color)
    }
}

// The job code in RippleReview's code badge.
struct CodeTag: View {
    let code: String
    var body: some View {
        Text(code).font(.mono(11, .medium)).foregroundStyle(Color.signal)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.signal.opacity(0.55)))
    }
}

struct Pill: ButtonStyle {
    var solid = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 18).frame(height: 36)
            .foregroundStyle(solid ? Color.stage : Color.ink())
            .background(Capsule().fill(solid ? Color.ink(configuration.isPressed ? 0.78 : 1) : Color.ink(configuration.isPressed ? 0.08 : 0)))
            .overlay(Capsule().strokeBorder(solid ? Color.clear : Color.ink(0.18)))
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Capsule())
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.panel))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.ink(0.08)))
    }
}

struct Field<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Kicker(text: label)
            content
        }
    }
}

struct Box: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .padding(.horizontal, 11).frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.ink(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.ink(0.12)))
    }
}

// MARK: - State

struct Meter {
    var fraction = 0.0
    var detail = ""
    var started: Date?
    var done = false
}

struct Finished: Identifiable {
    let id = UUID()
    let code: String
    let what: String       // "Long form v3"
    let client: String
    let link: URL
    let at = Date()
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()
    static let newClientTag = "__new__"

    enum Screen { case idle, checking, confirmNew, confirmReplace, working, done, failed, connect }

    @Published var screen: Screen = .idle
    @Published var plan: Plan?
    @Published var queue: [URL] = []
    @Published var finished: [Finished] = []
    @Published var encode = Meter()
    @Published var upload = Meter()
    @Published var message = ""
    @Published var checking = ""

    // A new project, before it's confirmed.
    @Published var clientChoice = ""
    @Published var newClient = ""
    @Published var projectName = ""

    // Connecting to Dropbox (once).
    @Published var appKey = Dropbox.saved()?.app_key ?? ""
    @Published var connectCode = ""
    @Published var connectError = ""
    @Published var signInOpened = false
    private var verifier = ""

    let dropbox = Dropbox()
    let encoder = Encoder()
    private var task: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var lastFile: URL?
    private var uploadTotal: Int64 = 0
    private var lastDraw = Date.distantPast

    init(sample: Bool = false) {
        if !sample && Dropbox.saved() == nil { screen = .connect }
    }

    var busy: Bool { screen == .working || screen == .checking }

    // MARK: Taking files in

    func add(_ urls: [URL]) {
        let videos = urls.filter { Planner.videoTypes.contains($0.pathExtension.lowercased()) }
        if videos.isEmpty {
            if !urls.isEmpty && !busy {
                message = "That's not a video file. Drop an export (.mp4, .mov…)."
                screen = .failed
            }
            return
        }
        queue += videos
        badge()
        if [.idle, .done, .failed].contains(screen) { next() }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = true
        panel.message = "Choose an export to upload"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func badge() {
        NSApp?.dockTile.badgeLabel = queue.isEmpty ? nil : "\(queue.count)"
    }

    // The next file in line: read it, find its project, then go (or ask).
    func next() {
        guard !queue.isEmpty else {
            if screen != .done { screen = .idle }
            plan = nil
            return
        }
        let file = queue.removeFirst()
        badge()
        lastFile = file
        plan = nil
        checking = file.lastPathComponent
        screen = .checking
        task = Task {
            do {
                let plan = try await Planner.plan(for: file, dropbox: dropbox)
                self.plan = plan
                if plan.isNewProject {
                    clientChoice = plan.client
                    newClient = ""
                    projectName = plan.project
                    screen = .confirmNew
                } else if plan.replacing {
                    screen = .confirmReplace
                } else {
                    start(plan)
                }
            } catch is CancellationError {
            } catch {
                fail(error)
            }
        }
    }

    func skip() {
        task?.cancel()
        endActivity()
        screen = .idle
        next()
    }

    func retry() {
        if let lastFile { queue.insert(lastFile, at: 0) }
        screen = .idle
        next()
    }

    func dismissDone() {
        screen = .idle
        next()
    }

    private func fail(_ error: Error) {
        endActivity()
        message = error.localizedDescription
        screen = .failed
    }

    // MARK: A new project

    var chosenClient: String {
        let name = (clientChoice == Model.newClientTag ? newClient : clientChoice).trimmingCharacters(in: .whitespaces)
        // A "new" client that already exists is that client, spelled as in Dropbox.
        return plan?.allClients.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
    }

    var canConfirmNew: Bool {
        let project = projectName.trimmingCharacters(in: .whitespaces)
        return !chosenClient.isEmpty && !chosenClient.contains("/") && !project.isEmpty && !project.contains("/")
    }

    func confirmNew() {
        guard var plan, canConfirmNew else { return }
        var project = projectName.trimmingCharacters(in: .whitespaces)
        // RippleReview finds projects by their job code, so the folder must carry it.
        if Naming.jobCode(project) != plan.code { project = "\(plan.code) - \(project)" }
        plan.client = chosenClient
        plan.project = project
        start(plan)
    }

    // MARK: The work

    func start(_ plan: Plan) {
        self.plan = plan
        encode = Meter(started: Date())
        upload = Meter()
        uploadTotal = 0
        screen = .working
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                         reason: "Uploading an export to Dropbox")
        task = Task {
            do {
                try await Pipeline.run(plan, dropbox: dropbox, encoder: encoder) { [weak self] event in
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(event) } }
                }
                // Let the last progress reports land before saying done.
                try await Task.sleep(nanoseconds: 150_000_000)
                finish(plan)
            } catch is CancellationError {
                endActivity()
            } catch {
                fail(error)
            }
        }
    }

    func cancelWork() {
        task?.cancel()
        endActivity()
        screen = .idle
        next()
    }

    private func apply(_ event: Event) {
        guard screen == .working else { return }
        let now = Date()
        switch event {
        case let .encoding(fraction, speed):
            guard now.timeIntervalSince(lastDraw) > 0.1 else { return }
            lastDraw = now
            encode.fraction = fraction
            let elapsed = now.timeIntervalSince(encode.started ?? now)
            var parts: [String] = []
            if let speed, let x = Double(speed.replacingOccurrences(of: "x", with: "")) { parts.append(String(format: "%.1f× real time", x)) }
            if fraction > 0.02 && elapsed > 3 { parts.append("\(Say.clock(elapsed / fraction - elapsed)) left") }
            encode.detail = parts.joined(separator: " · ")
        case let .encoded(size):
            encode.fraction = 1
            encode.done = true
            encode.detail = "\(Say.size(size)) · took \(Say.clock(now.timeIntervalSince(encode.started ?? now)))"
            upload.started = now
        case let .uploading(sent, total):
            uploadTotal = total
            guard now.timeIntervalSince(lastDraw) > 0.1 else { return }
            lastDraw = now
            upload.fraction = Double(sent) / Double(max(total, 1))
            let elapsed = now.timeIntervalSince(upload.started ?? now)
            var parts = ["\(Say.size(sent)) of \(Say.size(total))"]
            if elapsed > 1 && sent > 0 {
                let rate = Double(sent) / elapsed
                parts.append(String(format: "%.1f MB/s", rate / 1e6))
                if elapsed > 3 { parts.append("\(Say.clock(Double(total - sent) / rate)) left") }
            }
            upload.detail = parts.joined(separator: " · ")
        case .uploaded:
            upload.fraction = 1
            upload.done = true
            upload.detail = "\(Say.size(uploadTotal)) · took \(Say.clock(now.timeIntervalSince(upload.started ?? now)))"
        }
    }

    private func finish(_ plan: Plan) {
        endActivity()
        let what = [plan.cut, plan.version.map(Naming.versionLabel)].compactMap { $0 }.joined(separator: " ")
        finished.insert(Finished(code: plan.code, what: what, client: plan.client, link: plan.reviewLink), at: 0)
        screen = .done
        if NSApp?.isActive == false { NSApp?.requestUserAttention(.informationalRequest) }
        // More waiting: show this one for a moment, then carry on.
        if !queue.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                MainActor.assumeIsolated { if self?.screen == .done { self?.next() } }
            }
        }
    }

    private func endActivity() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    // MARK: Connecting Dropbox

    func showConnect() {
        guard !busy else { return }
        connectError = ""
        connectCode = ""
        signInOpened = false
        screen = .connect
    }

    func openSignIn() {
        let key = appKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return }
        let (url, verifier) = Connect.start(appKey: key)
        self.verifier = verifier
        signInOpened = true
        connectError = ""
        NSWorkspace.shared.open(url)
    }

    func finishConnect() {
        let key = appKey.trimmingCharacters(in: .whitespaces)
        let code = connectCode.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await Connect.finish(appKey: key, code: code, verifier: verifier)
                screen = .idle
                next()
            } catch {
                connectError = error.localizedDescription
            }
        }
    }
}

// MARK: - Screens

struct Lockup: View {
    var body: some View {
        HStack(spacing: 11) {
            if let logo = NSImage(named: "logotype") {
                Image(nsImage: logo).resizable().interpolation(.high).scaledToFit().frame(height: 21)
            } else {
                Text("RippleEdit").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink())
            }
            Circle().fill(Color.ink(0.28)).frame(width: 3, height: 3)
            Text("DROP").font(.mono(12, .medium)).tracking(2.4).foregroundStyle(Color.ink(0.76))
        }
    }
}

struct DropZone: View {
    @EnvironmentObject var model: Model
    let targeted: Bool
    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(targeted ? Color.signal : Color.ink(0.52))
                .offset(y: targeted ? 3 : 0)
            Text("Drop an export").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink())
            Text("Named like SIM-20_Title_LF_v1.mp4").font(.mono(11)).foregroundStyle(Color.ink(0.4))
            Button("or choose a file") { model.choose() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.ink(0.52)).underline()
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(targeted ? Color.signal.opacity(0.07) : Color.ink(0.015)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(targeted ? Color.signal : Color.ink(0.14),
                                                                 style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
        .animation(.easeOut(duration: 0.15), value: targeted)
    }
}

struct JobHeader: View {
    let plan: Plan
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CodeTag(code: plan.code)
                Text(plan.projectTitle).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink()).lineLimit(1)
                if plan.isNewProject { Kicker(text: "New", color: .signal) }
            }
            Text([plan.client, plan.cut, plan.version.map(Naming.versionLabel)].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 13)).foregroundStyle(Color.ink(0.52))
        }
    }
}

struct MeterRow: View {
    let label: String
    let meter: Meter
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                if meter.done {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.settled)
                }
                Kicker(text: label, color: meter.done ? .settled : meter.started == nil ? .ink(0.3) : .ink(0.76))
                Spacer()
                if !meter.done && meter.started != nil {
                    Text("\(Int(meter.fraction * 100))%").font(.mono(11, .medium)).foregroundStyle(Color.ink(0.76)).monospacedDigit()
                }
            }
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.ink(0.08))
                    Capsule().fill(meter.done ? Color.settled : Color.signal)
                        .frame(width: meter.fraction > 0 ? max(4, box.size.width * meter.fraction) : 0)
                }
            }
            .frame(height: 4)
            .animation(.linear(duration: 0.3), value: meter.fraction)
            Text(meter.detail.isEmpty ? (meter.started == nil ? "Waiting" : "Starting…") : meter.detail)
                .font(.mono(11)).foregroundStyle(Color.ink(0.52)).lineLimit(1)
        }
    }
}

struct Working: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                if let plan = model.plan { JobHeader(plan: plan) }
                Spacer().frame(height: 30)
                MeterRow(label: "Review copy", meter: model.encode)
                Spacer().frame(height: 26)
                MeterRow(label: "Upload to Dropbox", meter: model.upload)
                Spacer()
                HStack {
                    if !model.queue.isEmpty {
                        Text("\(model.queue.count) more waiting").font(.mono(11)).foregroundStyle(Color.ink(0.4))
                    }
                    Spacer()
                    Button("Cancel") { model.cancelWork() }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.ink(0.52))
                }
            }
        }
    }
}

struct Checking: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            VStack(spacing: 14) {
                ProgressView().controlSize(.small)
                Text("Finding its project in Dropbox").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink(0.76))
                Text(model.checking).font(.mono(11)).foregroundStyle(Color.ink(0.4)).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct ConfirmNew: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            if let plan = model.plan {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Kicker(text: "New project", color: .signal)
                        Text("\(plan.code) isn't in Dropbox yet.").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink())
                    }
                    Field(label: "Client") {
                        HStack {
                            Picker("", selection: $model.clientChoice) {
                                if model.clientChoice.isEmpty { Text("Choose a client").tag("") }
                                ForEach(plan.allClients, id: \.self) { Text($0).tag($0) }
                                Divider()
                                Text("New client…").tag(Model.newClientTag)
                            }
                            .labelsHidden().pickerStyle(.menu).fixedSize()
                            Spacer()
                        }
                        if model.clientChoice == Model.newClientTag {
                            TextField("Client name, e.g. Kxng Beats", text: $model.newClient).modifier(Box())
                        } else if plan.suggestedClients.isEmpty {
                            Text("No client uses \(Naming.letters(plan.code)) yet. Pick one, or add a new client.")
                                .font(.system(size: 12)).foregroundStyle(Color.ink(0.4))
                        }
                    }
                    Field(label: "Project folder") {
                        TextField("", text: $model.projectName).modifier(Box())
                    }
                    Text("\(plan.name) · \(plan.specs.summary)")
                        .font(.mono(11)).foregroundStyle(Color.ink(0.4)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        Spacer()
                        Button("Skip") { model.skip() }.buttonStyle(Pill())
                        Button("Create & upload") { model.confirmNew() }.buttonStyle(Pill(solid: true))
                            .disabled(!model.canConfirmNew).keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
    }
}

struct ConfirmReplace: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            if let plan = model.plan {
                VStack(alignment: .leading, spacing: 18) {
                    JobHeader(plan: plan)
                    VStack(alignment: .leading, spacing: 8) {
                        Kicker(text: "Already up", color: .signal)
                        Text("\(plan.cut)\(plan.version.map { " " + Naming.versionLabel($0) } ?? "") is already in RippleReview. Replace it with this export?")
                            .font(.system(size: 14)).foregroundStyle(Color.ink(0.76)).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        Spacer()
                        Button("Skip") { model.skip() }.buttonStyle(Pill())
                        Button("Replace") { model.start(plan) }.buttonStyle(Pill(solid: true)).keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
    }
}

struct Done: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            VStack(spacing: 14) {
                Spacer()
                ZStack {
                    Circle().fill(Color.settled.opacity(0.12)).frame(width: 58, height: 58)
                    Image(systemName: "checkmark").font(.system(size: 22, weight: .semibold)).foregroundStyle(Color.settled)
                }
                Text("Uploaded").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.ink())
                if let last = model.finished.first {
                    Text("\(last.code) · \(last.what) is in RippleReview, ready for \(last.client) to review.")
                        .font(.system(size: 13)).foregroundStyle(Color.ink(0.64)).multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                    HStack(spacing: 10) {
                        Button("Open in RippleReview") { NSWorkspace.shared.open(last.link) }.buttonStyle(Pill(solid: true))
                        if model.queue.isEmpty { Button("Done") { model.dismissDone() }.buttonStyle(Pill()) }
                    }
                    .padding(.top, 6)
                    if !model.queue.isEmpty {
                        Text("Next up in a moment: \(model.queue.count) more").font(.mono(11)).foregroundStyle(Color.ink(0.4))
                    }
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct Failed: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Kicker(text: "Couldn't upload", color: .signal)
                Text(model.message).font(.system(size: 14)).foregroundStyle(Color.ink(0.76)).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Spacer()
                    Button(model.queue.isEmpty ? "OK" : "Skip") { model.skip() }.buttonStyle(Pill())
                    Button("Try again") { model.retry() }.buttonStyle(Pill(solid: true))
                }
            }
        }
    }
}

struct ConnectDropbox: View {
    @EnvironmentObject var model: Model
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Kicker(text: "Connect Dropbox", color: .signal)
                    Text("Once only, so RippleDrop can upload.").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink())
                }
                Field(label: "App key") {
                    TextField("dropbox.com/developers/apps → RippleReview → Settings", text: $model.appKey).modifier(Box())
                }
                if model.signInOpened {
                    Field(label: "Code from Dropbox") {
                        TextField("Click Allow in the browser, then paste the code here", text: $model.connectCode).modifier(Box())
                    }
                }
                if !model.connectError.isEmpty {
                    Text(model.connectError).font(.system(size: 12)).foregroundStyle(Color.signal).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Spacer()
                    if Dropbox.saved() != nil { Button("Cancel") { model.screen = .idle }.buttonStyle(Pill()) }
                    if model.signInOpened {
                        Button("Open again") { model.openSignIn() }.buttonStyle(Pill())
                        Button("Connect") { model.finishConnect() }.buttonStyle(Pill(solid: true))
                            .disabled(model.connectCode.trimmingCharacters(in: .whitespaces).isEmpty)
                    } else {
                        Button("Open Dropbox") { model.openSignIn() }.buttonStyle(Pill(solid: true))
                            .disabled(model.appKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }
}

struct FinishedList: View {
    let items: [Finished]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Kicker(text: "Uploaded", color: .ink(0.4)).padding(.bottom, 6)
            ForEach(items) { item in
                Button { NSWorkspace.shared.open(item.link) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.settled)
                        Text("\(item.code) · \(item.what)").font(.system(size: 12.5)).foregroundStyle(Color.ink(0.76)).lineLimit(1)
                        Text(item.client).font(.system(size: 12.5)).foregroundStyle(Color.ink(0.4))
                        Spacer()
                        Text(item.at, style: .time).font(.mono(10.5)).foregroundStyle(Color.ink(0.4))
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium)).foregroundStyle(Color.ink(0.4))
                    }
                    .frame(height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Rectangle().fill(Color.ink(0.06)).frame(height: 1) }
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: Model
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
                Lockup().padding(.top, 8).padding(.bottom, 24)
                Group {
                    switch model.screen {
                    case .idle: DropZone(targeted: targeted)
                    case .checking: Checking()
                    case .confirmNew: ConfirmNew()
                    case .confirmReplace: ConfirmReplace()
                    case .working: Working()
                    case .done: Done()
                    case .failed: Failed()
                    case .connect: ConnectDropbox()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    // Drops are welcome at any time: they join the queue.
                    if targeted && model.screen != .idle {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(Color.signal, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    }
                }
                let recent = Array(model.finished.dropFirst(model.screen == .done ? 1 : 0).prefix(3))
                if !recent.isEmpty && model.screen != .connect {
                    FinishedList(items: recent).padding(.top, 16)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        .frame(width: 520, height: 520)
        // One black surface with the ember glow, right up under the window buttons.
        .background {
            ZStack {
                Color.stage
                RadialGradient(colors: [Color.signal.opacity(0.14), .clear], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: 330)
            }
            .ignoresSafeArea()
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { model.add([url]) } }
                }
            }
            return true
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Files dropped on the Dock icon, or opened with RippleDrop from Finder.
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated { Model.shared.add(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let busy = MainActor.assumeIsolated { Model.shared.busy }
        guard busy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "An upload is still running"
        alert.informativeText = "Quitting stops it. You can drop the export again later."
        alert.addButton(withTitle: "Keep uploading")
        alert.addButton(withTitle: "Quit anyway")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let at = args.firstIndex(of: "--snapshot"), args.count > at + 1 {
            MainActor.assumeIsolated { Snapshots.write(to: URL(fileURLWithPath: args[at + 1])) }
            NSApp.terminate(nil)
        }
        // Open the real window on one sample screen, for checking the design.
        if let at = args.firstIndex(of: "--show"), args.count > at + 1 {
            MainActor.assumeIsolated { Snapshots.setup(args[at + 1], Model.shared) }
        }
    }
}

@main
struct RippleDropApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model.shared

    var body: some Scene {
        Window("RippleDrop", id: "main") {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose Export…") { model.choose() }.keyboardShortcut("o")
            }
            CommandGroup(after: .appInfo) {
                Button("Connect Dropbox…") { model.showConnect() }
            }
        }
    }
}

// MARK: - Every screen with sample data, for checking the design without a mouse
//   RippleDrop --snapshot <folder>   pictures of all screens (fields show as placeholders)
//   RippleDrop --show <name>         the real window on one screen, e.g. --show 3-new-project

@MainActor
enum Snapshots {
    static let names = ["1-idle", "2-checking", "3-new-project", "4-new-client", "5-replace", "6-encoding",
                        "7-uploading", "8-done", "9-failed", "10-connect"]

    static func setup(_ name: String, _ m: Model) {
        let file = URL(fileURLWithPath: "/Volumes/ERF_WORK2/RippleEdit/Sim/SIM-20 - Lil Baby Breakdown/Exports/SIM-20_Lil-Baby-Breakdown_LF_v1.mp4")
        let specs = Specs(width: 3840, height: 2160, fps: 23.976, bitrate: 49_983_959, size: 2_485_400_331, duration: 412, codec: "h264")
        let clients = ["Antar", "Donny", "Nile Waves", "Sim"]
        let fresh = Plan(file: file, specs: specs, code: "SIM-20", client: "Sim", project: "SIM-20 - Lil Baby Breakdown", isNewProject: true,
                         suggestedClients: ["Sim"], allClients: clients, replacing: false)
        let again = Plan(file: file.deletingLastPathComponent().appendingPathComponent("SIM-19_HNDRXX-Cookup_LF_v3.mp4"), specs: specs,
                         code: "SIM-19", client: "Sim", project: "SIM-19 - HNDRXX Cookup", isNewProject: false,
                         suggestedClients: ["Sim"], allClients: clients, replacing: true)
        let done = Finished(code: "SIM-19", what: "Long form v3", client: "Sim", link: again.reviewLink)
        let older = Finished(code: "NIL-11", what: "Short 02 v1", client: "Nile Waves", link: again.reviewLink)

        switch name {
        case "2-checking":
            m.checking = file.lastPathComponent
            m.screen = .checking
        case "3-new-project":
            m.plan = fresh; m.clientChoice = "Sim"; m.projectName = fresh.project
            m.screen = .confirmNew
        case "4-new-client":
            let plan = Plan(file: file, specs: specs, code: "KXB-1", client: "", project: "KXB-1 - Beat Video", isNewProject: true,
                            suggestedClients: [], allClients: clients, replacing: false)
            m.plan = plan; m.clientChoice = Model.newClientTag; m.newClient = "Kxng Beats"; m.projectName = plan.project
            m.screen = .confirmNew
        case "5-replace":
            m.plan = again
            m.screen = .confirmReplace
        case "6-encoding":
            m.plan = fresh; m.queue = [file]
            m.encode = Meter(fraction: 0.42, detail: "2.4× real time · 1m 50s left", started: Date())
            m.upload = Meter()
            m.screen = .working
        case "7-uploading":
            m.plan = again
            m.encode = Meter(fraction: 1, detail: "149 MB · took 3m 12s", started: Date(), done: true)
            m.upload = Meter(fraction: 0.63, detail: "1.6 GB of 2.6 GB · 14.3 MB/s · 1m 10s left", started: Date())
            m.finished = [older]
            m.screen = .working
        case "8-done":
            m.finished = [done, older]
            m.screen = .done
        case "9-failed":
            m.message = "“SIM-20_Lil-Baby-Breakdown_LF_v1.mp4” can't be read. If it's still exporting or copying, drop it again when it's finished."
            m.screen = .failed
        case "10-connect":
            m.appKey = ""
            m.screen = .connect
        default:
            m.screen = .idle
        }
    }

    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names {
            let model = Model(sample: true)
            setup(name, model)
            let renderer = ImageRenderer(content: ContentView().environmentObject(model).environment(\.colorScheme, .dark))
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: folder.appendingPathComponent("\(name).png"))
        }
    }
}
