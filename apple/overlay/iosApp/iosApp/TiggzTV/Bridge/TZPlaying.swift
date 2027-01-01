import Foundation

private let tzFeatures = ["playback_plan_v3", "neutral_playback_v3_contract_v1", "header_authenticated_media_v1"]
private let tzSubtitleMime = ["ass": "text/x-ssa", "srt": "application/x-subrip", "vtt": "text/vtt"]
private let tzMime = ["mp4": "video/mp4", "mkv": "video/x-matroska", "webm": "video/webm", "ts": "video/mp2t",
                      "avi": "video/x-msvideo", "mov": "video/quicktime"]

private struct TZRung { let label: String; let name: String; let height: Int; let kbps: Int }
private let tzRungs = [
    TZRung(label: "2160p-high", name: "4K High", height: 2160, kbps: 40_000), TZRung(label: "2160p-medium", name: "4K Medium", height: 2160, kbps: 25_000),
    TZRung(label: "2160p-low", name: "4K Low", height: 2160, kbps: 15_000), TZRung(label: "1080p-high", name: "1080p High", height: 1080, kbps: 10_000),
    TZRung(label: "1080p-medium", name: "1080p Medium", height: 1080, kbps: 6_000), TZRung(label: "1080p-low", name: "1080p Low", height: 1080, kbps: 3_000),
    TZRung(label: "720p-high", name: "720p High", height: 720, kbps: 4_000), TZRung(label: "720p-medium", name: "720p Medium", height: 720, kbps: 2_000),
    TZRung(label: "480p", name: "480p", height: 480, kbps: 1_500), TZRung(label: "480p-low", name: "480p Low", height: 480, kbps: 800),
    TZRung(label: "360p", name: "360p", height: 360, kbps: 300),
]

/// The Apple app accepts a playback session only when its name is a lower-case UUID.
private func tzNewId() -> String { UUID().uuidString.lowercased() }

/// Silo's playback plans for a file on another server. The device plays the file
/// as it is when it can; if not, the other server converts it. A plan that failed
/// is never offered again: the next one asks the server for more.
final class TZPlaying {
    /// Each step asks more of the server than the one before.
    private enum Step: Int, CaseIterable { case file, copy, convert }

    private final class Session {
        let id = tzNewId()
        let file: TZVersion
        let reports: Bool
        /// What the device can do, from the start; a replan sends it again.
        var ask: TZObject
        var stream = tzNewId()
        var converted = false
        var audio = 0
        var seconds = 0.0
        var begun = false
        var step = Step.file
        var sequence = 0
        init(_ file: TZVersion, _ reports: Bool, _ ask: TZObject) { self.file = file; self.reports = reports; self.ask = ask }
    }

    private let server: TZMediaServer
    private let wire: TZSiloWire
    var version: (Int) throws -> TZVersion = { _ in throw TZProblem.missing }
    private let lock = NSRecursiveLock()
    private var sessions: [String: Session] = [:]
    private var order: [String] = []

    init(_ server: TZMediaServer, _ wire: TZSiloWire) { self.server = server; self.wire = wire }

