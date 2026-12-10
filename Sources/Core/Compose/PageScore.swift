/// Every weight PageSearch uses. Higher total is better.
enum PageScore {
    static let authoredPage = 1.0, gridPage = 0.4
    static let authoredNeighbour = 0.3
    static let titledCover = 1.5
    static let storyRank = 0.2
    static let cropCost = 1.0
    static let repeatedPage = 1.0
    static let monotony = 0.6
    static let movedPhoto = 0.4
    /// A borrowed photo sharing a slide with photos from another moment. Owners rejected every
    /// mixed-event slide they saw, so this outweighs matting two lone cards.
    static let mixedMomentSlide = 2.0
    /// Two photos on one slide whose settings differ (a ceremony with a dining hall). Soft, but it
    /// outweighs anything a shared page can earn.
    static let strangers = 5.0
    /// A slide edge that runs through a face or a body. The owner rejected a group selfie bridged
    /// across two slides ("the faces aren't really selected well"); nothing is worth that cut.
    static let seamThroughPerson = 14.0
    /// A plate, a dish or a small detail spread across two slides. The owner marked the last two
    /// slides "not really aesthetic" when a half-eaten meal was bridged (d0fe41 c2, 3c0f61 c1).
    static let bridgedDetail = 14.0
    /// A photo that reads like the previous one (same kind, mean Lab colour within the delta), per
    /// photo already in the run. The owner said the number of split photos does not matter, a
    /// monotonous run does (b46be6 c2 "too many photos split": four misty views in a row).
    static let sameFeel = 1.5, sameToneDelta = 10.0
    /// A last photo the triage scored 2 or below for looks, or a group pose or selfie.
    static let weakCloser = 6.0
    /// A bridge starting on slide 2, which should stand alone as a second cover.
    static let bridgeOnSecondSlide = 4.0
    /// A second split photo in one option, a split of a frame below looks 4, with no one in it, or a
    /// night, flash or indoor frame, and a second frame of the same kind from one moment, edge to edge.
    static let extraBridge = 4.0, weakBridge = 6.0, sameKindInMoment = 4.0
    /// A frame of the same kind as one already shown and within this feature-print distance of it:
    /// the same scene again, in any moment (runs-i5 c2: one woman in one tea field three times).
    static let sameScene = 3.0, sameSceneDistance = 0.7
    /// A lone card that needs a toned ground: fine, but a full page, bridge or pair reads stronger.
    static let tonedCard = 0.6
    static let whiteCard = 5.0
    static let whiteCardCover = 10.0
    static let blankRunMember = 0.3
    static let slideCountMiss = 0.5, slideOverLimit = 12.0
    /// A photo that looks like one on the same or previous page, or anywhere earlier in the carousel.
    static let lookalikeNext = 2.0, lookalikeLater = 0.8
    /// The owner noted that arms-out poses repeat (2026-11-14).
    static let samePose = 1.5, samePoseAgain = 3.0
    /// Edge to edge, a lookalike anywhere in the post: more than a white card, so a moment shows
    /// one frame rather than two of the same line-up.
    static let lookalikeEdge = 6.0
    /// A fallback opener the planner did not suggest, and how many fallbacks compete.
    static let unplannedCover = 1.5, coverOpeners = 6
    /// Each step down the planner's cover ranking.
    static let lowerRankedCover = 0.75
    static let beamWidth = 48, compactPaths = 8, pagesPerStep = 12, sharedPagesPerStep = 4, alternativesPerMoment = 6
}
