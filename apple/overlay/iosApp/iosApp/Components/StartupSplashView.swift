import SwiftUI

/// The TiggzTV mark while the app loads. Short on purpose: no start film.
struct StartupSplashView: View {
    let onFinished: () -> Void

    var body: some View {
        ZStack {
            Color.siloBackground.ignoresSafeArea()
            Image("SiloWordmark")
                .resizable()
                .scaledToFit()
                .frame(width: 240)
        }
        .accessibilityLabel(.shellSplashLoading)
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }
}

extension EnvironmentValues {
    /// True while the startup splash covers the app being built underneath it.
    @Entry var isStartupSplashVisible = false
}
