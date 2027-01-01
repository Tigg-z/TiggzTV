#if os(iOS) || os(tvOS)
import SwiftUI

/// The Live TV tab: the server's guide where the server has one, else the
/// viewer's own M3U playlist.
struct TZLiveTabRoot: View {
    var body: some View {
        if LiveTVFeatureStore.shared.isEnabled {
            #if os(iOS)
            LiveTVGuideView()
            #else
            TZLiveTVView()
            #endif
        } else {
            TZLiveTVView()
        }
    }
}

@MainActor @Observable
final class TZLiveTVModel {
    static let shared = TZLiveTVModel()

    var channels: [TZChannel] = []
    var groups: [String] = []
    var isLoading = false
    var message: String?
    var address = TZAddressStore.address

    func loadIfNeeded() async {
        if channels.isEmpty, !address.isEmpty { await load() }
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        message = nil
        defer { isLoading = false }
        do {
            let found = try await TZPlaylist.load(address)
            channels = found
            var seen = Set<String>()
            groups = found.compactMap { seen.insert($0.group).inserted ? $0.group : nil }
            TZAddressStore.address = address
        } catch {
            message = error.localizedDescription
        }
    }

    func forget() {
        channels = []
        groups = []
        address = ""
        TZAddressStore.address = ""
    }
}

struct TZLiveTVView: View {
    /// A test build can open the first channel by itself.
    var playsFirstChannel = false
    @State private var model = TZLiveTVModel.shared
    @State private var search = ""
    @State private var group = ""
    @State private var playing: TZChannel?

    private var shown: [TZChannel] {
        model.channels.filter {
            (group.isEmpty || $0.group == group) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        Group {
            if model.channels.isEmpty {
                setup
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.siloBackground.ignoresSafeArea())
        .task { await model.loadIfNeeded() }
        .onChange(of: model.channels.count, initial: true) { _, count in
            if playsFirstChannel, count > 0, playing == nil { playing = model.channels.first }
        }
        .fullScreenCover(item: $playing) { channel in
            TZPlayerView(channels: shown.isEmpty ? model.channels : shown, start: channel)
        }
    }

    private var setup: some View {
        VStack(spacing: 18) {
            Image(systemName: "tv").font(.largeTitle)
            Text(verbatim: "Live TV").font(.title2.bold())
            Text(verbatim: "Type the M3U address from your TV provider. It holds your login, so do not share it. TiggzTV has no channels of its own.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            TextField(text: $model.address) { Text(verbatim: "Playlist address (M3U)") }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                #if os(iOS)
                .textFieldStyle(.roundedBorder)
                #endif
            if let message = model.message {
                Text(verbatim: message).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            if model.isLoading {
                ProgressView()
            } else {
                Button { Task { await model.load() } } label: { Text(verbatim: "Save and load channels") }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.address.isEmpty)
            }
        }
        .frame(maxWidth: 600)
        .padding(32)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    TextField(text: $search) { Text(verbatim: "Search \(model.channels.count) channels") }
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textFieldStyle(.roundedBorder)
                        #endif
                    Menu {
                        Button { group = "" } label: { Text(verbatim: "All groups") }
                        ForEach(model.groups, id: \.self) { name in
                            Button { group = name } label: { Text(verbatim: name) }
                        }
                    } label: {
                        Label { Text(verbatim: group.isEmpty ? "All groups" : group) } icon: { Image(systemName: "line.3.horizontal.decrease") }
                    }
                    Button { model.forget() } label: { Image(systemName: "trash") }
                        .accessibilityLabel(Text(verbatim: "Remove this playlist"))
                }
                .padding(.bottom, 8)
                ForEach(shown) { channel in
                    Button { playing = channel } label: { row(channel) }
                        #if os(iOS)
                        .buttonStyle(.plain)
                        #else
                        .buttonStyle(.card)
                        #endif
                }
            }
            .padding()
        }
    }

    private func row(_ channel: TZChannel) -> some View {
        HStack(spacing: 14) {
            AsyncImage(url: channel.logo) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: "tv").foregroundStyle(.secondary)
            }
            .frame(width: 56, height: 40)
            VStack(alignment: .leading) {
                Text(verbatim: channel.name).lineLimit(1)
                Text(verbatim: channel.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .contentShape(Rectangle())
    }
}
#endif
