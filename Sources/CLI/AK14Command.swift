import Core
import Foundation
import Session

@main
struct AK14Command {
    static func main() async {
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        do {
            switch try Arguments.parse(Array(CommandLine.arguments.dropFirst()), cwd: cwd) {
            case .help:
                print(Arguments.usage)
            case .run(var options):
                if !options.noLLM && !options.assumeYes {
                    options.consent = askConsent()
                }
                let store = try await RunPipeline.live(options: options).run(options)
                print(store.url("report.html").path)
            case .rerender(let dir, let source, let seed, let recompose):
                try RerenderCommand.rerender(runDirectory: dir, source: source, seed: seed, recompose: recompose)
                try ReportCommand.rebuild(runDirectory: dir)
                print(dir.appending(path: "report.html").path)
            case .followup(let dir, let posted, let days, let platform, let reused, let linkSeen):
                try Followup.record(runDirectory: dir, posted: posted, postedDaysAfterHandoff: days, platform: platform,
                                    reusedAnotherEvent: reused, linkSeen: linkSeen)
                print("follow-up recorded")
            case .studySummary(let runs, let out):
                let summary = StudySummary.compute(runsDirectory: runs)
                let dir = out ?? runs
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try JSONCoding.encoder.encode(summary).write(to: dir.appending(path: "study-summary.json"))
                try Data(summary.markdown().utf8).write(to: dir.appending(path: "study-summary.md"))
                print(summary.markdown())
            case .delete(let dir, let cache):
                let removed = try RunDeletion.delete(runDirectory: dir, cacheDirectory: cache)
                print("deleted run\(cache == nil ? "" : " and \(removed) cache files")")
            case .deleteStudyCode(let code, let runs, let cache):
                let (count, removed) = try RunDeletion.delete(studyCode: code, runsDirectory: runs, cacheDirectory: cache)
                print("deleted \(count) runs for \(code)\(cache == nil ? "" : " and \(removed) cache files")")
                print("Also delete: the participant's intake photo folder, any folders you exported slides to, and Studio's remembered source folder (Runs > Source folder… is per run).")
            case .versions:
                for (k, v) in Versions.all.sorted(by: { $0.key < $1.key }) { print("\(k)\t\(v)") }
            case .themesCheck(let file):
                let library = try ThemeLibrary(data: Data(contentsOf: file))
                let problems = library.skipped.map { "\($0): cannot be read" } + library.problems(fontIDs: Set(BundledFonts.registeredIDs))
                guard ThemeLibrary.supportedVersions.contains(library.version), problems.isEmpty else {
                    fail((["\(file.lastPathComponent) is not fit to publish (format \(library.version))"] + problems).joined(separator: "\n  "))
                }
                print("edition \(library.edition): \(library.themes.count) themes, \(library.retired.count) retired: ready to publish")
            case .styles(let options):
                print(try await StylesCommand.run(options).path)
            case .tasteReview(let dirs, let source, let out, let cache):
                print(try TasteCommand.review(runDirectories: dirs, source: source, out: out, cache: cache))
            case .tasteVerdict(let dir, let run, let option, let stage, let rating, let tags, let note, let rater):
                try TasteCommand.verdict(directory: dir, run: run, option: option, stage: stage, rating: rating,
                                         tags: tags, note: note, rater: rater)
                print("verdict recorded")
            case .tasteSummary(let dir, let rater):
                print(try TasteCommand.summary(directory: dir, rater: rater))
            case .tastePage(let dir, let rater):
                print(try TasteCommand.page(directory: dir, rater: rater).path)
            case .tasteContract(let dir):
                let report = try TasteCommand.contract(directory: dir)
                print(report.markdown)
            case .tasteImport(let dir, let file):
                print("imported \(try TasteCommand.importVerdicts(directory: dir, file: file)) ratings")
            case .tasteAB(let a, let b, let out, let rater):
                print(try TasteCommand.ab(a, b, out: out, rater: rater).path)
            case .evalPairs(let dirs, let out, let seed):
                try EvalCommand.pairs(runDirectories: dirs, out: out, seed: seed)
                print(out.appending(path: "evalset.json").path)
            case .evalCompare(let dirs, let source, let out, let seed):
                try EvalCommand.compare(runDirectories: dirs, source: source, out: out, seed: seed)
                print(out.appending(path: "evalset.json").path)
            case .evalRate(let dir, let rater):
                try EvalCommand.rate(evalDirectory: dir, rater: rater)
                print(dir.appending(path: "rate.html").path)
            case .evalLabel(let dir, let rater):
                try EvalCommand.label(evalDirectory: dir, rater: rater)
                print(dir.appending(path: "label.html").path)
            case .evalImport(let dir, let labels):
                try EvalCommand.importLabels(evalDirectory: dir, file: labels)
                print("labels imported")
            case .evalScore(let dir, let stage): print(try EvalCommand.score(evalDirectory: dir, stage: stage))
            case .report(let dir):
                try ReportCommand.rebuild(runDirectory: dir)
                print(dir.appending(path: "report.html").path)
            }
        } catch let error as ArgumentError {
            fail("\(error)\n\(Arguments.usage)")
        } catch {
            fail("\(error)")
        }
    }

    /// Shows the provider disclosure and asks before any thumbnail is sent. Non-interactive runs need --yes.
    static func askConsent() -> Bool {
        FileHandle.standardError.write(Data((Disclosure.text + "\n").utf8))
        guard isatty(STDIN_FILENO) != 0 else {
            FileHandle.standardError.write(Data("Not a terminal: pass --yes to consent. Continuing without the model.\n".utf8))
            return false
        }
        FileHandle.standardError.write(Data("Send thumbnails to the model? [y/N] ".utf8))
        let answer = readLine()?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        return answer == "y" || answer == "yes"
    }

    static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("error: \(message)\n".utf8))
        exit(1)
    }
}

import Analysis
import Director
import Render

enum Versions {
    static var all: [String: String] {
        var v = ["analyzer": VisionAnalyzer.version, "thumbnailer": Thumbnailer.version, "report": ReportBuilder.version,
                 "manifestSchema": "\(RunManifest.currentSchemaVersion)", "reduction": ReductionConfig().version,
                 "pricing": Pricing.version, "model": ResponsesClient(transport: OpenAITransport(apiKey: "")).model,
                 "resolver": ResolvedCarousel.resolverVersion, "composer": ComposerEngine.version, "renderer": CarouselRenderer.version,
                 "disclosure": Disclosure.version, "styles": StyleLibrary.version]
        for name in ["triage.system", "planner.system", "repair.system", "mutation.system"] {
            v["prompt:\(name)"] = (try? Prompts.load(name).version) ?? "missing"
        }
        if let pack = try? StylePackLoader.load() { v["stylePack"] = "\(pack.id)@\(pack.version)" }
        return v
    }
}
