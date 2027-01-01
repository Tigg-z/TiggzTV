import SwiftUI

/// Debug builds only, for the build server: opens a test playlist without a
/// server, or signs in to a test Jellyfin server and opens a film there.
/// Release builds do not hold this.
struct TZTestHook: ViewModifier {
    #if DEBUG && (os(iOS) || os(tvOS))
    @State private var signedIn = false

    private static let argument = UserDefaults.standard

    /// What happened, in a file the build server reads from the app's folder.
    private static func note(_ text: String) {
        NSLog("TZTest %@", text)
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tz-test.txt")
        let before = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (before + text + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// `tries`: the build server's simulators can take longer than the app waits for an answer.
    private static func signIn(_ server: String, tries: Int = 3) async {
        do {
            _ = try await AuthService.shared.checkServer(url: server)
            try await AuthService.shared.login(username: argument.string(forKey: "tzTestUser") ?? "",
                                               password: argument.string(forKey: "tzTestPassword") ?? "")
            let profiles = try await AuthService.shared.getProfiles()
            guard let first = profiles.first else { return note("failed: no profile") }
            try await AuthService.shared.selectProfile(profileId: first.id)
            await skipProfileOffer()
            note("signed-in")
            await check()
        } catch {
            note("failed: \(error)")
            guard tries > 1 else { return }
            try? await Task.sleep(for: .seconds(20))
            await signIn(server, tries: tries - 1)
        }
    }

    /// The reads behind the film page and the player, so that a wrong answer is named.
    private static func check() async {
        guard let film = argument.string(forKey: "tzTestFilm") else { return }
        do { _ = try await SiloAPI.shared.itemDetail(contentId: film); note("film read") }
        catch { note("film failed: \(error)") }
        do { _ = try await SiloAPI.shared.watchDetail(contentId: film); note("watch read") }
        catch { note("watch failed: \(error)") }
    }

    /// A new Apple TV asks once whether to remember the profile; nobody is there to answer.
    @MainActor
    private static func skipProfileOffer() {
        ProfileLaunchPreferences.shared.behavior = .automatic
    }

    @MainActor
    private static func open(_ what: String) async {
        guard let film = argument.string(forKey: "tzTestFilm"),
              let url = URL(string: "silo://\(what)/\(film)") else { return }
        try? await Task.sleep(for: .seconds(45))
        skipProfileOffer()
        SiloDeepLinkCoordinator.shared.receive(url)
        note(what)
    }
    #endif

    func body(content: Content) -> some View {
        #if DEBUG && (os(iOS) || os(tvOS))
        if let server = Self.argument.string(forKey: "tzTestServer") {
            if signedIn {
                content.task {
                    await Self.open("item")
                    await Self.open("play")
                }
            } else {
                ProgressView().task {
                    await Self.signIn(server)
                    signedIn = true
                }
            }
        } else if let address = Self.argument.string(forKey: "tzTestPlaylist") {
            TZLiveTVView(playsFirstChannel: true)
                .onAppear {
                    TZLiveTVModel.shared.address = address
                    Task { await TZLiveTVModel.shared.load() }
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
