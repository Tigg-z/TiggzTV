import SwiftUI

/// Debug builds only: the build server opens a test playlist without a Silo
/// server, to check that Live TV plays. Release builds do not hold this.
struct TZTestHook: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG && (os(iOS) || os(tvOS))
        if let address = UserDefaults.standard.string(forKey: "tzTestPlaylist") {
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
