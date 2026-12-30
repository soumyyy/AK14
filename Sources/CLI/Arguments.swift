import Core
import Foundation

struct RunOptions: Equatable, Sendable {
    var folder: URL
    var recursive: Bool = false
    /// nil = infer from photos.
    var aspect: CarouselAspect? = nil
    var runsDirectory: URL
    var cacheDirectory: URL
    /// Requested slide count (5...20); nil lets the planner recommend.
    var slides: Int? = nil
    var noLLM: Bool = false
    var studyCode: String? = nil
    /// Provider disclosure acknowledged (via prompt or --yes). Without it, no thumbnails leave the machine.
    var consent: Bool = false
    /// --yes given: skip the interactive consent prompt.
    var assumeYes: Bool = false
    var event: Int? = nil
    var allEvents: Bool = false
    var story: String? = nil
    var exact: Bool = false
    var keepOrder: Bool = false
    var judge: Bool? = nil
}

enum Command: Equatable {
    case run(RunOptions)
    case report(runDirectory: URL)
    case rerender(runDirectory: URL, source: URL, seed: UInt64?, recompose: Bool)
    case styles(StylesOptions)
    case themesCheck(file: URL)
    case tasteReview(runDirectories: [URL], source: URL, out: URL, cache: URL)
    case tasteVerdict(directory: URL, run: String, option: String, stage: String, rating: String, tags: [String], note: String?, rater: String)
    case tasteSummary(directory: URL, rater: String?)
    case tastePage(directory: URL, rater: String)
    case tasteImport(directory: URL, file: URL)
    case tasteAB(a: URL, b: URL, out: URL, rater: String)
    case tasteContract(directory: URL)
    case followup(runDirectory: URL, posted: Bool, postedDays: Int?, platform: String?, reused: Bool?, linkSeen: Bool?)
    case studySummary(runsDirectory: URL, out: URL?)
    case delete(runDirectory: URL, cache: URL?)
    case deleteStudyCode(code: String, runsDirectory: URL, cache: URL?)
    case evalPairs(runDirectories: [URL], out: URL, seed: UInt64)
    case evalCompare(runDirectories: [URL], source: URL, out: URL, seed: UInt64)
    case evalRate(directory: URL, rater: String)
    case evalLabel(directory: URL, rater: String)
    case evalImport(directory: URL, labels: URL)
    case evalScore(directory: URL, stage: EvalPair.Stage?)
    case versions
    case help
}

enum ArgumentError: Error, Equatable, CustomStringConvertible {
    case unknownCommand(String), missingFolder, missingRunDirectory, missingSource
    case missingValue(String), unknownOption(String), invalidAspect(String), invalidSlides(String), invalidSeed(String)
    case invalidStudyCode(String), invalidValue(String, String)
    case invalidStory(String), invalidEvent(String)

    var description: String {
        switch self {
        case .unknownCommand(let c): "unknown command '\(c)'"
        case .missingFolder: "run needs a photo folder"
        case .missingRunDirectory: "report/rerender needs a run directory"
        case .missingSource: "rerender/eval compare needs --source <folder>"
        case .invalidSlides(let s): "invalid --slides '\(s)' (use 5...20)"
        case .invalidSeed(let s): "invalid --seed '\(s)' (hex)"
        case .invalidValue(let f, let v): "invalid value '\(v)' for \(f)"
        case .invalidStory: "--story must be at most 280 characters"
        case .invalidEvent(let v): "invalid --event '\(v)' (use a positive event number)"
        case .invalidStudyCode(let s): "invalid --study-code '\(s)' (1-16 letters, digits, - or _; never a name)"
        case .missingValue(let o): "\(o) needs a value"
        case .unknownOption(let o): "unknown option '\(o)'"
        case .invalidAspect(let a): "invalid aspect '\(a)' (use auto, 3:4, 1:1, 4:5)"
        }
    }
}

