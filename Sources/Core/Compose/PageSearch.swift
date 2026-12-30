import Foundation

/// Chooses photos and authored pages together within one family.
public enum PageSearch {
    public struct Result: Sendable {
        public var plan: CarouselPlan
        public var score: Double
        public var family: String
        public var whiteCards: Int
        public var warnings: [String]
    }

    /// Immutable steps are shared by beam paths instead of copying their photo/placement arrays.
    private final class Step: Sendable {
        let pageID: String?
        let photos: [AssetID]
        let placed: [SlotAssignment.Placed]
        let geometry: String
        let role: String

        init(pageID: String?, photos: [AssetID], placed: [SlotAssignment.Placed], geometry: String, role: String) {
            self.pageID = pageID; self.photos = photos; self.placed = placed
            self.geometry = geometry; self.role = role
        }
    }

    private struct CandidateKey: Hashable {
        var pageID: String
        var moment: Int
        var used: [AssetID]
        var cover: AssetID?
        var hero: AssetID?
    }

    private struct Candidate {
        var photos: [AssetID]
        var fit: SlotAssignment.Result
        var key: String
        var step: Step
        var storyRank: Double
        var movedCost: Double
    }

    private struct PoseOccurrence: Sendable {
        var signature: PoseSignature.Signature
        var slide: Int
    }

    private struct State: Sendable {
        var moment = 0
        var used: Set<AssetID> = []
        var steps: [Step] = []
        var cover: AssetID?
        var score = 0.0
        var whiteCards = 0
        var slides = 0
        /// The last two photos placed, for the run-of-pictures check.
        var previous: AssetID?, beforePrevious: AssetID?
        var poseHistory: [PoseOccurrence] = []
        var poseMatches = 0
        /// True when the last page ended on a photo split across two slides.
        var endsSplit = false
        /// Photos split across two slides so far.
        var bridges = 0
        /// Slides over the limit already charged, from the fewest slides the rest could take.
        var overage = 0
        var pathKey = ""
        var key: String { "\(moment)|" + pathKey }

        mutating func append(_ step: Step, key: String? = nil) {
            if !steps.isEmpty { pathKey += "|" }
            pathKey += key ?? ((step.pageID ?? "white") + ":" + step.photos.map(\.rawValue).joined(separator: ","))
            steps.append(step)
        }
    }

    /// Legacy groups retain input order, even if keepTogether lists its members out of order.
    public static func legacyMoments(_ direction: Direction) -> [Direction.Moment] {
        var grouped: Set<AssetID> = []
        var moments: [Direction.Moment] = []
        for id in direction.orderedAssetIDs where !grouped.contains(id) {
            let group = direction.keepTogether.first { $0.contains(id) }
            let photos = group.map { group in
                direction.orderedAssetIDs.filter { group.contains($0) && !grouped.contains($0) }
            } ?? [id]
            grouped.formUnion(photos)
            moments.append(.init(label: "", photos: photos, mustInclude: photos,
                                 size: photos.count == 1 ? "1" : photos.count <= 3 ? "few" : "many"))
        }
        return moments
    }

    /// Families whose pages every option may use alongside its own family. `house` holds AK14's
    /// own landscape pages (a photo bridged across two slides, a large card, the whole wide frame),
    /// so no family is left with only small cards for wide photos. A house stacked pair was tried
    /// and removed: feature-print distance cannot tell a hilltop group from a banquet hall (0.57),
    /// so pairing waits for planner event tags.
    public static let sharedFamilies: Set<String> = ["layouts", "house"]

    /// Every slide edge to edge; a wide photo runs across two or three slides. The owner judged
    /// hand-made carousels built this way better than every card-on-paper option (proto-1,
    /// 2026-11-12), so it is ranked first, takes no shared card pages, and any option may use it.
    public static let edgeFamily = "edge"
    /// Photos an edge option keeps before a moment that can only run small may be left out.
    static let minimumEdgePhotos = 5

    /// True when the photo can be shown whole on an edge page: filling one slide or bridged across
    /// two or three without a seam through a person. A wide group line-up is not: it can only run
    /// small across the middle of a plain slide. The planner is told, so it can prefer a tall frame.
    public static func fillsEdge(_ id: AssetID, context: CompositionContext) -> Bool {
        // A group never splits across slides, so for a group only a single slide counts.
        let group = context.triage[id]?.tags.contains("group") == true
        let pages = context.pages.filter { $0.familyID == edgeFamily && $0.aspect == context.aspect
            && (!group || ($0.expandedSlots.first?.frame.width ?? 0) <= 1.01) }
        guard context.photos[id] != nil, !pages.isEmpty else { return true }
        return pages.contains { page in
            guard let slot = page.expandedSlots.first else { return false }
            return SlotAssignment.pair(id, slot, page: page, isHero: true, largestArea: slot.frame.width * slot.frame.height,
                                       records: context.photos, features: context.features).cost < SlotAssignment.infeasible
        }
    }

    /// Ranks fitting families with a cover-capable single page first; returns at most four.
    public static func candidateFamilies(_ pages: [DesignedSet], photos: [AssetID], context: CompositionContext,
                                         limit: Int = 4) -> [String] {
        let shapes = Set(photos.compactMap { context.photos[$0].map {
            ShapeClass.of(aspect: Double($0.pixelWidth) / Double(max($0.pixelHeight, 1)))
        } })
        let families = Dictionary(grouping: pages.filter { $0.aspect == context.aspect }, by: \.familyID)
        let ranked: [(family: String, count: Int, cover: Bool)] = families.map { family, pages in
            let count = pages.filter { page in
                let slots = page.expandedSlots
                return !slots.isEmpty && slots.allSatisfy { shapes.contains(ShapeClass.of(aspect: $0.aspect)) }
            }.count
            // Edge pages crop any photo to the slide, so their slot shapes need not match the photos'.
            return (family, family == edgeFamily ? max(count, 1) : count, pages.contains { $0.slideCount == 1 && $0.coverCapable == true })
        }
        let fitting = ranked.filter { !sharedFamilies.contains($0.family) && $0.count > 0 }
        let sorted = fitting.sorted {
            if ($0.family == edgeFamily) != ($1.family == edgeFamily) { return $0.family == edgeFamily }
            if $0.cover != $1.cover { return $0.cover }
            return $0.count != $1.count ? $0.count > $1.count : $0.family < $1.family
        }
        return sorted.prefix(max(0, min(limit, 4))).map(\.family)
    }

    public static func search(_ direction: Direction, id: String, family: String, pages all: [DesignedSet],
                              context: CompositionContext, seed: UInt64, excludedCovers: Set<AssetID> = []) -> Result? {
        top(direction, id: id, family: family, pages: all, context: context, seed: seed,
            excludedCovers: excludedCovers, limit: 1).first
    }