    func capabilities() -> TZObject {
        var digest: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in server.base.utf8 { digest = (digest ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return tzMade(["installation_id": "bridge-" + String(digest, radix: 16), "revision": "bridge", "state": "available", "allowed": true, "protocol_versions": [3],
                     "features": tzFeatures + ["sequenced_progress_v1"], "bandwidth_probe_automatic": false])
    }

    private func session(_ id: String) throws -> Session {
        guard let found = sessions[id] else { throw TZProblem(404, "playback_session_not_found", "This playback has ended.") }
        return found
    }

    func start(_ body: TZObject) throws -> TZObject {
        guard let number = body.int("file_id") else { throw TZProblem(422, "validation_failed", "No file was named.") }
        let file = try version(number)
        lock.lock(); defer { lock.unlock() }
        let session = Session(file, body.text("progress_persistence") != "client", body)
        session.audio = body.int("audio_track_index") ?? max(file.audio.firstIndex { $0.isDefault } ?? 0, 0)
        session.seconds = body.number("start_position") ?? 0
        while order.count >= 8 { sessions[order.removeFirst()] = nil }
        sessions[session.id] = session
        order.append(session.id)
        return try decide(session, body.int("subtitle_track_index"), [])
    }

    func replan(_ id: String, _ body: TZObject) throws -> TZObject {
        lock.lock(); defer { lock.unlock() }
        let session = try self.session(id)
        let tracks = body.obj("selected_tracks")
        if let audio = tracks?.obj("audio")?.int("index") { session.audio = audio }
        session.seconds = body.number("position_seconds") ?? session.seconds
        // A replan leaves out what the start said about the file, and those facts stay.
        session.ask.merge(body) { _, new in new }
        let operation = body.text("operation")
        let failed = operation == "failure_recovery" || operation == "seek_failure_recovery" || (operation == nil && body.obj("failure") != nil)
        if operation == "quality_change" { session.step = .file }
        let attempted = failed ? Set(body.texts("attempted_plan_keys") + [body.text("plan_attempt_key")].compactMap { $0 }) : []
        return try decide(session, tracks?.obj("subtitle")?.int("index"), attempted)
    }

    private func decide(_ session: Session, _ subtitle: Int?, _ attempted: Set<String>) throws -> TZObject {
        let file = session.file
        let ask = session.ask
        let chosen = subtitle.flatMap { file.subtitles.indices.contains($0) ? $0 : nil }
        let unaddressed = chosen.flatMap { server.subtitleUrl(file, file.subtitles[$0]) == nil ? $0 : nil }
        let inFile = unaddressed.map { readsInFile(file, file.subtitles[$0], ask) } ?? false
        let rung = tzRungs.first { $0.label == ask.text("quality_preference") }
        let cap = [rung?.kbps, ask.int("bandwidth_cap_kbps")].compactMap { $0 }.min()
        let height = rung?.height
        let fits = (cap.map { file.kbps >= 1 && file.kbps <= $0 } ?? true) && (height.map { file.height <= $0 } ?? true)

        for step in Step.allCases where step.rawValue >= session.step.rawValue {
            // The player can take a subtitle out of the file itself; out of a stream the server makes it cannot.
            let burnIn = step == .file && inFile ? nil : unaddressed
            if step == .file && (!server.servesFiles || burnIn != nil || !fits || !playsAsIs(file, ask, session.audio)) { continue }
            let copy = step == .copy
            if copy && (burnIn != nil || !fits || !decodes(file, ask)) { continue }
            let key = "bridge:\(file.key):\(step.rawValue):\(session.audio):\(burnIn.map(String.init) ?? "-"):\(cap ?? 0):\(height ?? 0)"
            if attempted.contains(key) { continue }
            if !attempted.isEmpty { session.step = step }
            return try plan(session, step, chosen, burnIn, cap, height, key)
        }
        stopStream(session)
        return tzMade([
            "protocol_version": 3, "server_features": tzFeatures, "outcome": "adaptation_unavailable", "session_id": session.id,
            "terminal": tzMade(["reason": "no_playable_route", "message": "This device cannot play this file, and the server could not convert it.",
                              "retryable": false]),
        ])
    }

    private func plan(_ session: Session, _ step: Step, _ chosen: Int?, _ burnIn: Int?, _ cap: Int?, _ height: Int?, _ key: String) throws -> TZObject {
        let file = session.file
        let direct = step == .file
        let before = session.converted ? session.stream : nil
        var hls: TZStream?
        if !direct {
            let next = tzNewId()
            let route = session.ask.obj("client_playback_context")?.obj("deliveries")?.obj("hls") ?? [:]
            let able = session.ask.obj("client_capabilities") ?? [:]
            var video = route.texts("video_codecs")
            if video.isEmpty { video = able.texts("codecs_video") }
            var audio = route.texts("audio_decode_codecs")
            if audio.isEmpty { audio = able.texts("codecs_audio") }
            hls = try server.hls(TZStreamAsk(
                version: file, start: session.seconds, audio: session.audio, burnIn: burnIn, maxKbps: cap, maxHeight: height,
                copyVideo: step == .copy, videoCodecs: video.map(tzVideoCodec), audioCodecs: audio.map { tzTrackCodec($0) }, session: next))
            session.stream = next
        }
        if let before { endStream(before) }
        session.converted = !direct
        let copies = direct || hls?.copiesVideo == true
        let audio = file.audio[tzAt: session.audio]
        let ladder = tzRungs.filter { $0.height <= file.height + 80 && (file.kbps == 0 || $0.kbps < file.kbps) }
        let number = String(wire.fileNumber(file))
        let url = hls?.url ?? server.fileUrl(file)
        let original: TZObject = tzMade(["label": "original", "height": file.height, "bitrate_kbps": file.kbps, "preserves_source": true])
        return tzMade([
            "protocol_version": 3,
            "server_features": tzFeatures,
            "outcome": "playable",
            "session_id": session.id,
            "playback_plan": tzMade([
                "protocol_version": 3,
                "plan_id": "plan:" + tzNewId(),
                "plan_attempt_key": key,
                "session_id": session.id,
                "delivery": direct ? "original_http" : copies ? "server_remux_hls" : "server_transcode_hls",
                "stream": tzMade([
                    "url": url, "protocol": direct ? "http_progressive" : "hls", "container": direct ? file.container : "hls",
                    "mime_type": direct ? tzMime[file.container] : "application/vnd.apple.mpegurl",
                    "headers": TZObject(), "header_refresh": "session",
                ]),
                "timeline": tzMade([
                    "source_start_seconds": session.seconds, "stream_origin_seconds": 0.0, "player_start_seconds": session.seconds,
                    "timeline_offset_seconds": 0.0, "can_seek_anywhere": true, "seek_restoration": "player_position",
                ]),
                "selected_tracks": tzMade([
                    "audio": audio == nil ? nil : tzMade(["id": track(file, "audio", session.audio), "index": session.audio]),
                    "subtitle": chosen.map { tzMade(["id": track(file, "subtitle", $0), "index": $0]) },
                ]),
                "effective_recipe": tzMade([
                    "video_codec": copies ? file.video : "h264", "audio_codec": direct ? audio?.codec : "aac",
                    "width": file.width, "height": min(file.height, height ?? file.height), "frame_rate": file.fps,
                    "bitrate_kbps": copies ? file.kbps : cap ?? file.kbps, "dynamic_range": copies ? file.range : "sdr",
                    "audio_channels": audio?.channels, "audio_layout": audio?.layout,
                ]),
                "claims": tzMade([
                    "video": tzMade([
                        "hdr10": copies && (file.range == "hdr10" || file.range == "hdr10_plus"),
                        "hdr10_plus": copies && file.range == "hdr10_plus",
                        "hlg": copies && file.range == "hlg", "dolby_vision": copies && file.range == "dolby_vision",
                    ]),
                    "audio": tzMade(["codec": direct ? audio?.codec : "aac", "passthrough": false, "atmos_preserved": false]),
                    "subtitles": tzMade(["ass_styling_preserved": false, "bitmap_overlay": false, "bitmap_sidecar": false]),
                ]),
                "subtitle": subtitles(file, chosen, burnIn, session.ask, direct),
                "transformations": [Any](), "applied_quirks": [Any](), "runtime_corrections": [Any](),
                "degradation_warnings": [Any](), "subtitle_fidelity_policy": "allow_simplified_rendering",
                "available_qualities": [original] + ladder.map {
                    tzMade(["label": $0.label, "display_name": $0.name, "height": $0.height, "bitrate_kbps": $0.kbps, "preserves_source": false])
                },
                "decision_reason": direct ? "validated_original_playback" : copies ? "container_not_supported" : "converted_by_server",
                "requested_media_file_id": number,
                "effective_media_file_id": number,
                "source": tzMade([
                    "media_file_id": number, "duration_seconds": file.seconds, "container": file.container, "video_codec": file.video,
                    "width": file.width, "height": file.height, "bitrate_kbps": file.kbps, "dynamic_range": file.range,
                    "dolby_vision_profile": file.dolbyProfile, "audio_codec": audio?.codec,
                    "hdr10_plus": file.range == "hdr10_plus", "dv_enhancement_layer": "none",
                ]),
            ]),
        ])
    }

    private func track(_ file: TZVersion, _ kind: String, _ index: Int) -> String { "file:\(wire.fileNumber(file)):\(kind):\(index)" }

    /// The formats the device said it reads out of a file it plays as it is.
    private func readsInFile(_ file: TZVersion, _ track: TZTrack, _ ask: TZObject) -> Bool {
        if track.external || track.stream < 0 { return false }
        let able = ask.obj("client_playback_context")?.obj("deliveries")?.obj("original_http")?.obj("subtitles")?.list("native_embedded") ?? []
        return able.contains { row in
            row.text("container").map { tzContainer($0, nil) } == file.container && row.texts("codecs").contains { tzTrackCodec($0) == track.codec }
        }
    }

    private func subtitles(_ file: TZVersion, _ chosen: Int?, _ burnIn: Int?, _ ask: TZObject, _ direct: Bool) -> TZObject {
        let address = chosen.flatMap { server.subtitleUrl(file, file.subtitles[$0]) }
        let format = chosen.map { server.subtitleFormat(file.subtitles[$0]) }
        let embedded = address == nil && burnIn == nil ? chosen.map { file.subtitles[$0] } : nil
        return tzMade([
            "mode": burnIn != nil ? "burn_in" : chosen != nil ? "render" : "off",
            "track_id": chosen.map { track(file, "subtitle", $0) },
            "artifact": address.map {
                tzMade(["url": $0, "mime_type": format.flatMap { tzSubtitleMime[$0] }, "format": format, "timing_origin_seconds": 0.0])
            },
            "embedded": embedded.map { tzMade(["stream_index": $0.stream, "container_track_id": String($0.stream + 1)]) },
            "inventory": file.subtitles.enumerated().map { i, s -> TZObject in
                let url = server.subtitleUrl(file, s)
                let native = direct && url == nil && readsInFile(file, s, ask)
                return tzMade([
                    "track_id": track(file, "subtitle", i), "combined_index": i, "source": s.external ? "external" : "embedded",
                    "codec": s.codec, "language": s.language, "label": s.title, "forced": s.forced, "default": s.isDefault,
                    "hearing_impaired": s.hearingImpaired, "delivery": url == nil ? "burn_in_only" : "sidecar", "url": url,
                    // Files count their tracks from one and probes count streams from zero.
                    "stream_index": native ? s.stream : nil, "container_track_id": native ? String(s.stream + 1) : nil,
                    "native_selectable": native ? true : nil,
                ])
            },
        ])
    }

    // MARK: What the device said it can play

    private func playsAsIs(_ file: TZVersion, _ ask: TZObject, _ audio: Int) -> Bool {
        let route = ask.obj("client_playback_context")?.obj("deliveries")?.obj("original_http")
        let able = ask.obj("client_capabilities") ?? [:]
        if let route, (route["enabled"] != nil && !route.flag("enabled")) || (route["supported_on_device"] != nil && !route.flag("supported_on_device")) {
            return false
        }
        var containers = route?.texts("containers") ?? []
        if containers.isEmpty { containers = able.texts("containers") }
        if !containers.isEmpty && !containers.map({ tzContainer($0, nil) }).contains(file.container) { return false }
        guard let sound = file.audio[tzAt: audio]?.codec else { return decodes(file, ask) }
        var sounds = (route?.texts("audio_decode_codecs") ?? []) + (route?.texts("audio_passthrough_codecs") ?? [])
        if sounds.isEmpty { sounds = able.texts("codecs_audio") }
        sounds = sounds.map { tzTrackCodec($0) }
        let heard = sounds.isEmpty || sounds.contains(sound) || (sound.hasPrefix("pcm") && sounds.contains { $0.hasPrefix("pcm") })
        return heard && decodes(file, ask)
    }

    private func decodes(_ file: TZVersion, _ ask: TZObject) -> Bool {
        let able = ask.obj("client_capabilities") ?? [:]
        guard let codec = file.video else { return true }
        let codecs = able.texts("codecs_video").map(tzVideoCodec)
        if !codecs.isEmpty && !codecs.contains(codec) { return false }
        // Ordinary HDR on an SDR screen is mapped by the player; Dolby Vision without a base layer shows wrong colours.
        if file.range == "dolby_vision" && !file.hasBaseLayer {
            let profiles = able.obj("hdr_details")?.texts("dolby_vision_profiles") ?? []
            if !profiles.contains(String(file.dolbyProfile ?? 5)) { return false }
        }
        let decoders = able.list("video_decode").filter { $0.text("codec").map(tzVideoCodec) == codec }
        return decoders.isEmpty || decoders.contains { d in
            let depths = d.texts("bit_depths").compactMap { Int($0) }
            let widest = d.int("max_width").flatMap { $0 > 0 ? $0 : nil } ?? Int.max
            return (file.bitDepth.map { depths.isEmpty || depths.contains($0) } ?? true) && file.width <= max(widest, d.int("max_height") ?? 0)
        }
    }

    // MARK: Telling the server where the viewer is

    func progress(_ id: String, _ body: TZObject) throws -> TZObject {
        lock.lock(); defer { lock.unlock() }
        let session = try self.session(id)
        let sequence = body.long("sequence") ?? 0
        let seconds = body.number("position") ?? session.seconds
        let paused = body.flag("is_paused")
        if sequence >= session.sequence {
            session.sequence = sequence
            session.seconds = seconds
            try tell(session, session.begun ? .progress : .start, paused)
            session.begun = true
        }
        return tzMade(["outcome": "applied", "accepted": tzMade(["sequence": sequence, "position": seconds, "is_paused": paused])])
    }

    func stop(_ id: String, _ body: TZObject) throws -> TZObject {
        lock.lock(); defer { lock.unlock() }
        if let session = sessions.removeValue(forKey: id) {
            order.removeAll { $0 == id }
            if let seconds = body.number("position") { session.seconds = seconds }
            // A film that never began has no place to keep; only its conversion must end.
            if session.begun || session.converted { try tell(session, .stop, true) }
        }
        return tzMade(["outcome": "stopped", "stop_id": body.text("stop_id")])
    }

    private func tell(_ session: Session, _ event: TZPlayEvent, _ paused: Bool) throws {
        if !session.reports && !(event == .stop && session.converted) { return }
        try server.report(event, session.file, session.stream, session.seconds, paused, session.converted, session.audio)
    }

    private func stopStream(_ session: Session) {
        if session.converted { endStream(session.stream) }
        session.converted = false
    }

    private func endStream(_ stream: String) {
        let server = server
        DispatchQueue.global().async { try? server.endConversion(stream) }
    }
}
