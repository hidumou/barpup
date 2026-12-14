import AppKit

@MainActor
final class PuppyVoice {
    private var sound: NSSound?
    private var pending: Task<Void, Never>?

    func bark(breed: Int) {
        stop()
        pending = Task { [weak self] in
            let wave = await Self.synthesize(breed)
            guard !Task.isCancelled, let self, let voice = NSSound(data:wave) else { return }
            self.sound = voice
            voice.volume = 0.20
            voice.play()
        }
    }

    func stop() {
        pending?.cancel()
        pending = nil
        sound?.stop()
        sound = nil
    }

    // Build both yaps into one short PCM clip so stopping also silences the reply.
    private nonisolated static func synthesize(_ breed: Int) async -> Data {
        let pitches = [340.0, 265, 305, 380, 320, 420]
        let pitch = pitches[(breed % pitches.count + pitches.count) % pitches.count]
        let rate = 16_000
        var samples = [Int16](repeating:0,count:rate*32/100)
        var seed: UInt32 = 31
        for (offset, length, hz) in [(0,rate/10,pitch), (rate*18/100,rate*14/100,pitch*0.88)] {
            var phase = 0.0
            for i in 0..<length {
                let t = Double(i)/Double(length)
                // A raspy attack, quick pitch scoop, then a rounder falling vowel.
                let attack = min(1,t*18)
                let sweep = 0.92 + 0.5*min(1,t*7) - 0.78*t
                phase += 2 * .pi * hz * sweep / Double(rate)
                seed = 1664525 &* seed &+ 1013904223
                let noise = Double(seed >> 16)/32768 - 1
                let body = sin(phase) + 0.68*sin(phase*2) + (1-t)*0.55*sin(phase*3)
                let edge = 0.24*noise*exp(-10*t) + 0.15*sin(phase*5)
                let pixel = ((body + edge)*12).rounded()/12
                samples[offset+i] = Int16(11000*pixel*attack*(1-t)).littleEndian
            }
        }

        let size = UInt32(samples.count*2)
        var wave = Data("RIFF".utf8)
        func put<T: FixedWidthInteger>(_ n: T) {
            withUnsafeBytes(of:n.littleEndian) { wave.append(contentsOf:$0) }
        }
        put(size+36)
        wave.append(contentsOf:"WAVEfmt ".utf8)
        put(UInt32(16))
        put(UInt16(1)) // Linear PCM, mono.
        put(UInt16(1))
        put(UInt32(rate))
        put(UInt32(rate*2))
        put(UInt16(2))
        put(UInt16(16))
        wave.append(contentsOf:"data".utf8)
        put(size)
        samples.withUnsafeBytes { wave.append(contentsOf:$0) }
        return wave
    }
}
