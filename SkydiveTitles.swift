import Foundation
import NaturalLanguage
import SQLite3

struct Problem: LocalizedError { let errorDescription: String? }

struct Title: Hashable {
    let task: Int64, text: String

    // One of the languages Llynx can speak. English when macOS is not at least half sure.
    var language: String {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.arabic, .bengali, .german, .english, .spanish, .french, .gujarati, .hindi, .japanese, .marathi,
                                          .punjabi, .portuguese, .romanian, .russian, .slovak, .tamil, .simplifiedChinese, .traditionalChinese]
        recognizer.processString(text)
        let best = recognizer.languageHypotheses(withMaximum: 1).first { $0.value >= 0.5 }?.key ?? .english
        return String(best.rawValue.prefix(2))  // "zh-Hans" is "zh" to the speech API.
    }
}

// Reads titles from Skydive's task list, read-only, and returns each new one once. Skydive can change a title while it works.
final class SkydiveTitles {
    private let folder: URL
    private var seen: Set<Title>?

    init(folder: URL = .libraryDirectory.appending(path: "Application Support/com.openai.sky.dive/Tasks")) { self.folder = folder }

    // The first call returns nothing: it notes the titles that are already there.
    func newTitles() throws -> [Title] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .map { $0.appending(path: "primary.sqlite3").path }.filter(FileManager.default.fileExists)
        guard !files.isEmpty else { throw Problem(errorDescription: "Skydive’s task list was not found. Open Skydive first.") }
        let titles = try files.flatMap(currentTitles)
        defer { seen = (seen ?? []).union(titles) }
        return titles.filter { seen?.contains($0) == false }
    }

    private func currentTitles(in file: String) throws -> [Title] {
        var database: OpaquePointer?, query: OpaquePointer?
        defer { sqlite3_finalize(query); sqlite3_close(database) }
        // Records are JSON stored as bytes. Thirty covers anything that changes while Llynx is speaking.
        let sql = """
            SELECT id, json_extract(task, '$.title') FROM (SELECT id, CAST(record AS TEXT) AS task FROM tasks ORDER BY id DESC LIMIT 30)
            WHERE json_extract(task, '$.title') <> '' ORDER BY id
            """
        var titles = [Title]()
        guard sqlite3_open_v2(file, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(database, sql, -1, &query, nil) == SQLITE_OK else { throw unreadable(database) }
        while true {
            switch sqlite3_step(query) {
            case SQLITE_ROW: titles.append(Title(task: sqlite3_column_int64(query, 0), text: String(cString: sqlite3_column_text(query, 1))))
            case SQLITE_DONE: return titles
            default: throw unreadable(database)
            }
        }
    }
    private func unreadable(_ database: OpaquePointer?) -> Problem {
        Problem(errorDescription: "Skydive’s task list could not be read: \(String(cString: sqlite3_errmsg(database))).")
    }
}
