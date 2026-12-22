import Foundation
import SQLite3

func check(_ ok: Bool, _ what: String) { if !ok { print("FAILED: \(what)"); exit(1) } }
func problem(_ work: () async throws -> Void) async -> String {
    do { try await work(); return "" } catch { return error.localizedDescription }
}
let url = URL(string: "http://127.0.0.1:\(CommandLine.arguments[1])/")!
let folder = URL(fileURLWithPath: CommandLine.arguments[2])

// Languages
for (language, text) in ["en": "Copy water formula", "hi": "हाँ, आपकी आवाज़ आ रही है।", "zh": "你好，今天天气很好"] {
    check(Title(task: 1, text: text).language == language, "language of “\(text)”")
}
for text in ["42", "Skydive test"] { check(Title(task: 1, text: text).language == "en", "English when unsure: “\(text)”") }

// Task list
let missing = SkydiveTitles(folder: folder.appending(path: "none"))
check(await problem { _ = try missing.newTitles() }.contains("Open Skydive first"), "missing list")
let list = folder.appending(path: "account")
try FileManager.default.createDirectory(at: list, withIntermediateDirectories: true)
var database: OpaquePointer?
sqlite3_open(list.appending(path: "primary.sqlite3").path, &database)
func run(_ sql: String) { check(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK, sql) }
func save(_ id: Int, _ state: String, _ title: String) {
    run("INSERT OR REPLACE INTO tasks VALUES (\(id), CAST(json_object('state', '\(state)', 'title', '\(title)') AS BLOB))")
}
run("PRAGMA journal_mode=WAL; CREATE TABLE tasks (id INTEGER PRIMARY KEY, record BLOB)")
save(1, "done", "Old")
let titles = SkydiveTitles(folder: folder)
check(try titles.newTitles().isEmpty, "returned an old title")
save(2, "active", "Searching")
save(3, "queued", "")
run("INSERT INTO tasks VALUES (4, CAST('{\"state\":\"queued\"}' AS BLOB))")
check(try titles.newTitles() == [Title(task: 2, text: "Searching")], "a title while Skydive works, and no blank or missing ones")
save(2, "active", "Comparing")
save(3, "done", "तीन")
check(try titles.newTitles() == [Title(task: 2, text: "Comparing"), Title(task: 3, text: "तीन")], "changed titles in order")
save(2, "done", "Comparing")
check(try titles.newTitles().isEmpty, "returned a title twice")

// Voice
let hindi = Title(task: 1, text: "नमस्ते")
var start = Date()
let delay = try await Voice.speak(hindi, gender: "male", key: "test-key", url: url)
let whole = Date().timeIntervalSince(start)
check(delay < 0.8 && whole > 2 && whole < 3.2, "timing: first sound \(delay), whole \(whole)")
check(await problem { _ = try await Voice.speak(hindi, gender: "male", key: "wrong", url: url) }.contains("A valid API credential is required."), "refused key")
start = Date()
let speaking = Task { try await Voice.speak(hindi, gender: "male", key: "test-key", url: url) }
try await Task.sleep(for: .seconds(0.5))
speaking.cancel()
_ = await speaking.result
check(Date().timeIntervalSince(start) < 0.8, "Stop was slow")

// The whole app without its windows: list, voice, stopping and talking over it. The stand-in speaks for two seconds.
var talking = false
var microphone = true
let reader = Reader(key: "test-key", titles: { SkydiveTitles(folder: folder) }, url: url, listen: {
    guard microphone else { throw Problem(errorDescription: "the test microphone is off") }
    return Listener(kind: "test", echoFree: nil, hearsVoice: { talking }, loudness: { "test loudness" })
})
@MainActor func reaches(_ state: Reader.State, within seconds: TimeInterval, _ what: String) async throws {
    let limit = Date() + seconds
    while reader.state != state {
        check(Date() < limit, "\(what): still \(reader.state)")
        try await Task.sleep(for: .seconds(0.02))
    }
}
reader.toggle()
try await reaches(.waiting, within: 0, "start")
try await Task.sleep(for: .seconds(0.4))
save(5, "active", "Looking")
try await reaches(.speaking, within: 0.5, "a new title")
try await Task.sleep(for: .seconds(0.4))
talking = true
try await Task.sleep(for: .seconds(0.15))
talking = false
try await Task.sleep(for: .seconds(0.5))
check(reader.state == .speaking, "a short noise stopped it")
talking = true
try await reaches(.paused, within: 0.5, "talking over it")
save(5, "active", "Found it")
try await Task.sleep(for: .seconds(1.3))
check(reader.state == .paused, "spoke while the person was talking")
talking = false
try await reaches(.speaking, within: 1.6, "the next title once quiet")
check(reader.last?.text == "Found it", "spoke the wrong title")
try await reaches(.waiting, within: 3, "finished")
reader.repeatLast()
try await reaches(.speaking, within: 0.5, "repeat")
reader.toggle()
try await reaches(.off, within: 0, "stop")
try await Task.sleep(for: .seconds(0.5))
save(5, "done", "Missed")
try await Task.sleep(for: .seconds(0.5))
check(reader.state == .off, "spoke after Stop")

reader.key = "wrong"
microphone = false
reader.toggle()
try await Task.sleep(for: .seconds(0.4))
save(6, "done", "Refused")
try await reaches(.problem("The speech API said no: A valid API credential is required."), within: 1, "refused key")
reader.toggle()
run("ALTER TABLE tasks RENAME TO moved")
reader.toggle()
try await reaches(.problem("Skydive’s task list could not be read: no such table: tasks."), within: 0.5, "unreadable list")
run("ALTER TABLE moved RENAME TO tasks")
try await reaches(.waiting, within: 0.5, "list is back")
reader.toggle()
let report = reader.report.joined(separator: "\n")
check(report.contains("listening on the test microphone") && report.contains("No stopping by voice: the test microphone is off.") && report.contains("stopped by a voice") && report.contains(": test loudness.") && !report.contains("Looking") && !report.contains("test-key"), "report:\n\(report)")

print(String(format: "Reader checks passed. First sound after %.2f s; two seconds of audio took %.2f s.", delay, whole))
