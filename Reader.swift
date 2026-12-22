import SwiftUI

// Speaks each new Skydive title, until stopped or talked over.
// A microphone open for as long as this is kept.
struct Listener {
    let kind: String, echoFree: Microphone.Meter?, hearsVoice: () -> Bool, loudness: () -> String
}

@MainActor
final class Reader: ObservableObject {
    enum State: Equatable { case off, waiting, speaking, paused, problem(String) }

    @AppStorage("gender") var gender = "male"
    @Published var key: String
    @Published private(set) var state = State.off
    @Published private(set) var last: Title?
    // For testing. Never put a title or the key in it.
    private(set) var report = ["Build \(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "?"), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)."]

    private let titles: () -> SkydiveTitles, url: URL
    private let listen: () throws -> Listener
    private var work: Task<Void, Never>?, speech: Task<TimeInterval, Error>?, again: Title?

    init(key: String, titles: @escaping () -> SkydiveTitles = { SkydiveTitles() }, url: URL = URL(string: "https://api.llynx.io/v2/audio/speech")!,
         listen: @escaping () throws -> Listener = { let microphone = try Microphone(); return Listener(kind: microphone.kind, echoFree: microphone.echoFree, hearsVoice: microphone.hearsVoice, loudness: { microphone.loudness }) }) {
        (self.key, self.titles, self.url, self.listen) = (key, titles, url, listen)
    }

    func toggle() {
        if let work {
            work.cancel()
            speech?.cancel()
            self.work = nil
            state = .off
            note("Stopped.")
        } else {
            state = .waiting
            note("Started.")
            work = Task { await run() }
        }
    }

    func repeatLast() {
        again = last
        speech?.cancel()
    }

    func note(_ line: String) { report.append("\(Date().formatted(date: .omitted, time: .standard)) \(line)") }

    private func run() async {
        // Without this, macOS slows the checks down when no window is in front.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Speaking Skydive’s titles")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let titles = titles()
        var listProblem: String?
        while !Task.isCancelled {
            do {
                let new = try titles.newTitles()
                if listProblem != nil { (listProblem, state) = (nil, .waiting) }
                for title in new where !Task.isCancelled { await speak(title) }
                if let title = again, !Task.isCancelled {
                    again = nil
                    await speak(title)
                }
            } catch where error.localizedDescription != listProblem {
                listProblem = error.localizedDescription
                state = .problem(error.localizedDescription)
                note(error.localizedDescription)
            } catch {}
            try? await Task.sleep(for: .seconds(0.25))
        }
    }

    private func speak(_ title: Title) async {
        let about = "Task \(title.task), “\(title.language)”, \(title.text.count) characters", started = Date()
        var listener: Listener?
        do {
            let opened = try listen()
            listener = opened
            note("\(about): speaking through \(Microphone.output), listening on the \(opened.kind) microphone.")
        } catch {
            note("\(about): speaking through \(Microphone.output). No stopping by voice: \(error.localizedDescription).")
        }
        defer { if let listener { note("\(about): \(listener.loudness()).") } }
        let hearsVoice = listener?.hearsVoice
        let speech = Task { [gender, key, url, echoFree = listener?.echoFree] in
            try await Voice.speak(title, gender: gender, key: key, url: url, echoFree: echoFree)
        }
        (self.speech, last, state) = (speech, title, .speaking)
        let interruption = Task {
            guard let hearsVoice, await wait(for: 0.3, until: hearsVoice, is: true) else { return false }
            speech.cancel()
            return true
        }
        let result = await speech.result
        interruption.cancel()
        guard !Task.isCancelled else { return }
        if await interruption.value, let hearsVoice {
            note("\(about): stopped by a voice after \(String(format: "%.1f", Date().timeIntervalSince(started))) s.")
            state = .paused
            guard await wait(for: 1, until: hearsVoice, is: false) else { return }
        } else if case .success(let delay) = result {
            note("\(about): done. First sound after \(String(format: "%.1f", delay)) s.")
        } else if case .failure(let error) = result, !speech.isCancelled {
            note("\(about): \(error.localizedDescription)")
            state = .problem(error.localizedDescription)
            return
        }
        state = .waiting
    }

    // Returns true once `hearsVoice` has stayed at `value` for that many seconds, or false if cancelled.
    private func wait(for seconds: TimeInterval, until hearsVoice: () -> Bool, is value: Bool) async -> Bool {
        var since = Date()
        while !Task.isCancelled {
            if hearsVoice() != value { since = Date() }
            if Date().timeIntervalSince(since) >= seconds { return true }
            try? await Task.sleep(for: .seconds(0.05))
        }
        return false
    }
}
