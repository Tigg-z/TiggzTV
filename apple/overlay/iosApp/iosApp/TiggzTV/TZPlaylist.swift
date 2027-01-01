#if os(iOS) || os(tvOS)
import Foundation
import Security

struct TZChannel: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let group: String
    let logo: URL?
    let url: URL
}

enum TZPlaylistError: LocalizedError {
    case badAddress, refused(Int), empty

    var errorDescription: String? {
        switch self {
        case .badAddress: "That is not a web address. It starts with http:// or https://."
        case .refused(let code): "The playlist server refused the request (code \(code)). Check the address and your subscription."
        case .empty: "The playlist has no live channels."
        }
    }
}

enum TZPlaylist {
    /// Reads an M3U playlist. Films and series of the same playlist are left
    /// out: their addresses hold /movie/ or /series/.
    static func parse(_ text: String) -> [TZChannel] {
        var channels: [TZChannel] = []
        var name = ""
        var group = ""
        var logo: URL?
        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTINF") {
                name = title(of: line)
                group = attribute("group-title", in: line)
                logo = URL(string: attribute("tvg-logo", in: line))
            } else if line.hasPrefix("#EXTGRP:") {
                group = String(line.dropFirst(8))
            } else if !line.isEmpty, !line.hasPrefix("#") {
                if let url = URL(string: line), url.scheme != nil,
                   !url.path.contains("/movie/"), !url.path.contains("/series/") {
                    channels.append(TZChannel(
                        id: channels.count,
                        name: name.isEmpty ? url.lastPathComponent : name,
                        group: group.isEmpty ? "Other" : group,
                        logo: logo,
                        url: url
                    ))
                }
                name = ""
                group = ""
                logo = nil
            }
        }
        return channels
    }

    /// The text after the first comma that is not inside quotes.
    private static func title(of line: String) -> String {
        var quoted = false
        for index in line.indices {
            if line[index] == "\"" { quoted.toggle() }
            if line[index] == ",", !quoted {
                return String(line[line.index(after: index)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    private static func attribute(_ key: String, in line: String) -> String {
        guard let start = line.range(of: key + "=\"") else { return "" }
        let rest = line[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return "" }
        return String(rest[..<end])
    }

    static func load(_ address: String) async throws -> [TZChannel] {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { throw TZPlaylistError.badAddress }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TZPlaylistError.refused(http.statusCode)
        }
        let channels = await Task.detached(priority: .userInitiated) {
            parse(String(decoding: data, as: UTF8.self))
        }.value
        if channels.isEmpty { throw TZPlaylistError.empty }
        return channels
    }
}

/// The playlist address holds the viewer's login, so it goes in the keychain.
/// UserDefaults is only for a build that was signed without a keychain.
enum TZAddressStore {
    private static let account = "tiggz.playlist"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
         kSecAttrService as String: "tech.tiggz.tiggztv"]
    }

    static var address: String {
        get {
            var search = query
            search[kSecReturnData as String] = true
            var found: CFTypeRef?
            if SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let data = found as? Data {
                return String(decoding: data, as: UTF8.self)
            }
            return UserDefaults.standard.string(forKey: account) ?? ""
        }
        set {
            SecItemDelete(query as CFDictionary)
            UserDefaults.standard.removeObject(forKey: account)
            guard !newValue.isEmpty else { return }
            var item = query
            item[kSecValueData as String] = Data(newValue.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(item as CFDictionary, nil) != errSecSuccess {
                UserDefaults.standard.set(newValue, forKey: account)
            }
        }
    }
}
#endif
