import Combine
import Foundation

struct Visit: Codable, Identifiable, Equatable {
    let url: URL
    let title: String
    let visitedAt: Date
    var id: String { url.absoluteString }

    init?(url: URL, title: String?, visitedAt: Date = Date()) {
        guard Navigation.isWebURL(url), url.absoluteString.utf8.count <= 8192 else { return nil }
        self.url = url
        let name = (title ?? "").prefix(256).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.title = name.isEmpty ? (url.host ?? url.absoluteString) : name
        self.visitedAt = visitedAt
    }

    func matches(_ query: String) -> Bool {
        title.localizedStandardContains(query) || id.localizedStandardContains(query) ||
            (id.removingPercentEncoding?.localizedStandardContains(query) ?? false)
    }
}

@MainActor
final class BrowsingHistory: ObservableObject {
    static let limit = 500
    private let file: URL?
    @Published private(set) var visits = [Visit]()
    @Published private(set) var storageError: String?

    convenience init() {
        #if SELF_TEST
        self.init(file: nil)
        #else
        let directory = URL.applicationSupportDirectory
            .appendingPathComponent(BrowserProfile.identifier, isDirectory: true)
        self.init(file: directory.appendingPathComponent("history.json"))
        #endif
    }

    init(file: URL?) {
        self.file = file
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let saved = try JSONDecoder().decode([Visit].self, from: Data(contentsOf: file))
            // Treat stored metadata like a new visit, including URL validation.
            var seen = Set<String>()
            for item in saved {
                guard let visit = Visit(url: item.url, title: item.title, visitedAt: item.visitedAt),
                      seen.insert(visit.id).inserted else { continue }
                visits.append(visit)
                if visits.count == Self.limit { break }
            }
        } catch {
            storageError = "无法读取本机的历史记录。"
        }
    }

    func matching(_ input: String) -> [Visit] {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? visits : visits.filter { $0.matches(query) }
    }

    func record(_ url: URL, title: String?) {
        // WebKit can finish a fast revisit before publishing the new title.
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = name.isEmpty ? visits.first { $0.url == url }?.title : name
        guard let visit = Visit(url: url, title: fallback) else { return }
        var updated = visits.filter { $0.id != visit.id }
        updated.insert(visit, at: 0)
        save(Array(updated.prefix(Self.limit)))
    }

    // Late title changes never create a visit or undo a deletion.
    func updateTitle(_ title: String?, for url: URL) {
        guard let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let first = visits.first, first.url == url,
              let visit = Visit(url: url, title: title, visitedAt: first.visitedAt),
              visit.title != first.title else { return }
        var updated = visits
        updated[0] = visit
        save(updated)
    }

    func remove(_ visit: Visit) {
        save(visits.filter { $0.id != visit.id })
    }

    func clear() { save([]) }

    private func save(_ updated: [Visit]) {
        if let file {
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                    withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try JSONEncoder().encode(updated).write(to: file, options: .atomic)
                storageError = nil
            } catch {
                storageError = "无法保存更改，请检查本机存储空间和权限。"
                return
            }
        }
        visits = updated
    }
}