    /// The best `limit` distinct finished carousels for one family, best search score first.
    /// The taste critic reranks these by how the finished slides look.
    public static func top(_ direction: Direction, id: String, family: String, pages all: [DesignedSet],
                           context: CompositionContext, seed: UInt64, excludedCovers: Set<AssetID> = [],
                           limit: Int) -> [Result] {
        var moments = direction.moments.isEmpty ? legacyMoments(direction) : direction.moments
        if context.keepOrder, direction.moments.isEmpty,
           moments.flatMap(\.photos) != direction.orderedAssetIDs {
            // Non-contiguous legacy groups cannot override the owner's input order.
            moments = direction.orderedAssetIDs.map {
                .init(label: "", photos: [$0], mustInclude: [$0], size: "1")
            }
        }
        if family == edgeFamily, !context.exactSet, !context.keepOrder {
            // A required photo that can only run small yields to an alternative of its moment
            // that fills the slide; it stays required when it is the moment's only frame.
            for index in moments.indices {
                let small = Set(moments[index].photos.filter { !fillsEdge($0, context: context) })
                guard !small.isEmpty, moments[index].photos.contains(where: { !small.contains($0) }) else { continue }
                moments[index].mustInclude.removeAll(where: small.contains)
            }
            // A photo that can only run small is left out while the rest still make a post: the
            // owner marked every paper-band slide off (2026-11-14).
            var whole = moments
            for index in whole.indices {
                let kept = whole[index].photos.filter { fillsEdge($0, context: context) }
                whole[index].photos = kept
                whole[index].mustInclude.removeAll { !kept.contains($0) }
            }
            whole.removeAll { $0.photos.isEmpty }
            if whole.flatMap(\.photos).count >= minimumEdgePhotos { moments = whole }
        }
        if !context.exactSet, !context.keepOrder {
            // The planner's must-include is not the owner's: a frame triage scored 2 or below for
            // looks is never required, and a moment of only such frames leaves while five photos
            // remain (owner marked such a closer "bad pic", 6e1f30 c2, 2026-11-14).
            func weak(_ id: AssetID) -> Bool { (context.triage[id]?.visualValue ?? 3) <= 2 }
            var optional = moments
            for index in optional.indices { optional[index].mustInclude.removeAll(where: weak) }
            // A weak frame also leaves a moment that has a better one, so the search cannot pick
            // it over its alternative (owner marked the fog portrait off, d4edf2 c2).
            var better = optional
            for index in better.indices where better[index].photos.contains(where: { !weak($0) }) {
                better[index].photos.removeAll(where: weak)
            }
            let kept = better.filter { $0.photos.contains { !weak($0) } }
            moments = [kept, better, optional].first { $0.flatMap(\.photos).count >= minimumEdgePhotos } ?? optional
        }
        let photos = moments.flatMap(\.photos)
        guard let firstPhoto = photos.first else { return [] }
        let pages = all.filter {
            $0.aspect == context.aspect
                && ($0.familyID == family || (family != edgeFamily && sharedFamilies.contains($0.familyID)))
                && !$0.expandedSlots.isEmpty && $0.slideCount > 0
        }.sorted { $0.id < $1.id }
        let byID = Dictionary(pages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let slots = byID.mapValues(\.expandedSlots)
        let geometry = byID.mapValues(geometrySignature)
        let mandatory = Set(context.exactSet || context.keepOrder ? photos : moments.flatMap(\.mustInclude))
        let rank = Dictionary(moments.flatMap { moment in
            moment.photos.enumerated().map { ($0.element, 1 - Double($0.offset) / Double(max(moment.photos.count, 1))) }
        }, uniquingKeysWith: max)
        let layout = LayoutContext(aspect: context.aspect, photos: context.photos, features: context.features,
                                   stylePack: context.stylePack, seed: seed, storyHint: context.storyHint,
                                   pages: pages, keepOrder: context.keepOrder)
        let emptyPlan = CarouselPlan(id: id, brief: direction.brief, direction: direction,
                                     compositionSeed: String(seed, radix: 16), slides: [])
        // Two photos that read as the same shot count once toward a moment's minimum, and a
        // look-alike of a photo already shown costs taste (most when it lands on the next slide).
        var lookalikes: [AssetID: Set<AssetID>] = [:]
        for (pair, distance) in context.visualDistances where distance < TasteCritic.Weights.lookalikeDistance && pair.a != pair.b {
            lookalikes[pair.a, default: []].insert(pair.b)
            lookalikes[pair.b, default: []].insert(pair.a)
        }
        func alike(_ a: AssetID, _ b: AssetID) -> Bool { lookalikes[a]?.contains(b) ?? false }
        // Frames of the same kind within this distance are one scene however the planner grouped
        // them: one couple in one tea field measured 0.54-0.67, other pairs in the option 0.76-1.03.
        var sceneMates: [AssetID: Set<AssetID>] = [:]
        for (pair, distance) in context.visualDistances where distance < PageScore.sameSceneDistance && pair.a != pair.b {
            sceneMates[pair.a, default: []].insert(pair.b)
            sceneMates[pair.b, default: []].insert(pair.a)
        }
        // Edge to edge, every frame is a slide of its own: three frames of one couple in one tea
        // field are the same picture three times (runs-i3 c2). A moment needs only as many frames
        // as it has kinds of picture.
        let edge = family == edgeFamily && !context.exactSet && !context.keepOrder
        let kinds: [Int] = moments.map { Set($0.photos.map { Self.kind($0, context: context) }).count }
        let distinctLooks: [Int] = moments.map { moment in
            var looks: [AssetID] = []
            for photo in moment.photos where !looks.contains(where: { alike($0, photo) }) { looks.append(photo) }
            return looks.count
        }
        // Only while the post still holds enough photos: a thin direction keeps its frames.
        let byKind = edge && moments.indices.reduce(0) { total, index in
            total + min(moments[index].sizeRange.lowerBound, moments[index].photos.count, distinctLooks[index], kinds[index])
        } >= minimumEdgePhotos
        // Each slot's slide within its page and its area on that slide, computed once per search.
        let slotGeometry: [String: [(slide: Int, area: Double)]] = byID.mapValues { page in
            page.expandedSlots.map { slot in
                (Int(floor(slot.frame.x + slot.frame.width / 2)), min(1, slot.frame.width) * min(1, slot.frame.height))
            }
        }
        func tasteCost(_ page: DesignedSet, _ placed: [SlotAssignment.Placed], first: Bool) -> Double {
            guard let geometry = slotGeometry[page.id] else { return 0 }
            let titled = first && !(page.texts?.isEmpty ?? true)
            let blank = Ground.isBlank(page.background)
            var cost = 0.0
            for offset in 0..<page.slideCount {
                var count = 0, area = 0.0
                for item in placed where geometry[item.slotIndex].slide == offset {
                    count += 1; area = max(area, geometry[item.slotIndex].area)
                }
                // A lone card on a blank page is matted in its photo's tone when it is
                // materialized; edge-to-edge photos, bridges and pairs still read stronger.
                let toned = count == 1 && blank && area < Ground.cardCoverage
                if toned { cost += PageScore.tonedCard }
                let lonely = toned || !blank ? TasteCritic.Weights.lonelyCoverage : TasteCritic.Weights.blankCoverage
                if count == 1, area < lonely {
                    cost += TasteCritic.Weights.deadSpace * (lonely - area) * (titled && offset == 0 ? 0.4 : 1)
                }
                if first, offset == 0, count > 0, area < TasteCritic.Weights.coverCoverage {
                    cost += TasteCritic.Weights.weakCover * (TasteCritic.Weights.coverCoverage - area)
                }
            }
            return cost
        }
        // The most photos any page puts on one slide: the rest of the story needs at least
        // (photos still required) / this many slides, so a path heading over the limit pays as it
        // goes instead of crowding fuller pages out of the beam and paying only at the end.
        let densest = max(1, pages.map { Int((Double($0.expandedSlots.count) / Double($0.slideCount)).rounded(.up)) }.max() ?? 1)
        func charge(_ state: inout State, needed: Int) {
            guard let limit = context.maxSlides else { return }
            let over = max(0, state.slides + (needed + densest - 1) / densest - limit)
            if over > state.overage {
                state.score -= PageScore.slideOverLimit * Double(over - state.overage)
                state.overage = over
            }
        }
        var cache: [String: SlotAssignment.Result] = [:]
        // Each photo's feel, worked out once: the search compares pairs many thousands of times.
        let feels = Dictionary(uniqueKeysWithValues: Set(moments.flatMap(\.photos) + direction.orderedAssetIDs + direction.coverCandidates).map { ($0, Self.feel($0, context: context)) })
        let poseSignatures = Dictionary(uniqueKeysWithValues: Set(moments.flatMap(\.photos) + direction.orderedAssetIDs + direction.coverCandidates).compactMap { id in
            PoseSignature.signature(from: context.features[id]?.pose).map { (id, $0) }
        })
        func sameFeel(_ a: AssetID?, _ b: AssetID) -> Bool {
            guard let a, let x = feels[a], let y = feels[b] else { return false }
            return x.matches(y)
        }
        var failedAssignments: Set<String> = []
        var titleCache: [String: Bool] = [:]
        var candidateCache: [CandidateKey: [Candidate]] = [:]

        func assignmentKey(_ ids: [AssetID], _ page: DesignedSet, hero: AssetID?) -> String {
            page.id + "|" + ids.map(\.rawValue).joined(separator: ",") + "|" + (hero?.rawValue ?? "") + "|\(context.keepOrder)"
        }
        func assign(_ ids: [AssetID], _ page: DesignedSet, hero: AssetID?) -> SlotAssignment.Result? {
            let key = assignmentKey(ids, page, hero: hero)
            if let hit = cache[key] { return hit }
            if failedAssignments.contains(key) { return nil }
            guard let result = SlotAssignment.assign(ids, to: page, hero: hero, keepOrder: context.keepOrder,
                                                     records: context.photos, features: context.features) else {
                failedAssignments.insert(key)
                return nil
            }
            cache[key] = result
            return result
        }
        func titleRenders(_ ids: [AssetID], _ page: DesignedSet, fit: SlotAssignment.Result, hero: AssetID?) -> Bool {
            let key = assignmentKey(ids, page, hero: hero)
            if let hit = titleCache[key] { return hit }
            var titlePlaced = false, captions = 0
            var rendered = TemplateVocabulary.render(page: page, placed: fit.placed, plan: emptyPlan, start: 0,
                                                      context: layout, titlePlaced: &titlePlaced, captionCount: &captions)
            TemplateVocabulary.addCoverTitleIfNeeded(to: &rendered, plan: emptyPlan, context: layout)
            let result = rendered.first?.elements.contains { $0.textRole == "title" } ?? false
            titleCache[key] = result
            return result
        }
        func bounds(_ index: Int, _ state: State) -> (lower: Int, upper: Int) {
            let moment = moments[index]
            if context.exactSet || context.keepOrder { return (moment.photos.count, moment.photos.count) }
            let required = moment.photos.filter(mandatory.contains).count
            let extraCover = state.cover.map { moment.photos.contains($0) && !mandatory.contains($0) ? 1 : 0 } ?? 0
            let distinct = byKind ? min(distinctLooks[index], kinds[index]) : distinctLooks[index]
            return (max(required, min(moment.sizeRange.lowerBound, moment.photos.count, distinct)),
                    min(moment.photos.count, max(moment.sizeRange.upperBound, required + extraCover)))
        }
        func usedCount(_ index: Int, _ state: State) -> Int {
            moments[index].photos.filter(state.used.contains).count
        }
        /// Mandatory alternatives replace low-ranked alternatives in the bounded pool, so a hard
        /// requirement beyond rank six cannot be starved by repeated optional choices.
        func pool(_ remaining: [AssetID]) -> [AssetID] {
            let required = remaining.filter(mandatory.contains)
            let chosen = Set((required + remaining.filter { !mandatory.contains($0) }).prefix(PageScore.alternativesPerMoment))
            return remaining.filter(chosen.contains)
        }
        func tuples(_ page: DesignedSet, state: State, hero: AssetID?) -> [[AssetID]] {
            let k = slots[page.id]!.count
            let current = moments[state.moment].photos.filter { !state.used.contains($0) && $0 != hero }
            let nextIndex = state.moment + 1
            let next = nextIndex < moments.count && usedCount(nextIndex, state) < bounds(nextIndex, state).upper
                ? moments[nextIndex].photos.filter { !state.used.contains($0) && $0 != hero } : []
            if context.keepOrder {
                let ordered = current + Array(next.prefix(1))
                let ids = hero.map { [$0] } ?? []
                return ordered.count >= k - ids.count ? [ids + ordered.prefix(k - ids.count)] : []
            }
            let available = pool(current) + Array(next.prefix(1))
            let forced = hero.map { [$0] } ?? []
            let count = k - forced.count
            guard count >= 0, available.count >= count else { return [] }
            var results: [[AssetID]] = []
            func choose(_ start: Int, _ selected: [AssetID]) {
                if selected.count == count { results.append(forced + selected); return }
                let needed = count - selected.count
                guard available.count - start >= needed else { return }
                for index in start...(available.count - needed) { choose(index + 1, selected + [available[index]]) }
            }
            choose(0, [])
            return results
        }
        func expand(_ state: State, hero: AssetID? = nil) -> [State] {
            let remaining = moments[state.moment].photos.filter { !state.used.contains($0) }
            let limit = bounds(state.moment, state).upper
            let used = usedCount(state.moment, state)
            let first = state.steps.isEmpty
            let shapePool = pool(remaining) + (hero.map { [$0] } ?? [])
            // A page spanning slides (a bridged photo) is allowed under a slide limit only while the
            // photos still to come fit in the remaining slides at one per slide.
            let stillNeeded = moments.indices.dropFirst(state.moment).reduce(0) { total, index in
                total + max(0, bounds(index, state).lower - usedCount(index, state))
            }
            let fitting = pages.filter { page in
                (!first || (page.slideCount == 1 && page.coverCapable == true))
                    && (first || page.pageRole != "opener")
                    && (page.slideCount == 1 || context.maxSlides.map {
                        state.slides + page.slideCount + max(0, stillNeeded - slots[page.id]!.count) <= $0
                    } ?? true)
                    && slots[page.id]!.count <= shapePool.count + 1
            }
            // Paths with the same local selection have identical tuple feasibility. Earlier
            // moments and page history affect scoring/ranking, but never assignment constraints.
            let localPhotos = moments[state.moment].photos
                + (state.moment + 1 < moments.count ? moments[state.moment + 1].photos : [])
            let localUsed = localPhotos.filter(state.used.contains)
            func candidates(for page: DesignedSet) -> [Candidate] {
                let key = CandidateKey(pageID: page.id, moment: state.moment, used: localUsed, cover: state.cover, hero: hero)
                if let cached = candidateCache[key] {
                    return cached
                } else {
                    var computed: [Candidate] = []
                    for ids in tuples(page, state: state, hero: hero) {
                        let currentIDs = ids.filter { moments[state.moment].photos.contains($0) }
                        let mustLeft = remaining.filter { mandatory.contains($0) && !ids.contains($0) }.count
                        guard used + currentIDs.count + mustLeft <= limit,
                              !currentIDs.isEmpty || (first && hero != nil) else { continue }
                        let nextIndex = state.moment + 1
                        if nextIndex < moments.count {
                            let consumedNext = ids.filter { moments[nextIndex].photos.contains($0) }.count
                            let requiredNext = moments[nextIndex].photos.filter {
                                mandatory.contains($0) && !state.used.contains($0) && !ids.contains($0)
                            }.count
                            guard usedCount(nextIndex, state) + consumedNext + requiredNext <= bounds(nextIndex, state).upper else { continue }
                        }
                        if context.keepOrder {
                            // Borrow only after consuming all preceding input photos.
                            guard ids.filter({ moments[state.moment].photos.contains($0) }) == Array(remaining.prefix(currentIDs.count)) else { continue }
                            if ids.contains(where: { !moments[state.moment].photos.contains($0) }), currentIDs.count != remaining.count { continue }
                        }
                        let lead = hero ?? ids.sorted {
                            let a = rank[$0] ?? 0, b = rank[$1] ?? 0
                            return a == b ? $0 < $1 : a > b
                        }.first
                        guard let fit = assign(ids, page, hero: lead) else { continue }
                        // A photo borrowed from the next moment should not share a slide with this
                        // moment's photos: owners read such slides as incoherent. In input order the
                        // moments are only the owner's sequence, so grouping across them is expected.
                        let foreign = ids.filter { $0 != hero && !moments[state.moment].photos.contains($0) }
                        var mixedSlide = false
                        if !context.keepOrder, !foreign.isEmpty, let slideOf = slotGeometry[page.id] {
                            let slide = { (id: AssetID) in fit.placed.first { $0.assetID == id }.map { slideOf[$0.slotIndex].slide } }
                            let foreignSlides = Set(foreign.compactMap(slide))
                            mixedSlide = ids.contains { !foreign.contains($0) && slide($0).map(foreignSlides.contains) == true }
                        }
                        // Photos that share a slide must read as one scene, whichever moment they came from.
                        var strangers = 0
                        if !context.keepOrder, ids.count > 1, let slideOf = slotGeometry[page.id] {
                            let bySlide = Dictionary(grouping: fit.placed, by: { slideOf[$0.slotIndex].slide })
                            strangers = bySlide.values.reduce(0) {
                                $0 + min(1, SceneKinship.strangers($1.map(\.assetID), features: context.features, photos: context.photos))
                            }
                        }
                        computed.append(Candidate(photos: ids, fit: fit,
                                                  key: page.id + ":" + ids.map(\.rawValue).joined(separator: ","),
                                                  step: Step(pageID: page.id, photos: ids, placed: fit.placed,
                                                             geometry: geometry[page.id]!, role: page.pageRole ?? "grid"),
                                                  storyRank: ids.reduce(0) { $0 + PageScore.storyRank * (rank[$1] ?? 0) },
                                                  movedCost: PageScore.movedPhoto * Double(foreign.count)
                                                      + (mixedSlide ? PageScore.mixedMomentSlide : 0)
                                                      + PageScore.strangers * Double(strangers)))
                    }
                    candidateCache[key] = computed
                    return computed
                }
            }
            // Rank feasible page/tuple assignments, not shape labels or tuple counts.
            // Cached candidates include moment bounds, hero, order, face and seam checks.
            let scoredPages = fitting.compactMap { page -> (page: DesignedSet, score: Double)? in
                let fits = candidates(for: page)
                guard let best = fits.map({ -$0.fit.cost / Double(max(1, $0.photos.count)) }).max() else { return nil }
                // Edge pages repeat one geometry by design: the photos carry the rhythm.
                let repeated = page.familyID != edgeFamily && state.steps.contains { $0.geometry == geometry[page.id] } ? 1.0 : 0.0
                return (page, best - repeated)
            }.sorted {
                $0.score == $1.score ? $0.page.id < $1.page.id : $0.score > $1.score
            }
            // Single-photo pages fit almost anything and would fill the whole shortlist, so the best
            // shared pages always get a place: without them a slide limit cannot be met.
            let shortlist = scoredPages.prefix(PageScore.pagesPerStep).map(\.page)
            let shared = scoredPages.dropFirst(PageScore.pagesPerStep).filter { slots[$0.page.id]!.count > 1 }
                .prefix(PageScore.sharedPagesPerStep).map(\.page)
            let ranked = shortlist + shared
            var results: [State] = []
            for page in ranked {
                let candidates = candidates(for: page)
                guard !candidates.isEmpty else { continue }
                let repeated = page.familyID != edgeFamily && state.steps.contains { $0.geometry == geometry[page.id] }
                let previous = state.steps.suffix(2)
                let monotonous = page.familyID != edgeFamily && previous.count == 2 && (previous.allSatisfy { $0.role == (page.pageRole ?? "grid") }
                    || previous.allSatisfy { $0.geometry == geometry[page.id] })
                for candidate in candidates {
                    let ids = candidate.photos, fit = candidate.fit
                    // An opener keeps a band for the title; without words it is an empty band.
                    if page.pageRole == "opener", !titleRenders(ids, page, fit: fit, hero: hero) { continue }
                    var result = state
                    result.append(candidate.step, key: candidate.key)
                    result.used.formUnion(ids)
                    result.slides += page.slideCount
                    var currentPoses: [PoseOccurrence] = []
                    for id in ids {
                        guard let signature = poseSignatures[id],
                              let placement = fit.placed.first(where: { $0.assetID == id }),
                              let slideOffset = slotGeometry[page.id].flatMap({
                                  $0.indices.contains(placement.slotIndex) ? $0[placement.slotIndex].slide : nil
                              }) else { continue }
                        let slide = state.slides + slideOffset
                        // The same gesture anywhere in the post repeats it (five arms-wide poses over 17
                        // slides, judge-1 P1-B); close together it costs more.
                        let earlier = (state.poseHistory + currentPoses).filter { PoseSignature.same(signature, $0.signature) }
                        if !earlier.isEmpty {
                            result.score -= result.poseMatches == 0 ? PageScore.samePose : PageScore.samePoseAgain
                            if earlier.contains(where: { slide - $0.slide <= 3 }) { result.score -= PageScore.samePose }
                            result.poseMatches += 1
                        }
                        currentPoses.append(PoseOccurrence(signature: signature, slide: slide))
                    }
                    result.poseHistory += currentPoses
                    // A photo that reads like the one before (same kind of picture, same tone) makes
                    // the post monotonous; each further photo in the run costs more.
                    for id in ids {
                        let run = sameFeel(result.previous, id) ? (sameFeel(result.beforePrevious, id) ? 2 : 1) : 0
                        result.score -= PageScore.sameFeel * Double(run)
                        result.beforePrevious = result.previous; result.previous = id
                    }
                    // Unpacking a page's slots on every use took over half of the whole search.
                    let pageSlots = slots[page.id] ?? page.expandedSlots
                    // Two split photos back to back are four slides of one rhythm.
                    let splits = fit.placed.filter { pageSlots[$0.slotIndex].frame.width > 1.01 }
                    if state.endsSplit, let first = fit.placed.min(by: { pageSlots[$0.slotIndex].frame.x < pageSlots[$1.slotIndex].frame.x }),
                       splits.contains(where: { $0.slotIndex == first.slotIndex }) { result.score -= PageScore.sameFeel }
                    if let last = fit.placed.max(by: { pageSlots[$0.slotIndex].frame.x < pageSlots[$1.slotIndex].frame.x }) {
                        result.endsSplit = pageSlots[last.slotIndex].frame.width > 1.01
                    }
                    charge(&result, needed: max(0, stillNeeded - ids.count))
                    result.score += page.familyID == "layouts" ? PageScore.gridPage : PageScore.authoredPage
                    if let previous = state.steps.last?.pageID.flatMap({ byID[$0] }),
                       let source = previous.sourceTemplate, source == page.sourceTemplate,
                       let index = previous.pageIndex, index + previous.slideCount == page.pageIndex {
                        result.score += PageScore.authoredNeighbour
                    }
                    if first, titleRenders(ids, page, fit: fit, hero: hero) { result.score += PageScore.titledCover }
                    result.score += candidate.storyRank
                    result.score -= PageScore.cropCost * fit.cost
                    // Keep the strongest story-ranked body photo visually prominent when
                    // the authored geometry permits it. This stays soft: crop safety and
                    // complete assignment are decided first by SlotAssignment.
                    if !first, let lead = ids.sorted(by: {
                        let a = rank[$0] ?? 0, b = rank[$1] ?? 0
                        return a == b ? $0 < $1 : a > b
                    }).first,
                       let placement = fit.placed.first(where: { $0.assetID == lead }) {
                        let areas = pageSlots.map { $0.frame.width * $0.frame.height }
                        let largest = areas.max() ?? 0
                        let leadArea = areas.indices.contains(placement.slotIndex) ? areas[placement.slotIndex] : 0
                        result.score -= 2.0 * max(0, largest - leadArea)
                    }
                    // A photo bridged across the seam occupies both slides it spans.
                    let occupied = Set(fit.placed.flatMap { item -> [Int] in
                        let frame = pageSlots[item.slotIndex].frame
                        return Array(Int(floor(frame.x))..<max(Int(floor(frame.x)) + 1, Int(ceil(frame.x + frame.width - 1e-6))))
                    })
                    result.score -= PageScore.blankRunMember * Double(page.slideCount - occupied.count)
                    result.score -= PageScore.bridgedDetail * Double(fit.placed.filter { item in
                        pageSlots[item.slotIndex].frame.width > 1.01 && Self.isDetail(item.assetID, context: context)
                    }.count)
                    result.score -= PageScore.seamThroughPerson * Double(fit.placed.filter { item in
                        Self.seamCutsPerson(frame: pageSlots[item.slotIndex].frame, crop: item.crop,
                                            features: context.features[item.assetID])
                            // A group is one picture of people: split, it reads as two halves
                            // (owner marked the split beach group's second slide off, 2026-11-14).
                            || (pageSlots[item.slotIndex].frame.width > 1.01
                                && context.triage[item.assetID]?.tags.contains("group") == true)
                    }.count)
                    // One photo split across two slides is a gesture; more read as a template, and a
                    // split of a flat, dark or indoor frame leaves two weak halves (a neon ride, a
                    // roof in fog: judge-1). Edge to edge, a second frame of the same kind from the
                    // same moment repeats the picture.
                    // Edge to edge only: there a wide view can fill one slide instead (edgeCropFloor);
                    // other families mat or stack it.
                    for item in fit.placed where edge && pageSlots[item.slotIndex].frame.width > 1.01 {
                        // Only a photo that could fill one slide has a better place; a panorama
                        // that cannot would otherwise end up small on a paper band.
                        let record = context.photos[item.assetID]
                        let aspect = record.map { Double($0.pixelWidth) / Double(max($0.pixelHeight, 1)) } ?? 1
                        let slideAspect = Double(context.aspect.exportWidth) / Double(context.aspect.exportHeight)
                        guard aspect <= slideAspect / SlotAssignment.edgeCropFloor else { result.bridges += 1; continue }
                        if result.bridges > 0 { result.score -= PageScore.extraBridge }
                        let triage = context.triage[item.assetID]
                        // A split works when a person on one side looks into the space of the other (the
                        // man over the cloud sea); a view split in two leaves two halves with nothing in them.
                        if (triage?.visualValue ?? 3) < 4 || Self.kind(item.assetID, context: context) != 1
                            || !Set(triage?.tags ?? []).isDisjoint(with: ["night", "flash", "venue"]) {
                            result.score -= PageScore.weakBridge
                        }
                        result.bridges += 1
                    }
                    if edge {
                        for id in ids {
                            let k = Self.kind(id, context: context)
                            if sceneMates[id, default: []].contains(where: { state.used.contains($0) && Self.kind($0, context: context) == k }) {
                                result.score -= PageScore.sameScene
                            }
                        }
                    }
                    if byKind {
                        let shown = moments[state.moment].photos.filter(state.used.contains)
                        for id in ids where moments[state.moment].photos.contains(id) {
                            let k = Self.kind(id, context: context)
                            if shown.contains(where: { Self.kind($0, context: context) == k }) { result.score -= PageScore.sameKindInMoment }
                        }
                    }
                    // Slide 2 is a second cover: Instagram resurfaces a skipped carousel on it, so it
                    // shows one whole photo, not the first half of a bridge (Neon research, 2026-12-10).
                    if state.steps.count == 1, page.slideCount > 1 { result.score -= PageScore.bridgeOnSecondSlide }
                    if repeated { result.score -= PageScore.repeatedPage }
                    if monotonous { result.score -= PageScore.monotony }
                    result.score -= candidate.movedCost
                    // The critic's dead-space and cover costs, judged from the page's own slots so
                    // the search and the final review agree on what a finished slide looks like.
                    result.score -= tasteCost(page, fit.placed, first: first)
                    if !lookalikes.isEmpty {
                        let previousPhotos = state.steps.last?.photos ?? []
                        for (index, photo) in ids.enumerated() {
                            guard let twins = lookalikes[photo] else { continue }
                            if page.familyID == edgeFamily {
                                // One photo per slide shows a second frame of a scene as the same picture twice.
                                if !twins.isDisjoint(with: state.used) || ids[..<index].contains(where: twins.contains) {
                                    result.score -= PageScore.lookalikeEdge
                                }
                            } else if ids[..<index].contains(where: twins.contains) || previousPhotos.contains(where: twins.contains) {
                                result.score -= PageScore.lookalikeNext
                            }
                            else if !twins.isDisjoint(with: state.used) { result.score -= PageScore.lookalikeLater }
                        }
                    }
                    results.append(result)
                }
            }
            return results
        }
        func whiteCard(_ state: State, photo: AssetID) -> State {
            var result = state
            result.append(Step(pageID: nil, photos: [photo], placed: [], geometry: "white", role: "statement"))
            result.used.insert(photo)
            result.slides += 1
            result.whiteCards += 1
            charge(&result, needed: 0)
            result.score -= state.steps.isEmpty ? PageScore.whiteCardCover : PageScore.whiteCard
            return result
        }

        var initial = State()
        initial.moment = moments.firstIndex { !$0.photos.isEmpty } ?? 0
        var warnings: [String] = []
        var beam: [State] = []
        var plannedCover: AssetID?, plannedFits = false
        if context.keepOrder {
            initial.cover = firstPhoto
            beam = expand(initial, hero: firstPhoto)
            if beam.isEmpty { beam = [whiteCard(initial, photo: firstPhoto)] }
        } else {
            let candidates = direction.coverCandidates.isEmpty ? [direction.coverAssetID] : direction.coverCandidates
            let allowed = photos.filter { !excludedCovers.contains($0) }
            let available = allowed.isEmpty ? photos : allowed
            let safe = available.filter { !context.flagged.contains($0) }
            // The first page is a person who comes out well whenever the story has one. The owner
            // rejected an option that opened on an empty hillside ("bad first page").
            let wellShown = safe.filter { context.triage[$0]?.people == "good" }
            let choices = !wellShown.isEmpty && !context.keepOrder ? wellShown : safe.isEmpty ? available : safe
            let preferred = candidates.filter(choices.contains)
            plannedCover = candidates.first
            var cover = preferred.first ?? choices.first ?? firstPhoto
            // The planner's cover candidates compete in one beam, each step down its ranking paying a
            // cost. Owner ratings preferred the planner's covers, so other photos open only when none
            // of the candidates fits a cover page.
            var openers: [AssetID] = []
            for (rank, candidate) in preferred.enumerated() {
                var opening = initial
                opening.cover = candidate
                var fitting = expand(opening, hero: candidate)
                for index in fitting.indices { fitting[index].score -= PageScore.lowerRankedCover * Double(rank) }
                if !fitting.isEmpty { openers.append(candidate); beam += fitting }
            }
            // An unplanned opener must be a people photo from the first half of the story (faces
            // readable at thumbnail size, not a low-feeling triage pick): looks alone would open
            // on a plate of food or an arcade ride.
            let earlyStory = Set(photos.prefix(max(3, photos.count / 2)))
            func canOpen(_ photo: AssetID) -> Bool {
                guard earlyStory.contains(photo),
                      let largest = context.features[photo]?.faces.map(\.box.height).max(), largest >= 0.05 else { return false }
                return (context.triage[photo]?.emotionalValue ?? 3) >= 3
            }
            // Fallbacks in order of quality, not story order: the owner marked weak first-half
            // openers off (a looks-2 selfie, a small crouching figure; 2026-11-14).
            func quality(_ photo: AssetID) -> Int {
                (context.triage[photo]?.visualValue ?? 3) + (context.triage[photo]?.emotionalValue ?? 3)
            }
            let fallbacks = choices.enumerated().sorted { (quality($0.element), -$0.offset) > (quality($1.element), -$1.offset) }.map(\.element)
            // Gated pass first; if nothing at all can open, any photo may (a usable page beats a white card).
            for gated in [true, false] where openers.isEmpty {
                for candidate in fallbacks where !preferred.contains(candidate) && !openers.contains(candidate)
                    && (!gated || (canOpen(candidate) && (context.triage[candidate]?.visualValue ?? 3) >= 3)) {
                    if !openers.isEmpty, context.exactSet { break }
                    var opening = initial
                    opening.cover = candidate
                    var fitting = expand(opening, hero: candidate)
                    for index in fitting.indices { fitting[index].score -= PageScore.unplannedCover }
                    if !fitting.isEmpty { openers.append(candidate); beam += fitting }
                    if openers.count >= PageScore.coverOpeners || (!gated && !openers.isEmpty) { break }
                }
            }
            if let first = openers.first { cover = first }
            plannedFits = plannedCover.map(openers.contains) ?? false
            if !openers.contains(where: preferred.contains) {
                warnings.append("\(id): cover candidates excluded or unusable; using \(cover.rawValue)")
            }
            initial.cover = cover
            if allowed.isEmpty {
                warnings.append("\(id): no non-excluded opening photo; ignoring cover exclusions for \(cover.rawValue)")
            }
            if beam.isEmpty { beam = [whiteCard(initial, photo: cover)] }
        }
        /// Under a slide limit the beam keeps a few of the most compact paths (most photos per
        /// slide) whatever they score so far: sharing a slide costs at once, while running over
        /// the limit is only certain near the end, by which time the compact paths would be gone.
        func prune(_ states: [State]) -> [State] {
            let best = pruneByScore(states, width: PageScore.beamWidth)
            guard context.maxSlides != nil, states.count > best.count else { return best }
            func compactness(_ state: State) -> Int { state.used.count - state.slides }
            guard let most = states.map(compactness).max(), !best.contains(where: { compactness($0) == most }) else { return best }
            let compact = pruneByScore(states.filter { compactness($0) == most }, width: PageScore.compactPaths)
            return Array(best.dropLast(compact.count)) + compact
        }
        func pruneByScore(_ states: [State], width: Int) -> [State] {
            // Scores order the beam before tie-break keys. Only build/sort keys for score
            // groups that can reach the beam, preserving the same global ordering and dedup.
            var groups: [Double: [State]] = [:]
            for state in states { groups[state.score, default: []].append(state) }
            var seen: Set<String> = [], result: [State] = []
            for score in groups.keys.sorted(by: >) {
                let keyed = (groups[score] ?? []).map { (state: $0, key: $0.key) }.sorted { $0.key < $1.key }
                for entry in keyed where seen.insert(entry.key).inserted {
                    result.append(entry.state)
                    if result.count == width { return result }
                }
            }
            return result
        }
        beam = prune(beam)
        var finished: [State] = []
        let transitionLimit = (photos.count + moments.count) * 2 + 10
        for _ in 0..<transitionLimit {
            guard !beam.isEmpty else { break }
            var next: [State] = []
            for state in beam {
                if state.moment >= moments.count { finished.append(state); continue }
                let remaining = moments[state.moment].photos.filter { !state.used.contains($0) }
                let required = remaining.filter(mandatory.contains)
                let count = usedCount(state.moment, state)
                let range = bounds(state.moment, state)
                if count >= range.lower, required.isEmpty {
                    var advanced = state
                    advanced.moment += 1
                    next.append(advanced)
                }
                guard count < range.upper, !remaining.isEmpty else { continue }
                let placed = expand(state)
                next += placed
                if placed.isEmpty, let photo = required.first ?? (count < range.lower ? remaining.first : nil) {
                    next.append(whiteCard(state, photo: photo))
                }
            }
            beam = prune(next)
        }
        func finalScore(_ state: State) -> Double {
            var score = state.score
            // The last slide is what the post leaves behind: the owner marked a weak closer in
            // four ratings (the last, 6e1f30 c2 slide 8 "bad pic", had looks 2).
            if !context.exactSet, let last = state.steps.last?.photos.last, let triage = context.triage[last] {
                // A posed group or a selfie is a snapshot, not an ending: runs-i2a closed on a
                // line-up in the sea when the same moment had the waves at dusk.
                if (triage.visualValue ?? 3) <= 2 || triage.tags.contains("group") || triage.tags.contains("selfie") {
                    score -= PageScore.weakCloser
                }
            }
            guard let target = context.maxSlides else { return score }
            let count = state.steps.reduce(0) { $0 + ($1.pageID.flatMap { byID[$0]?.slideCount } ?? 1) }
            // The owner's slide count is a limit: one slide short is free, any slide over is costly.
            return score - PageScore.slideCountMiss * Double(max(0, target - count - 1))
                - PageScore.slideOverLimit * Double(max(0, count - target - state.overage))
        }
        // Every transition consumes a photo or advances a moment, so the dynamic guard is above
        // the longest path. White cards ensure even an empty catalogue has a complete result.
        let scoredFinished = finished.map { (state: $0, score: finalScore($0), key: $0.key) }
        func better(_ a: (state: State, score: Double, key: String), _ b: (state: State, score: Double, key: String)) -> Bool {
            a.score != b.score ? a.score > b.score : a.key < b.key
        }
        let ranked = (limit <= 1 ? scoredFinished.min(by: better).map { [$0] } ?? [] : scoredFinished.sorted(by: better)).map(\.state)
        // Paths that differ only in tuple order lay out identically; keep one of each layout.
        var seenLayouts = Set<String>()
        let best = ranked.filter { state in
            seenLayouts.insert(state.steps.map { step in
                (step.pageID ?? "white") + ":" + step.placed.map { "\($0.slotIndex)=\($0.assetID.rawValue)" }.sorted().joined(separator: ",")
                    + (step.pageID == nil ? step.photos.map(\.rawValue).joined() : "")
            }.joined(separator: "|")).inserted
        }.prefix(limit <= 1 ? 1 : limit * 3)
        guard !best.isEmpty else {
            var fallback = beam.first ?? initial
            for photo in photos where !fallback.used.contains(photo) { fallback = whiteCard(fallback, photo: photo) }
            let fallbackWarnings = fallback.steps.filter { $0.pageID == nil }.map {
                "\(id): \($0.photos[0].rawValue) fits no available page; white card"
            }
            return [Result(plan: materialize(fallback, plan: emptyPlan, pages: byID, context: layout),
                           score: finalScore(fallback), family: family, whiteCards: fallback.whiteCards,
                           warnings: warnings + fallbackWarnings)]
        }
        // Distinct beam paths can still materialize the same slides; keep one of each.
        var seenPlans = Set<Data>()
        let results: [Result] = best.map { state in
            var cardWarnings = state.steps.filter { $0.pageID == nil }.map {
                "\(id): \($0.photos[0].rawValue) fits no available page; white card"
            }
            if let planned = plannedCover, let cover = state.cover, cover != planned {
                cardWarnings.insert(plannedFits
                    ? "\(id): cover \(cover.rawValue) chosen over \(planned.rawValue); it makes a stronger carousel"
                    : "\(id): cover \(cover.rawValue) chosen because \(planned.rawValue) fits no cover page", at: 0)
            }
            return Result(plan: materialize(state, plan: emptyPlan, pages: byID, context: layout),
                          score: finalScore(state), family: family, whiteCards: state.whiteCards,
                          warnings: warnings + cardWarnings)
        }
        return Array(results.filter { result in
            let layout = result.plan.slides.flatMap { slide -> [String] in
                guard let placement = slide.placement else { return [] }
                return [placement.pageID] + (placement.slide?.elements ?? []).map { element in
                    let f = element.frame
                    return "\(element.assetID?.rawValue ?? "")@\(Int(f.x * 100)),\(Int(f.y * 100)),\(Int(f.width * 100))"
                }
            }
            return seenPlans.insert((try? JSONEncoder().encode(layout)) ?? Data()).inserted
        }.prefix(max(1, limit)))
    }

    /// Geometry, rather than catalogue id, identifies repeated authored pages.
    /// A close photo of a thing (food, a drink, a detail): it reads on one slide, never across two.
    /// True when two photos read as the same picture in sequence: the same kind (people, a
    /// detail or a view) in the same overall tone. The owner judges a post by whether its run of
    /// pictures is monotonous, not by how many are split across slides (2026-11-13).
    struct Feel {
        /// 0 people, 1 a detail, 2 a view.
        let kind: Int
        let color: ColorProfile?
        func matches(_ other: Feel) -> Bool {
            guard kind == other.kind, let x = color, let y = other.color else { return false }
            let dl = x.l - y.l, da = x.a - y.a, db = x.b - y.b
            return (dl * dl + da * da + db * db).squareRoot() < PageScore.sameToneDelta
        }
    }

    static func feel(_ id: AssetID, context: CompositionContext) -> Feel {
        let kind = context.features[id]?.faces.contains(where: { $0.box.height >= 0.04 }) == true ? 0
            : isDetail(id, context: context) ? 1 : 2
        return Feel(kind: kind, color: context.features[id]?.color)
    }

    /// The kind of picture: a detail, people, or a place.
    static func kind(_ id: AssetID, context: CompositionContext) -> Int {
        if isDetail(id, context: context) { return 2 }
        let triage = context.triage[id]
        let people = (triage?.people).map { $0 != "none" } ?? !(context.features[id]?.faces.isEmpty ?? true)
        return people || !Set(triage?.tags ?? []).isDisjoint(with: ["people", "group", "selfie", "portrait"]) ? 1 : 0
    }

    static func isDetail(_ id: AssetID, context: CompositionContext) -> Bool {
        let tags = Set(context.triage[id]?.tags ?? [])
        if !tags.isDisjoint(with: ["food", "drink", "detail"]) { return true }
        return SceneKinship.settings(context.features[id]).contains(.dining) && (context.features[id]?.faces.isEmpty ?? true)
    }

    /// True when a slide edge inside `frame` (whose x runs in slides: 0...slideCount) falls
    /// across a face or a prominent body of the photo placed there.
    static func seamCutsPerson(frame: UnitRect, crop: UnitRect, features: PhotoFeatures?) -> Bool {
        guard let features, frame.width > 0 else { return false }
        let seams = stride(from: ceil(frame.x + 1e-6), to: frame.x + frame.width - 1e-6, by: 1)
        return seams.contains { seam in
            CropPlanner.cutsPerson(atX: crop.x + (seam - frame.x) / frame.width * crop.width, features)
        }
    }

    private static func geometrySignature(_ page: DesignedSet) -> String {
        let frames = page.expandedSlots.map { slot in
            [slot.frame.x, slot.frame.y, slot.frame.width, slot.frame.height].map { String(Int(($0 / 0.02).rounded())) }.joined(separator: ",")
        }.sorted().joined(separator: ";")
        return "\(page.slideCount)|\(frames)|text:\(!(page.texts?.isEmpty ?? true))|frame:\(!(page.frames?.isEmpty ?? true))"
    }

    private static func materialize(_ state: State, plan initial: CarouselPlan, pages: [String: DesignedSet],
                                    context: LayoutContext) -> CarouselPlan {
        var plan = initial
        var titlePlaced = false, captions = 0
        for step in state.steps {
            var placed = step.placed
            let found = step.pageID.flatMap { pages[$0] }
            let band = found == nil ? edgeBand(step.photos[0], pages: pages, context: context) : nil
            if band != nil { placed = [.init(slotIndex: 0, assetID: step.photos[0], crop: UnitRect(x: 0, y: 0, width: 1, height: 1))] }
            guard let page = found ?? band else {
                var card = SlidePlan(primitive: .hero, mood: "", density: "quiet",
                                     photos: [.plain(step.photos[0])], decorations: [], stamps: [])
                var history: [String] = [], rng = SeededRandom(seed: context.seed)
                var rendered = [LayoutResolver.resolveSlide(card, index: plan.slides.count, plan: plan, context: context,
                                                            history: &history, rng: &rng)]
                if plan.slides.isEmpty {
                    TemplateVocabulary.addCoverTitleIfNeeded(to: &rendered, plan: plan, context: context)
                }
                card.placement = SlidePlacement(catalogueVersion: DesignedSet.schemaVersion, pageID: "white-card",
                                                runOffset: 0, runLength: 1, placed: [], slide: rendered[0])
                plan.slides.append(card)
                titlePlaced = true
                continue
            }
            var rendered = TemplateVocabulary.render(page: page, placed: placed, plan: plan, start: plan.slides.count,
                                                      context: context, titlePlaced: &titlePlaced, captionCount: &captions)
            if plan.slides.isEmpty {
                TemplateVocabulary.addCoverTitleIfNeeded(to: &rendered, plan: plan, context: context)
            }
            titlePlaced = true // Title layers on later pages never become story titles.
            let slots = page.expandedSlots
            for (offset, resolved) in rendered.enumerated() {
                let readingOrder = SlotAssignment.readingOrder(page)
                let ordered = context.keepOrder ? step.placed.sorted {
                    readingOrder.firstIndex(of: $0.slotIndex)! < readingOrder.firstIndex(of: $1.slotIndex)!
                } : placed
                let onSlide = ordered.filter {
                    let frame = slots[$0.slotIndex].frame
                    return Int(floor(frame.x + frame.width / 2)) == offset
                }.map(\.assetID)
                var photos = onSlide.map(PhotoElement.plain)
                if photos.isEmpty {
                    var reference = PhotoElement.plain(step.photos[0])
                    reference.role = "reference"
                    photos = [reference]
                } else {
                    for index in photos.indices {
                        photos[index].role = plan.slides.isEmpty
                            ? (photos[index].assetID == state.cover ? "hero" : "support")
                            : (index == 0 ? "hero" : "support")
                    }
                }
                let primitive: Primitive = photos.count <= 1 ? .hero : photos.count == 2 ? .asymmetricPair : .overlapCluster
                let placement = SlidePlacement(catalogueVersion: DesignedSet.schemaVersion, pageID: page.id,
                                               runOffset: offset, runLength: page.slideCount, placed: placed, slide: resolved)
                plan.slides.append(SlidePlan(primitive: primitive, mood: "", density: "balanced", photos: photos,
                                             decorations: [], stamps: [], placement: placement))
            }
        }
        Look.finish(&plan, context: context)
        return plan
    }

    /// In an edge-to-edge option, a wide photo that can neither fill a slide nor cross a seam
    /// (a group standing shoulder to shoulder) runs the full width of its slide, whole.
    private static func edgeBand(_ id: AssetID, pages: [String: DesignedSet], context: LayoutContext) -> DesignedSet? {
        guard let edge = pages.values.first(where: { $0.familyID == edgeFamily && $0.slideCount == 1 }),
              let record = context.photos[id], record.pixelHeight > 0 else { return nil }
        let photoAspect = Double(record.pixelWidth) / Double(record.pixelHeight)
        let slideAspect = edge.expandedSlots.first.map { $0.aspect } ?? 0.8
        guard photoAspect > slideAspect + 0.05 else { return nil }
        let height = slideAspect / photoAspect
        return DesignedSet(id: "ak14-edge-band", sourceRef: edge.sourceRef, aspect: edge.aspect, slideCount: 1,
                           background: edge.background,
                           slots: [.init(frame: UnitRect(x: 0, y: (1 - height) / 2, width: 1, height: height),
                                         aspect: photoAspect, z: 0, crossesSeam: false, roleHint: "hero")],
                           texts: [], family: edgeFamily, pageIndex: 0, pageRole: "statement", coverCapable: true)
    }
}
