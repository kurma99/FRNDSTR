import Foundation

enum ServerAddress {
    /// The addresses to try for what someone typed, best first. With a scheme (`http://`, `https://`) it's
    /// exactly that. Without one it's https, then http: servers with a certificate get the secure
    /// connection, and Tailscale/home-network servers without one still work.
    static func candidates(for input: String) -> [URL] {
        guard let (url, hasScheme) = normalize(input) else { return [] }
        guard !hasScheme, var secure = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [url] }
        secure.scheme = "https"
        return [secure.url, url].compactMap { $0 }
    }

    /// The address as typed, forgiving typos; `http` when no scheme was given. Turns input like
    /// `192.168.1.20:8080`, `nas.tail1234.ts.net:8080` or `https://photos.example.com` into a base URL.
    static func parse(_ input: String) -> URL? {
        normalize(input)?.url
    }

    /// Short form for display, e.g. `192.168.1.20:8080`.
    static func displayString(for url: URL) -> String {
        var text = url.host() ?? url.absoluteString
        if let port = url.port { text += ":\(port)" }
        if !url.path().isEmpty, url.path() != "/" { text += url.path() }
        return url.scheme == "https" ? "https://" + text : text
    }

    // MARK: Cleanup

    /// Path parts of links people copy from the dashboard or the API; the server address ends before them.
    private static let serverPages: Set<String> = ["admin", "login", "setup", "api"]

    /// Repairs what people type or paste: spaces, mistyped schemes (`http:/`, `http//`, `htps://`,
    /// `https:\\`), a missing scheme, leading `//`, full-width colons, commas or semicolons for dots and
    /// colons, a dashboard link instead of the address. Returns nil for anything that isn't a web address.
    private static func normalize(_ input: String) -> (url: URL, hasScheme: Bool)? {
        var text = input
            .replacingOccurrences(of: "\\", with: "/")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: ";", with: ":")
        text.removeAll { $0.isWhitespace }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>()"))
        guard !text.isEmpty else { return nil }

        // The scheme, also when mistyped. It needs a ":" or "/" after it, so hosts like
        // "httpbin.org" or "https.example.com" stay hosts.
        var scheme: String?
        if let match = text.firstMatch(of: /^(?i)h+t+p+(s?)(?::\/*|\/+)/) {
            scheme = match.1.isEmpty ? "http" : "https"
            text = String(text[match.range.upperBound...])
        } else if text.firstMatch(of: /^[A-Za-z][A-Za-z0-9+.\-]*:\/\//) != nil {
            return nil   // ftp:// and friends
        }
        // "//host" or "://host" without a scheme (but ":8080" alone has no host).
        if text.hasPrefix(":/") { text.removeFirst() }
        text = String(text.drop { $0 == "/" })

        // Only the server: no query, no fragment, and nothing from a copied dashboard or API link.
        if let end = text.firstIndex(where: { $0 == "?" || $0 == "#" }) { text = String(text[..<end]) }
        var parts = text.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty else { return nil }
        var host = parts.removeFirst()
        if let page = parts.firstIndex(where: { serverPages.contains($0.lowercased()) }) {
            parts = Array(parts[..<page])
        }
        while host.hasSuffix(":") || host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, !host.hasPrefix(":") else { return nil }

        let path = parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
        guard let components = URLComponents(string: "\(scheme ?? "http")://\(host.lowercased())\(path)"),
              components.host?.isEmpty == false,
              let url = components.url
        else { return nil }
        return (url, scheme != nil)
    }
}