enum Arguments {
    static let usage = """
    usage:
      ak14 run <folder> [--study-code CODE] [--yes] [--slides 5-20] [--exact [--keep-order]] [--judge|--no-judge] [--no-llm] [--recursive] [--aspect auto|3:4|1:1|4:5] [--event N | --all-events] [--story TEXT] [--runs DIR] [--cache DIR]
      ak14 report <runDir>
      ak14 rerender <runDir> --source <folder> [--seed HEX] [--recompose]
      ak14 followup <runDir> --posted yes|no [--posted-days N] [--platform instagram|other] [--reused-another-event yes|no] [--link-seen yes|no]
      ak14 study summary [runsDir] [--out DIR]
      ak14 delete <runDir> [--purge-cache] [--cache DIR]
      ak14 delete --study-code CODE [--runs DIR] [--purge-cache] [--cache DIR]
      ak14 versions
      ak14 eval pairs <runDir>… --out <evalDir> [--seed HEX]
      ak14 eval compare <runDir>… --source <folder> --out <evalDir> [--seed HEX]
      ak14 eval rate <evalDir> --rater <name>
      ak14 eval label <evalDir> --rater <name>
      ak14 eval import <evalDir> <labels.json>
      ak14 eval score <evalDir> [--stage split|selection|cover|layout|engine]
      ak14 styles <folder> --out <dir> [--plan <runDir>] [--only id,id] [--scale 0.1-1] [--limit N] [--aspect 4:5|3:4] [--exact] [--no-judge] [--show N] [--include file,file] [--seed N] [--cache DIR]
      ak14 themes check <themes.json>
      ak14 taste review <runDir>… --source <folder> --out <dir> [--cache DIR]
      ak14 taste verdict <dir> <runID> <option> yes|almost|no [--stage before|after] [--tags a,b] [--note TEXT] [--rater NAME]
      ak14 taste summary <dir> [--rater NAME]
      ak14 taste page <dir> [--rater NAME]
      ak14 taste import <dir> <verdicts-NAME.json|preferences-NAME.json>
      ak14 taste ab <reviewDirA> <reviewDirB> <out> [--rater NAME]
      ak14 taste contract <dir>
    """

