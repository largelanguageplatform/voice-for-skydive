import AVFoundation

enum Voice {
    // Plays the title as it streams in. Returns the seconds until the first sound, once all of it has played.
    // With a meter, it plays through Apple's voice processing, as calls do, which removes this sound from the microphone,
    // and measures what the microphone hears besides it.
    static func speak(_ title: Title, gender: String, key: String, url: URL = URL(string: "https://api.llynx.io/v2/audio/speech")!,
                      echoFree meter: Microphone.Meter? = nil) async throws -> TimeInterval {
        let asked = Date()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "input": title.text, "language": title.language, "gender": gender, "response_format": "pcm", "stream": true] as [String: Any])
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let rate = http.value(forHTTPHeaderField: "X-Llynx-Sample-Rate").flatMap(Double.init),
              let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else {
            let body = try await bytes.reduce(into: Data()) { $0.append($1) }
            let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
            throw Problem(errorDescription: "The speech API said no: \(error?["message"] as? String ?? "Unexpected reply.")")
        }

        // If voice processing can't start, Llynx still speaks, and the report gives the error.
        let (engine, player): (AVAudioEngine, AVAudioPlayerNode)
        do {
            (engine, player) = try start(format, echoFree: meter)
        } catch let error as NSError where meter != nil {
            meter?.failed(error.code)
            (engine, player) = try start(format, echoFree: nil)
        }
        defer { engine.stop() }
        player.play()

        var samples = [Float](), low: UInt8?, firstSound: Date?, end = Date()
        func play() {
            guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return }
            buffer.frameLength = buffer.frameCapacity
            buffer.floatChannelData![0].update(from: samples, count: samples.count)
            player.scheduleBuffer(buffer, completionHandler: nil)
            firstSound = firstSound ?? Date()
            end = max(end, Date()) + Double(samples.count) / rate
            samples = []
        }
        // Two bytes make one sample, low byte first. Play in fifths of a second.
        for try await byte in bytes {
            guard let first = low else { low = byte; continue }
            samples.append(Float(Int16(bitPattern: UInt16(byte) << 8 | UInt16(first))) / 32768)
            low = nil
            if samples.count >= Int(rate / 5) { play() }
        }
        play()
        try await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 0.2))
        return (firstSound ?? Date()).timeIntervalSince(asked)
    }

    private static func start(_ format: AVAudioFormat, echoFree meter: Microphone.Meter?) throws -> (AVAudioEngine, AVAudioPlayerNode) {
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        if let meter {
            let microphone = engine.inputNode
            try microphone.setVoiceProcessingEnabled(true)
            microphone.isVoiceProcessingAGCEnabled = false  // Keep faint sounds faint.
            microphone.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
            // Apple's rule for voice processing: the microphone's output format and the speaker's input format are the same.
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: microphone.outputFormat(forBus: 0))
            // The first channel is measured.
            microphone.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
                meter.add(UnsafeBufferPointer(start: buffer.floatChannelData?[0], count: Int(buffer.frameLength)))
            }
        }
        try engine.start()
        return (engine, player)
    }
}
