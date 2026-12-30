import Core
import Foundation

/// Brings new looks to an installed app. The Worker serves a theme file; a copy that passes every check is kept
/// on the device and used from then on, online or not. The request carries nothing about the user or their photos.
public enum ThemeUpdates {
    static let maxBytes = 1_000_000

    public enum Outcome: Sendable, Equatable { case updated(Int), unchanged, rejected, unreachable }

    /// Puts the last good copy into use. Call at launch, before any looks are made.
    public static func useSaved(in directory: URL) {
        guard let data = try? Data(contentsOf: file(directory)), let library = checked(data) else { return }
        ThemeLibrary.install(library)
    }

    /// Asks for a newer file. An older one is refused, so to take a change back, publish it again with a higher edition.
    /// Any failure leaves the looks as they are.
    @discardableResult
    public static func refresh(from url: URL, savingTo directory: URL, session: URLSession = .shared) async -> Outcome {
        let host = url.host?.lowercased() ?? ""
        guard url.scheme?.lowercased() == "https" || (url.scheme?.lowercased() == "http" && ["localhost", "127.0.0.1"].contains(host)) else { return .rejected }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "accept")
        // The tag only counts while the copy it describes is still here.
        let saved = file(directory), tag = saved.appendingPathExtension("etag")
        if FileManager.default.fileExists(atPath: saved.path), let etag = try? String(contentsOf: tag, encoding: .utf8) { request.setValue(etag, forHTTPHeaderField: "if-none-match") }
        guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return .unreachable }
        if http.statusCode == 304 { return .unchanged }
        guard http.statusCode == 200 else { return .unreachable }
        guard data.count <= maxBytes, let library = checked(data) else { return .rejected }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: tag)
            try data.write(to: saved, options: .atomic)
            if let etag = http.value(forHTTPHeaderField: "etag") { try? etag.write(to: tag, atomically: true, encoding: .utf8) }
        } catch { /* The looks still work for this launch. */ }
        ThemeLibrary.install(library)
        return .updated(library.themes.count)
    }

    private static func file(_ directory: URL) -> URL { directory.appending(path: "themes-v1.json") }
    private static func checked(_ data: Data) -> ThemeLibrary? {
        guard let library = (try? ThemeLibrary(data: data))?.usable(fontIDs: Set(BundledFonts.registeredIDs)),
              library.edition >= max(ThemeLibrary.bundled.edition, ThemeLibrary.current.edition) else { return nil }
        return library
    }
}