    static func parse(_ args: [String], cwd: URL) throws -> Command {
        guard let command = args.first, command != "--help", command != "-h", command != "help" else { return .help }
        var rest = Array(args.dropFirst())
        func path(_ s: String) -> URL {
            let full = s.hasPrefix("/") ? s : (cwd.path as NSString).appendingPathComponent(s)
            return URL(fileURLWithPath: (full as NSString).standardizingPath)
        }

        func yesNo(_ v: String, _ flag: String) throws -> Bool {
            switch v.lowercased() { case "yes", "y", "true": return true; case "no", "n", "false": return false
            default: throw ArgumentError.invalidValue(flag, v) }
        }
        func flags(_ allowed: Set<String>, switches: Set<String> = []) throws -> [String: String] {
            var out: [String: String] = [:]
            while !rest.isEmpty {
                let flag = rest.removeFirst()
                if switches.contains(flag) { out[flag] = "yes"; continue }
                guard allowed.contains(flag) else { throw ArgumentError.unknownOption(flag) }
                guard !rest.isEmpty else { throw ArgumentError.missingValue(flag) }
                out[flag] = rest.removeFirst()
            }
            return out
        }

        switch command {
        case "themes":
            guard rest.count == 2, rest[0] == "check" else { throw ArgumentError.unknownCommand("themes") }
            return .themesCheck(file: URL(fileURLWithPath: rest[1], relativeTo: cwd).standardizedFileURL)
        case "styles":
            return .styles(try StylesOptions.parse(rest, cwd: cwd))
        case "taste":
            guard let action = rest.first else { throw ArgumentError.unknownCommand("taste") }
            rest.removeFirst()
            switch action {
            case "review":
                var dirs: [URL] = [], out: URL?, source: URL?, cache = path(".ak14-cache")
                while !rest.isEmpty {
                    let item = rest.removeFirst()
                    switch item {
                    case "--out", "--source", "--cache":
                        guard !rest.isEmpty else { throw ArgumentError.missingValue(item) }
                        let value = path(rest.removeFirst())
                        if item == "--out" { out = value } else if item == "--source" { source = value } else { cache = value }
                    default:
                        if item.hasPrefix("--") { throw ArgumentError.unknownOption(item) }
                        dirs.append(path(item))
                    }
                }
                guard !dirs.isEmpty else { throw ArgumentError.missingRunDirectory }
                guard let source else { throw ArgumentError.missingSource }
                guard let out else { throw ArgumentError.missingValue("--out") }
                return .tasteReview(runDirectories: dirs, source: source, out: out, cache: cache)
            case "verdict":
                guard rest.count >= 4 else { throw ArgumentError.missingValue("verdict") }
                let dir = path(rest[0]), run = rest[1], option = rest[2], rating = rest[3]
                guard ["yes", "almost", "no"].contains(rating) else { throw ArgumentError.invalidValue("rating", rating) }
                rest.removeFirst(4)
                let f = try flags(["--stage", "--tags", "--note", "--rater"])
                let stage = f["--stage"] ?? "after"
                guard ["before", "after"].contains(stage) else { throw ArgumentError.invalidValue("--stage", stage) }
                let tags = (f["--tags"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                return .tasteVerdict(directory: dir, run: run, option: option, stage: stage, rating: rating, tags: tags,
                                     note: f["--note"], rater: f["--rater"] ?? "claude")
            case "summary", "page":
                guard let dir = rest.first else { throw ArgumentError.missingValue(action) }
                rest.removeFirst()
                let f = try flags(["--rater"])
                if action == "page" { return .tastePage(directory: path(dir), rater: f["--rater"] ?? "owner") }
                return .tasteSummary(directory: path(dir), rater: f["--rater"])
            case "contract":
                guard let dir = rest.first else { throw ArgumentError.missingValue(action) }
                return .tasteContract(directory: path(dir))
            case "ab":
                guard rest.count >= 3 else { throw ArgumentError.missingValue("ab") }
                let a = path(rest[0]), b = path(rest[1]), out = path(rest[2])
                rest.removeFirst(3)
                let f = try flags(["--rater"])
                return .tasteAB(a: a, b: b, out: out, rater: f["--rater"] ?? "owner")
            case "import":
                guard rest.count == 2 else { throw ArgumentError.missingValue("import") }
                return .tasteImport(directory: path(rest[0]), file: path(rest[1]))
            default: throw ArgumentError.unknownCommand("taste \(action)")
            }
        case "eval":
            guard let action = rest.first else { throw ArgumentError.unknownCommand("eval") }
            rest.removeFirst()
            switch action {
            case "pairs", "compare":
                var dirs: [URL] = [], out: URL?, source: URL?, seed: UInt64 = 14
                while !rest.isEmpty {
                    let value = rest.removeFirst()
                    if value == "--out" || value == "--seed" || (action == "compare" && value == "--source") {
                        guard !rest.isEmpty else { throw ArgumentError.missingValue(value) }
                        let v = rest.removeFirst()
                        if value == "--out" { out = path(v) }
                        else if value == "--source" { source = path(v) }
                        else { guard let n = UInt64(v, radix: 16) else { throw ArgumentError.invalidSeed(v) }; seed = n }
                    } else if value.hasPrefix("--") { throw ArgumentError.unknownOption(value) }
                    else { dirs.append(path(value)) }
                }
                guard !dirs.isEmpty else { throw ArgumentError.missingRunDirectory }
                guard let out else { throw ArgumentError.missingValue("--out") }
                if action == "compare" {
                    guard let source else { throw ArgumentError.missingSource }
                    return .evalCompare(runDirectories: dirs, source: source, out: out, seed: seed)
                }
                return .evalPairs(runDirectories: dirs, out: out, seed: seed)
            case "label", "rate":
                guard let dir = rest.first, !dir.hasPrefix("--") else { throw ArgumentError.missingRunDirectory }
                rest.removeFirst(); let f = try flags(["--rater"])
                guard let rater = f["--rater"], !rater.isEmpty else { throw ArgumentError.missingValue("--rater") }
                if action == "rate" { return .evalRate(directory: path(dir), rater: rater) }
                return .evalLabel(directory: path(dir), rater: rater)
            case "import":
                guard rest.count == 2 else { throw ArgumentError.missingRunDirectory }
                return .evalImport(directory: path(rest[0]), labels: path(rest[1]))
            case "score":
                guard let dir = rest.first, !dir.hasPrefix("--") else { throw ArgumentError.missingRunDirectory }
                rest.removeFirst()
                let f = try flags(["--stage"])
                let stage: EvalPair.Stage?
                if let raw = f["--stage"] { guard let parsed = EvalPair.Stage(rawValue: raw) else { throw ArgumentError.invalidValue("--stage", raw) }; stage = parsed }
                else { stage = nil }
                return .evalScore(directory: path(dir), stage: stage)
            default: throw ArgumentError.unknownCommand("eval \(action)")
            }
        case "versions":
            return .versions
        case "followup":
            guard let dir = rest.first, !dir.hasPrefix("--") else { throw ArgumentError.missingRunDirectory }
            rest.removeFirst()
            let f = try flags(["--posted", "--posted-days", "--platform", "--reused-another-event", "--link-seen"])
            guard let postedText = f["--posted"] else { throw ArgumentError.missingValue("--posted") }
            let posted = try yesNo(postedText, "--posted")
            if let p = f["--platform"], !["instagram", "other"].contains(p) { throw ArgumentError.invalidValue("--platform", p) }
            var days: Int?
            if let d = f["--posted-days"] {
                guard let n = Int(d), n >= 0 else { throw ArgumentError.invalidValue("--posted-days", d) }
                days = n
            }
            if posted && days == nil { throw ArgumentError.missingValue("--posted-days (days after hand-off they posted)") }
            return .followup(runDirectory: path(dir), posted: posted, postedDays: days, platform: f["--platform"],
                             reused: try f["--reused-another-event"].map { try yesNo($0, "--reused-another-event") },
                             linkSeen: try f["--link-seen"].map { try yesNo($0, "--link-seen") })
        case "study":
            guard rest.first == "summary" else { throw ArgumentError.unknownCommand("study \(rest.first ?? "")") }
            rest.removeFirst()
            var runs = path("runs")
            if let first = rest.first, !first.hasPrefix("--") { runs = path(first); rest.removeFirst() }
            let f = try flags(["--out"])
            return .studySummary(runsDirectory: runs, out: f["--out"].map(path))
        case "delete":
            var dir: String?
            if let first = rest.first, !first.hasPrefix("--") { dir = first; rest.removeFirst() }
            let f = try flags(["--cache", "--study-code", "--runs"], switches: ["--purge-cache"])
            let cache = f["--purge-cache"] != nil ? path(f["--cache"] ?? ".ak14-cache") : nil
            if let code = f["--study-code"] {
                guard dir == nil, StudyCode.isValid(code) else { throw ArgumentError.invalidStudyCode(code) }
                return .deleteStudyCode(code: code, runsDirectory: path(f["--runs"] ?? "runs"), cache: cache)
            }
            guard let dir else { throw ArgumentError.missingRunDirectory }
            return .delete(runDirectory: path(dir), cache: cache)
        case "report":
            guard let dir = rest.first else { throw ArgumentError.missingRunDirectory }
            return .report(runDirectory: path(dir))
        case "rerender":
            guard let dir = rest.first, !dir.hasPrefix("--") else { throw ArgumentError.missingRunDirectory }
            rest.removeFirst()
            var source: URL?, seed: UInt64?, recompose = false
            while !rest.isEmpty {
                let flag = rest.removeFirst()
                if flag == "--recompose" { recompose = true; continue }
                guard !rest.isEmpty else { throw ArgumentError.missingValue(flag) }
                let v = rest.removeFirst()
                switch flag {
                case "--source": source = path(v)
                case "--seed":
                    guard let s = UInt64(v, radix: 16) else { throw ArgumentError.invalidSeed(v) }
                    seed = s
                default: throw ArgumentError.unknownOption(flag)
                }
            }
            guard let source else { throw ArgumentError.missingSource }
            return .rerender(runDirectory: path(dir), source: source, seed: seed, recompose: recompose)
        case "run":
            guard let folder = rest.first, !folder.hasPrefix("--") else { throw ArgumentError.missingFolder }
            rest.removeFirst()
            var o = RunOptions(folder: path(folder), runsDirectory: path("runs"), cacheDirectory: path(".ak14-cache"))
            while !rest.isEmpty {
                let flag = rest.removeFirst()
                func value() throws -> String {
                    guard !rest.isEmpty else { throw ArgumentError.missingValue(flag) }
                    return rest.removeFirst()
                }
                switch flag {
                case "--recursive": o.recursive = true
                case "--exact": o.exact = true
                case "--keep-order": o.keepOrder = true
                case "--all-events": o.allEvents = true
                case "--event":
                    let v = try value()
                    guard let n = Int(v), n > 0 else { throw ArgumentError.invalidEvent(v) }
                    o.event = n
                case "--story":
                    let v = try value()
                    guard v.count <= 280 else { throw ArgumentError.invalidStory(v) }
                    o.story = v
                case "--no-llm": o.noLLM = true
                case "--judge": o.judge = true
                case "--no-judge": o.judge = false
                case "--yes": o.assumeYes = true; o.consent = true
                case "--study-code":
                    let v = try value()
                    guard StudyCode.isValid(v) else { throw ArgumentError.invalidStudyCode(v) }
                    o.studyCode = v
                case "--slides":
                    let v = try value()
                    guard let n = Int(v), (5...20).contains(n) else { throw ArgumentError.invalidSlides(v) }
                    o.slides = n
                case "--aspect":
                    let v = try value()
                    if v == "auto" { o.aspect = nil }
                    else if let a = CarouselAspect(rawValue: v) { o.aspect = a }
                    else { throw ArgumentError.invalidAspect(v) }
                case "--runs": o.runsDirectory = path(try value())
                case "--cache": o.cacheDirectory = path(try value())
                default: throw ArgumentError.unknownOption(flag)
                }
            }
            if o.event != nil && o.allEvents { throw ArgumentError.invalidValue("--event", "cannot be combined with --all-events") }
            if o.keepOrder && !o.exact { throw ArgumentError.invalidValue("--keep-order", "requires --exact") }
            return .run(o)
        default:
            throw ArgumentError.unknownCommand(command)
        }
    }
}
