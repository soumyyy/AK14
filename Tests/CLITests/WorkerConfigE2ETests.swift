import Foundation
import Testing
@testable import Render

/// The Worker's style config is what installed apps download. Serving a version they do not support breaks
/// generation for every user ("unsupported style config version"), so the checked-in config must stay loadable.
@Test func workerStyleConfigVersionIsSupportedByTheApp() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "backend/worker/src/style-config.json")
    let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let version = try #require(json["configVersion"] as? Int)
    #expect(StyleConfigClient.supportedConfigVersions.contains(version),
            "Worker serves configVersion \(version); this app build supports \(StyleConfigClient.supportedConfigVersions)")
}

@Test func workerConfigConstitutionsStayInSync() throws {
    let bundled = try #require(StylePackLoader.load().constitution)
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "backend/worker/src/style-config.json")
    let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let packs = try #require(json["stylePacks"] as? [[String: Any]])
    let worker = try #require(packs.first { $0["id"] as? String == StylePackLoader.defaultID }?["constitution"] as? String)
    #expect(bundled == worker)
    #expect(!bundled.contains("Avoid recognizable template fingerprints"))
    #expect(!worker.contains("Avoid recognizable template fingerprints"))
}

/// The app names each model step, and the Worker refuses names it does not know. `edit` was refused for three weeks
/// and nothing said so: the app carries on without a step that fails.
@Test func theWorkerAllowsEveryStepTheAppAsksFor() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let server = try String(contentsOf: root.appending(path: "backend/worker/src/index.js"), encoding: .utf8)
    let list = try #require(server.firstMatch(of: /ALLOWED_SCHEMAS = new Set\(\[([^\]]*)\]\)/)).1
    let allowed = Set(list.matches(of: /"([a-z_]+)"/).map { String($0.1) })
    var asked: Set<String> = []
    for file in try FileManager.default.contentsOfDirectory(at: root.appending(path: "Sources/Director"), includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
        let source = try String(contentsOf: file, encoding: .utf8)
        for match in source.matches(of: /call\("([a-z-]+)"/) { asked.insert(String(match.1)) }
        for match in source.matches(of: /stage: (?:String = )?"([a-z-]+)"/) { asked.insert(String(match.1)) }
        for match in source.matches(of: /schemaName: "([a-z_]+)"/) { asked.insert(String(match.1)) }
        for match in source.matches(of: /let stage = attempt == 0 \? "([a-z-]+)" : "([a-z-]+)"/) { asked.formUnion([String(match.1), String(match.2)]) }
    }
    let names = Set(asked.map { $0.replacingOccurrences(of: "-", with: "_") })
    #expect(names.isSuperset(of: ["triage", "planner", "edit", "strongest"]), "this test no longer finds the steps: \(names.sorted())")
    #expect(names.subtracting(allowed).isEmpty, "the Worker would refuse \(names.subtracting(allowed).sorted())")
}
