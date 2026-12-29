import Foundation

enum Navigation {
    static func destination(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil {
            return checked(text)
        }
        if text.hasPrefix("//") { return checked("https:" + text) }

        let hostPort = String(text.prefix { !"/?#".contains($0) })
        let host = hostPort.split(separator: ":", omittingEmptySubsequences: false).first ?? ""
        let local = host.lowercased() == "localhost" || host == "127.0.0.1" || hostPort.hasPrefix("[::1]")
        if !hostPort.contains(where: { $0.isWhitespace }),
           (host.contains(".") || local || hostPort.hasPrefix("[")), !hostPort.contains("@") {
            return checked((local ? "http://" : "https://") + text)
        }
        // Never execute a pasted script, open other apps, or send a non-web URL to search.
        guard text.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) == nil,
              !text.hasPrefix("/") else { return nil }
        var parts = URLComponents(string: "https://www.bing.com/search")
        parts?.queryItems = [URLQueryItem(name: "q", value: text)]
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    private static func checked(_ input: String) -> URL? {
        guard let url = URL(string: input), isWebURL(url) else { return nil }
        return url
    }

    static func isWebURL(_ url: URL) -> Bool {
        ["https", "http"].contains(url.scheme?.lowercased()) && url.host?.isEmpty == false &&
            url.user == nil && url.password == nil
    }
}
