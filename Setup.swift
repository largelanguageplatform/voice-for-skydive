import AVFoundation
import SwiftUI

struct SetupView: View {
    static let instruction = """
        While you work, keep updating the task’s title. Before each main step, set it to one short sentence, in my language, \
        saying what you are doing or what you found. When you finish, set it to your full answer.
        """
    @ObservedObject var reader: Reader
    let toggle: () -> Void
    @State private var copied = false
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Hear Skydive in a Llynx voice").font(.title.bold())
                Text("You talk to Skydive as usual. Llynx tells you what it’s doing, and its answer.").foregroundStyle(.secondary)
            }
            step(1, "Tell Skydive to share its progress", "In the ChatGPT app, open Skydive’s settings, then Custom instructions, then Edit. Paste this at the end and save.") {
                Text(Self.instruction).font(.callout).padding(10).background(.quaternary, in: .rect(cornerRadius: 8))
                Button(copied ? "Copied" : "Copy instruction") {
                    copy(Self.instruction)
                    copied = true
                }
            }
            step(2, "Add your Llynx key and pick a voice", "The key is kept in this Mac’s Keychain.") {
                HStack {
                    SecureField("Llynx API key", text: $reader.key).onChange(of: reader.key) { _, key in
                        reader.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
                        Keychain.save(reader.key)
                    }
                    Link("Get a key", destination: URL(string: "https://api.llynx.io")!)
                }
                Picker("Voice", selection: $reader.gender) {
                    Text("Male").tag("male")
                    Text("Female").tag("female")
                }
                .pickerStyle(.segmented).fixedSize()
            }
            step(3, "Stop Llynx by talking", "While it speaks, Llynx checks the microphone for a voice and goes quiet when it hears one. Nothing is recorded or sent.") {
                switch microphone {
                case .authorized: Label("Microphone allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .notDetermined:
                    Button("Allow microphone") {
                        AVCaptureDevice.requestAccess(for: .audio) { _ in
                            Task { @MainActor in microphone = AVCaptureDevice.authorizationStatus(for: .audio) }
                        }
                    }
                default: Link("Turn it on in System Settings", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            }
            step(4, "Start", "Hold Control and Option and press L (\(Shortcut.label)) in any app, or use the Llynx widget on your screen. The same keys stop it.") {
                Button(reader.state == .off ? "Start" : "Stop", action: toggle).buttonStyle(.borderedProminent).disabled(reader.key.isEmpty)
                if case .problem(let problem) = reader.state { Text(problem).foregroundStyle(.red) }
            }
            Divider()
            HStack {
                Text("Llynx reads Skydive’s task titles on this Mac and sends new ones to the Llynx speech API.").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Copy test report") { copy(reader.report.joined(separator: "\n")) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 500)
        .padding(28)
    }

    private func step(_ number: Int, _ title: String, _ detail: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)").font(.headline).foregroundStyle(Color.pill).frame(width: 26, height: 26).background(Color.cream, in: .circle)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
                content()
            }
        }
    }
    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

enum Keychain {
    private static let item = [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.llynx.skydive-preview", kSecAttrAccount: "speech-api-key"] as [CFString: Any]

    static func load() -> String {
        var data: CFTypeRef?
        SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &data)
        return (data as? Data).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespaces) } ?? ""
    }
    // Changes a saved key in place, because macOS won't let a newer build delete a key that an older one saved.
    // It also ignores an empty value, so a cleared key is saved as a space.
    static func save(_ key: String) {
        let data = [kSecValueData: Data((key.isEmpty ? " " : key).utf8)] as [CFString: Any]
        if SecItemUpdate(item as CFDictionary, data as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item.merging(data) { $1 } as CFDictionary, nil)
        }
    }
}
