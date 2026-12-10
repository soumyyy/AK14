import Core

/// Strict JSON schemas. Candidate IDs and decoration IDs are enums so the model cannot invent them.
enum Schemas {
    static let judgeReasons = ["hierarchy", "rhythm", "cover", "whitespace", "colour-harmony", "energy", "story-fit", "variety"]

    static func judge(labels: [String]) -> JSONValue {
        .obj([("ranking", .arr(.str(labels), min: labels.count, max: labels.count)),
              ("reasons", .arr(.str(judgeReasons), min: 1, max: 8))])
    }

    static let editReasons = ["misfire", "offTone", "repeat", "badTake", "weakEnding"]

    /// The editor's cut: per option, photos to cut with a reason, and an optional stronger cover.
    static func edit(options: [String], ids: [AssetID]) -> JSONValue {
        let photo = ids.map(\.rawValue)
        return .obj([("options", .arr(.obj([
            ("option", .str(options)),
            ("cuts", .arr(.obj([
                ("photo", .str(photo)),
                ("reason", .str(editReasons)),
                ("sameAs", .str(photo + [""])),
            ]))),
            ("betterCover", .str(photo + [""])),
        ])))])
    }

    static let triageTags = ["people", "group", "selfie", "food", "drink", "sign", "text", "venue", "detail", "landscape",
                             "architecture", "night", "flash", "motion", "mirror", "animal", "vehicle", "nature", "celebration",
                             "candid", "characterful", "gesture", "portrait", "personality"]

    static func triage(ids: [AssetID]) -> JSONValue {
        .obj([("results", .arr(.obj([
            ("id", .str(ids.map(\.rawValue))),
            ("emotionalValue", .integer(0, 5)),
            ("visualValue", .integer(0, 5)),
            ("onBrief", .object([("type", .string("boolean"))])),
            ("imperfection", .str(["useful", "neutral", "accident"])),
            ("safety", .arr(.str(["blink", "unflattering", "awkwardCrop", "sensitive"]))),
            ("people", .str(["none", "good", "ok", "poor"])),
            ("tags", .arr(.str(triageTags))),
            ("confidence", .str(["low", "medium", "high"])),
        ])))])
    }

    static func planner(ids: [AssetID]) -> JSONValue {
        let id = JSONValue.str(ids.map(\.rawValue))
        let style = JSONValue.obj(StyleVector.axes.map { ($0.name, JSONValue.str($0.values)) })
        let direction = JSONValue.obj([
            ("brief", .str()),
            ("style", style),
            ("coverAssetID", id),
            ("orderedAssetIDs", .arr(id, min: 1, max: 30)),
            ("keepTogether", .arr(.arr(id, min: 2, max: 4))),
            ("emphasisAssetIDs", .arr(id)),
            ("seamless", .object([("type", .string("boolean"))])),
            ("titleIdea", .object([("type", .array([.string("string"), .string("null")])), ("maxLength", .int(40))])),
            ("moments", .arr(.obj([
                ("label", .str()), ("photos", .arr(id, min: 1, max: 9)), ("mustInclude", .arr(id, min: 0, max: 2)),
                ("size", .str(["1", "few", "many"])),
            ]), min: 1, max: 12)),
            ("coverCandidates", .arr(id, min: 1, max: 3)),
            ("titleIdeas", .arr(.object([("type", .string("string")), ("maxLength", .int(40))]), min: 0, max: 3)),
        ])
        return .obj([
            ("recommendedSlideCount", .integer(1, 20)),
            ("spine", .obj([
                ("orderedAssetIDs", .arr(id, min: 1, max: 20)),
                ("sequenceIntent", .arr(.str(SequenceIntent.allCases.map(\.rawValue)))),
                ("rationale", .arr(.obj([("id", id), ("reason", .str(["cover", "emotional", "story", "variety", "detail", "people", "place"]))]))),
                ("transitionReasons", .arr(.obj([("from", id), ("to", id), ("reason", .str())]))),
            ])),
            ("directions", .arr(direction, min: 2, max: 5)),
        ])
    }
}
