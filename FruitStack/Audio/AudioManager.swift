import AVFoundation
import Foundation

/// Sound effects and music on AVAudioEngine. The game is fully playable without it (A-7).
final class AudioManager {
    private let engine = AVAudioEngine()
    private let sfxMixer = AVAudioMixerNode()
    private let musicMixer = AVAudioMixerNode()
    private let musicNode = AVAudioPlayerNode()
    private var voices: [AVAudioPlayerNode] = []
    private var voiceStart: [TimeInterval] = []
    private var voiceTag: [String] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var musicBuffer: AVAudioPCMBuffer?
    private var format: AVAudioFormat?
    private var started = false
    private var lastPlayed: [String: TimeInterval] = [:]
    private let voiceCount = 14

    var musicVolume: Float = 0 {
        didSet {
            musicMixer.outputVolume = musicVolume * duck
            if musicVolume > 0 { startMusic() }
        }
    }
    var sfxVolume: Float = 0.8 { didSet { sfxMixer.outputVolume = sfxVolume } }
    private var duck: Float = 1

    init() {
        let names = ["sfx_drop", "sfx_land", "sfx_watermelon", "sfx_watermelon_pair", "sfx_warning", "sfx_gameover",
                     "sfx_menu_move", "sfx_menu_confirm", "sfx_menu_back", "sfx_pop"]
            + (1 ... 11).map { String(format: "sfx_merge_%02d", $0) }
            + (1 ... 8).map { String(format: "sfx_chain_%02d", $0) }
        for n in names {
            if let b = loadBuffer(n, ext: "wav") { buffers[n] = b }
        }
        format = buffers.values.first?.format
        musicBuffer = loadBuffer("music_market", ext: "m4a")
        setUp()
    }

    private func loadBuffer(_ name: String, ext: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Audio")
            ?? Bundle.main.url(forResource: name, withExtension: ext),
            let file = try? AVAudioFile(forReading: url),
            let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { return nil }
        do { try file.read(into: buf) } catch { return nil }
        return buf
    }

    private func setUp() {
        guard let format else { return }
        engine.attach(sfxMixer)
        engine.attach(musicMixer)
        engine.attach(musicNode)
        engine.connect(sfxMixer, to: engine.mainMixerNode, format: nil)
        engine.connect(musicMixer, to: engine.mainMixerNode, format: nil)
        if let mb = musicBuffer { engine.connect(musicNode, to: musicMixer, format: mb.format) }
        for _ in 0 ..< voiceCount {
            let v = AVAudioPlayerNode()
            engine.attach(v)
            engine.connect(v, to: sfxMixer, format: format)
            voices.append(v)
            voiceStart.append(0)
            voiceTag.append("")
        }
        sfxMixer.outputVolume = sfxVolume
        musicMixer.outputVolume = musicVolume
        do {
            try engine.start()
            started = true
        } catch {
            started = false
        }
    }

    /// Starts the loop the first time music is audible (it stays silent at volume 0).
    func startMusic() {
        guard started, musicVolume > 0, let mb = musicBuffer, !musicNode.isPlaying else { return }
        musicNode.scheduleBuffer(mb, at: nil, options: [.loops], completionHandler: nil)
        musicNode.play()
    }

    /// Lowers music while paused or in menus layered over play.
    func setDucked(_ d: Bool) {
        duck = d ? 0.45 : 1
        musicMixer.outputVolume = musicVolume * duck
    }

    /// Plays a sound. `maxConcurrent` limits how many copies of the same sound overlap (A-3);
    /// `minInterval` drops repeats that come too close together.
    func play(_ name: String, volume: Float = 1, maxConcurrent: Int = 4, minInterval: TimeInterval = 0) {
        guard started, sfxVolume > 0, let buf = buffers[name] else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if minInterval > 0, let last = lastPlayed[name], now - last < minInterval { return }
        var same = 0
        for i in voices.indices where voiceTag[i] == name && voices[i].isPlaying && now - voiceStart[i] < Double(buf.frameLength) / buf.format.sampleRate {
            same += 1
        }
        if same >= maxConcurrent { return }
        // Pick an idle voice, else steal the oldest.
        var idx = -1
        var oldest = TimeInterval.infinity
        for i in voices.indices {
            let busy = voices[i].isPlaying && now - voiceStart[i] < 2.0
            if !busy { idx = i; break }
            if voiceStart[i] < oldest { oldest = voiceStart[i]; idx = i }
        }
        guard idx >= 0 else { return }
        let v = voices[idx]
        v.stop()
        v.volume = max(0, min(1, volume))
        v.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        v.play()
        voiceStart[idx] = now
        voiceTag[idx] = name
        lastPlayed[name] = now
    }

    func merge(tier: Int, chain: Int) {
        play(String(format: "sfx_merge_%02d", max(1, min(11, tier))), volume: 0.9, maxConcurrent: 3)
        if chain >= 2 {
            play(String(format: "sfx_chain_%02d", max(1, min(8, chain - 1))), volume: 0.42, maxConcurrent: 2)
        }
    }
}
