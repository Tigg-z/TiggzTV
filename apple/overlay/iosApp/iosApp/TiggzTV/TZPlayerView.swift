#if os(iOS) || os(tvOS)
import AetherEngine
import Combine
import SwiftUI

/// Plays one playlist channel. After a break it asks for the same address
/// again, three times at most.
@MainActor @Observable
final class TZPlayer {
    private(set) var status = "Loading…"
    private(set) var isPlaying = false
    @ObservationIgnored let engine: AetherEngine?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var changes: Set<AnyCancellable> = []
    @ObservationIgnored private var retries = 0

    init() {
        engine = try? AetherEngine()
        guard let engine else {
            status = "The video player could not start."
            return
        }
        Publishers.MergeMany(
            engine.$state.map { _ in () }.eraseToAnyPublisher(),
            engine.$isBuffering.map { _ in () }.eraseToAnyPublisher(),
            engine.$hasFirstFrameReadyForDisplay.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in MainActor.assumeIsolated { self?.update() } }
        .store(in: &changes)
    }

    func open(_ url: URL) {
        self.url = url
        retries = 0
        load()
    }

    private func load() {
        guard let engine, let url else { return }
        task?.cancel()
        isPlaying = false
        status = retries == 0 ? "Loading…" : "Reconnecting…"
        var options = LoadOptions()
        options.isLive = true
        options.autoplay = true
        options.preferredDecodePath = .software
        options.softwarePathHardwareDecode = true
        options.generatesBackgroundScrubPreviews = false
        options.suppressDisplayCriteria = true
        options.probesize = 8 << 20
        options.maxAnalyzeDuration = 3_000_000
        task = Task { [weak self, engine] in
            do {
                try await engine.load(url: url, options: options)
            } catch {
                guard !Task.isCancelled else { return }
                self?.failed()
            }
        }
    }

    private func update() {
        guard let engine else { return }
        switch engine.state {
        case .error, .ended:
            failed()
        case .playing where !engine.isBuffering && engine.hasFirstFrameReadyForDisplay:
            isPlaying = true
            status = ""
            retries = 0
        case .playing, .loading:
            if isPlaying { status = "Buffering…" }
        default:
            break
        }
    }

    private func failed() {
        guard status != "Reconnecting…" else { return }
        guard retries < 3 else {
            status = "This channel does not play. Try another one, or try again later."
            return
        }
        retries += 1
        status = "Reconnecting…"
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.load()
        }
    }

    func togglePause() {
        guard let engine else { return }
        if engine.state == .paused { engine.play() } else { engine.pause() }
    }

    func close() {
        task?.cancel()
        url = nil
        engine?.stop(finalTeardown: true)
    }
}

struct TZPlayerView: View {
    let channels: [TZChannel]
    let start: TZChannel
    @Environment(\.dismiss) private var dismiss
    @State private var player = TZPlayer()
    @State private var current: TZChannel?
    @State private var showsControls = true
    @State private var hides: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let engine = player.engine {
                AetherPlayerSurface(engine: engine).ignoresSafeArea()
            }
            if !player.status.isEmpty {
                Text(verbatim: player.status)
                    .padding()
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
            }
            if showsControls { controls }
        }
        #if os(iOS)
        .contentShape(Rectangle())
        .onTapGesture { if showsControls { showsControls = false } else { reveal() } }
        .gesture(DragGesture(minimumDistance: 60).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) {
                step(value.translation.width < 0 ? 1 : -1)
            }
        })
        .statusBarHidden()
        #else
        .focusable()
        .onMoveCommand { direction in
            if direction == .up || direction == .right { step(1) }
            if direction == .down || direction == .left { step(-1) }
        }
        .onPlayPauseCommand { player.togglePause() }
        .onExitCommand { dismiss() }
        #endif
        .onAppear { show(start) }
        .onDisappear { player.close() }
    }

    private var controls: some View {
        VStack {
            HStack {
                Text(verbatim: current?.name ?? "").font(.headline)
                Spacer()
                #if os(iOS)
                Button { dismiss() } label: { Image(systemName: "xmark").padding(12) }
                    .accessibilityLabel(Text(verbatim: "Close"))
                #endif
            }
            Spacer()
            #if os(iOS)
            HStack(spacing: 44) {
                Button { step(-1) } label: { Image(systemName: "backward.end.fill") }
                Button { player.togglePause() } label: { Image(systemName: "playpause.fill") }
                Button { step(1) } label: { Image(systemName: "forward.end.fill") }
            }
            .font(.title)
            #endif
        }
        .foregroundStyle(.white)
        .shadow(radius: 4)
        .padding()
    }

    private func step(_ by: Int) {
        guard let current, let index = channels.firstIndex(of: current), !channels.isEmpty else { return }
        show(channels[(index + by + channels.count) % channels.count])
    }

    private func show(_ channel: TZChannel) {
        current = channel
        player.open(channel.url)
        reveal()
    }

    private func reveal() {
        showsControls = true
        hides?.cancel()
        hides = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { showsControls = false }
        }
    }
}
#endif
