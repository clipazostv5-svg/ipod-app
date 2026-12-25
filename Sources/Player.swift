import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

@MainActor
final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Repeat: Int { case off, all, one }

    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: UIImage?
    @Published private(set) var shuffle = false
    @Published var repeatMode: Repeat = .off
    @Published private(set) var queue: [Song] = []
    @Published private(set) var index = 0
    @Published private(set) var sleepAt: Date?
    @Published var error: String?

    /// Se llama cuando se ha escuchado al menos la mitad de una canción.
    var onListened: ((Song) -> Void)?

    private var audio: AVAudioPlayer?
    private var original: [Song] = []
    private var sleepTimer: Timer?

    var upcoming: [Song] { index + 1 < queue.count ? Array(queue[(index + 1)...]) : [] }

    var time: Double { audio?.currentTime ?? 0 }
    var duration: Double { audio?.duration ?? 0 }

    override init() {
        super.init()
        setUpRemote()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    }

    func play(_ songs: [Song], at start: Int) {
        guard songs.indices.contains(start) else { return }
        original = songs
        queue = songs
        index = start
        if shuffle { mix() }
        startCurrent(skipBroken: false)
    }

    func toggle() { isPlaying ? pause() : resume() }

    func resume() {
        guard let audio = audio else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        isPlaying = audio.play()
        updateInfo()
    }

    func pause() {
        audio?.pause()
        isPlaying = false
        updateInfo()
    }

    func next() { advance(automatic: false) }

    func previous() {
        if time > 3 || index == 0 { seek(0); return }
        index -= 1
        startCurrent(skipBroken: false)
    }

    func seek(_ seconds: Double) {
        guard let audio = audio else { return }
        // Sin parar antes, en algunos iPhone cambia el tiempo pero el sonido sigue por donde iba.
        let target = max(0, min(seconds, duration - 0.3))
        let sounding = audio.isPlaying
        if sounding { audio.stop() }
        audio.currentTime = target
        if sounding {
            audio.prepareToPlay()
            isPlaying = audio.play()
        }
        updateInfo()
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let song = current else { return }
        if shuffle {
            mix()
        } else {
            queue = original
            index = queue.firstIndex { $0.id == song.id } ?? 0
        }
    }

    /// Quita de la cola una canción que se va a borrar.
    func forget(_ song: Song) {
        original.removeAll { $0.id == song.id }
        guard let i = queue.firstIndex(where: { $0.id == song.id }) else { return }
        queue.remove(at: i)
        if i < index { index -= 1; return }
        guard current?.id == song.id else { return }
        if queue.isEmpty { stop(); return }
        index = min(index, queue.count - 1)
        startCurrent(skipBroken: true)
    }

    // MARK: Cola

    func playNext(_ song: Song) {
        guard current != nil else { play([song], at: 0); return }
        queue.insert(song, at: index + 1)
        original.append(song)
    }

    func enqueue(_ song: Song) {
        guard current != nil else { play([song], at: 0); return }
        queue.append(song)
        original.append(song)
    }

    func moveUpcoming(from: IndexSet, to: Int) {
        var list = upcoming
        list.move(fromOffsets: from, toOffset: to)
        queue = Array(queue[...index]) + list
    }

    func removeUpcoming(_ offsets: IndexSet) {
        var list = upcoming
        list.remove(atOffsets: offsets)
        queue = Array(queue[...index]) + list
    }

    func playUpcoming(_ offset: Int) {
        guard queue.indices.contains(index + 1 + offset) else { return }
        index += 1 + offset
        startCurrent(skipBroken: false)
    }

    // MARK: Dormir

    func sleep(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepAt = nil
        guard let minutes = minutes else { return }
        let date = Date().addingTimeInterval(Double(minutes) * 60)
        sleepAt = date
        sleepTimer = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.pause()
                self?.sleepAt = nil
            }
        }
    }

    private func countIfListened(finished: Bool) {
        guard let song = current, finished || (duration > 0 && time / duration >= 0.5) else { return }
        onListened?(song)
    }

    private func mix() {
        let song = queue[index]
        var rest = queue
        rest.remove(at: index)
        queue = [song] + rest.shuffled()
        index = 0
    }

    private func advance(automatic: Bool) {
        guard !queue.isEmpty else { return }
        if automatic { countIfListened(finished: true) }
        if automatic && repeatMode == .one { startCurrent(skipBroken: false, counted: true); return }
        if index + 1 < queue.count {
            index += 1
        } else if repeatMode == .all {
            index = 0
        } else {
            pause()
            seek(0)
            return
        }
        startCurrent(skipBroken: automatic, counted: automatic)
    }

    private func startCurrent(skipBroken: Bool, counted: Bool = false) {
        if !counted { countIfListened(finished: false) }
        var tries = skipBroken ? queue.count : 1
        while tries > 0 {
            tries -= 1
            let song = queue[index]
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default)
                try session.setActive(true)
                let new = try AVAudioPlayer(contentsOf: song.url)
                new.delegate = self
                audio?.stop()
                audio = new
                current = song
                isPlaying = new.play()
                artwork = nil
                updateInfo()
                Task {
                    let image = await Artwork.load(song)
                    if current?.id == song.id { artwork = image; updateInfo() }
                }
                return
            } catch {
                audio?.stop()
                isPlaying = false
                self.error = "No se puede reproducir «\(song.title)»."
                if tries > 0 { index = (index + 1) % queue.count }
            }
        }
        stop()
    }

    /// Quita la canción y la cola: ya no queda nada sonando.
    func close() {
        countIfListened(finished: false)
        sleep(minutes: nil)
        stop()
    }

    private func stop() {
        audio?.stop()
        audio = nil
        queue = []
        original = []
        index = 0
        current = nil
        artwork = nil
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: Pantalla bloqueada y auriculares

    private func setUpRemote() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in if let self = self { action(self) } }
                return .success
            }
        }
        on(c.playCommand) { $0.resume() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.next() }
        on(c.previousTrackCommand) { $0.previous() }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(position) }
            return .success
        }
    }

    private func updateInfo() {
        guard let song = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let image = artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    @objc nonisolated private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        Task { @MainActor in
            if type == .began { self.pause() } else if options.contains(.shouldResume) { self.resume() }
        }
    }

    @objc nonisolated private func routeChanged(_ note: Notification) {
        // Al desenchufar los auriculares, pausa en vez de sonar por el altavoz.
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        Task { @MainActor in self.pause() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.advance(automatic: true) }
    }
}
