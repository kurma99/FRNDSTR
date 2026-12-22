import Foundation
import FrndstrAPI

/// Extra HTTP headers sent with every request, for servers behind a reverse proxy or gateway that wants
/// its own key (e.g. an API key header, or basic auth on a proxy). Like the Cloudflare Access token they
/// are only for whatever sits in front of the Frndstr server; the server itself ignores them.
nonisolated struct CustomHeaders: Equatable, Sendable, Codable {
    struct Header: Equatable, Sendable, Codable, Identifiable {
        var id = UUID()
        var name: String
        var value: String
    }

    private(set) var headers: [Header]

    /// Every header, or nil if there are none or one of them isn't usable (see `problem(name:value:)`).
    init?(_ headers: [Header]) {
        let cleaned = headers.map(Self.cleaned).filter { !($0.name.isEmpty && $0.value.isEmpty) }
        guard !cleaned.isEmpty, cleaned.allSatisfy({ Self.problem(name: $0.name, value: $0.value) == nil }) else { return nil }
        self.headers = cleaned
    }

    /// For requests. A name given twice keeps the last value.
    var fields: [String: String] {
        Dictionary(headers.map { ($0.name, $0.value) }, uniquingKeysWith: { $1 })
    }

    // MARK: Checking

    /// Headers the app sets itself; replacing them would break signing in or the version check.
    private static let reserved: Set<String> = [
        "authorization", "host", "content-type", "content-length", "accept", "connection",
        API.timeZoneHeader.lowercased(), API.clientBuildHeader.lowercased(),
    ]

    /// Characters allowed in a header name (RFC 9110 "token").
    private static let nameCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-.^_`|~")

    /// Why a header can't be used, for showing next to it; nil when it's fine.
    static func problem(name: String, value: String) -> String? {
        let header = cleaned(Header(name: name, value: value))
        if header.name.isEmpty && header.value.isEmpty { return nil }
        if header.name.isEmpty { return String(localized: "Add a name for this header.") }
        if header.name.unicodeScalars.contains(where: { !nameCharacters.contains($0) }) {
            return String(localized: "Header names can only contain letters, digits and - (e.g. X-Api-Key).")
        }
        if reserved.contains(header.name.lowercased()) {
            return String(localized: "Frndstr sets \(header.name) itself.")
        }
        if header.value.isEmpty { return String(localized: "Add a value for \(header.name).") }
        if header.value.contains(where: { $0.isNewline }) { return String(localized: "Values can't span several lines.") }
        return nil
    }

    /// Trims both parts. A whole line pasted into the name ("X-Api-Key: abc123") is split into name and value.
    private static func cleaned(_ header: Header) -> Header {
        var name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = header.value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty, let colon = name.firstIndex(of: ":") {
            value = name[name.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            name = name[..<colon].trimmingCharacters(in: .whitespaces)
        }
        if name.hasSuffix(":") { name.removeLast() }
        return Header(id: header.id, name: name, value: value)
    }

    // MARK: Storage

    /// In the Keychain: values are often secrets.
    private static let account = "customHeaders"

    static func load() -> CustomHeaders? {
        guard let json = Keychain.get(account), let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CustomHeaders.self, from: data)
    }

    static func save(_ headers: CustomHeaders?) {
        let json = headers.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
        Keychain.set(json, for: account)
    }
}
