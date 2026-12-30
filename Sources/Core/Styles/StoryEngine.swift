import Foundation

/// From a pile of photos to a short list of finished carousels. The app and the command line both run this, in the
/// same four steps: keep the photos somebody took, tell a story with the best of them, lay it out in every look,
/// and let the judge choose which ones to show.
public struct StoryEngine: Sendable {
    public struct Options: Sendable {
        public var aspect: CarouselAspect?
        /// The photos were picked by hand: use every one.
        public var exact = false
        /// Photos chosen by hand among many. They are always used; the app chooses the rest.
        public var required: Set<AssetID> = []
        /// In the order given, too.
        public var keepOrder = false
        public var seed: UInt64 = 1
        /// The most photos to choose.
        public var limit = 26
        /// The most looks to show.
        public var show = StyleLibrary.offered
        public var reduction = ReductionConfig()
        public init() {}
    }
    /// What is left after saved images, screenshots and pages of text are set aside.
    public let photos: [PhotoRecord]
    public let features: [AssetID: PhotoFeatures]
    public let options: Options
    public private(set) var reduction: ReductionResult
    private let distance: @Sendable (AssetID, AssetID) -> Double?

    public init(photos: [PhotoRecord], features: [AssetID: PhotoFeatures], options: Options, distance: @escaping @Sendable (AssetID, AssetID) -> Double?) {
        var options = options
        // When every photo was chosen by hand there is nothing left to choose.
        if !options.required.isEmpty, photos.allSatisfy({ options.required.contains($0.assetID) }) { options.exact = true }
        self.photos = options.exact ? photos : PhotoSieve.keep(photos, features: features, required: options.required)
        self.features = features; self.options = options; self.distance = distance
        // The sieve runs before near-copies are merged, or a forwarded copy could stand in for its own original.
        reduction = ReductionResult.reduce(photos: self.photos, features: features, distance: distance, config: options.reduction)
    }

    /// One photo from each moment, for a model that can say how good each one is. Nobody's own choice is marked.
    public var toScore: [AssetID] {
        options.exact ? [] : reduction.triageCandidates(photos: photos, features: features, everyMoment: true).map(\.assetID)
    }
    /// Takes a model's opinion of the photos into account. A brief narrows the story when enough photos fit it.
    public mutating func apply(_ scores: [AssetID: TriageScore]) {
        guard !scores.isEmpty else { return }
        reduction.ranked = CandidateRanker.applyTriage(reduction.ranked, triage: scores, config: options.reduction)
        let fitting = reduction.ranked.filter { $0.triage?.onBrief == true }
        if fitting.count >= 8 { reduction.ranked = fitting }
        reduction.planningPool = reduction.ranked.filter { $0.triage != nil }
        reduction.funnel.triaged = scores.count
    }

    /// The story and the looks to show. If no look has room for everything chosen by hand and more, the post is
    /// made of those photos alone.
    public func make(cover: AssetID? = nil, preferred: Set<AssetID> = []) -> (story: StyleStory, looks: [StyleLibrary.Judged]) {
        let story = story(cover: cover, preferred: preferred), looks = looks(for: story)
        guard looks.isEmpty, !options.exact, !options.required.isEmpty else { return (story, looks) }
        var only = options
        only.exact = true
        let engine = StoryEngine(photos: photos.filter { options.required.contains($0.assetID) }, features: features, options: only, distance: distance)
        return engine.make()
    }

    public func story(cover: AssetID? = nil, preferred: Set<AssetID> = []) -> StyleStory {
        let shape = options.aspect ?? .infer(from: photos)
        var request = StyleStoryBuilder.Request(photos: photos, features: features, ranked: reduction.ranked, aspect: shape == .square ? .portrait4x5 : shape)
        request.keepOrder = options.exact && options.keepOrder
        request.exact = options.exact ? photos.map(\.assetID) : nil
        request.required = options.exact ? [] : options.required
        request.limit = options.limit; request.seed = options.seed; request.cover = cover
        request.preferred = preferred.union(reduction.ranked.filter { $0.triage?.onBrief == true }.map(\.assetID))
        return StyleStoryBuilder.build(request, distance: distance)
    }
    public func looks(for story: StyleStory) -> [StyleLibrary.Judged] { StyleLibrary.judged(for: story, exact: options.exact, show: options.show) }
}
