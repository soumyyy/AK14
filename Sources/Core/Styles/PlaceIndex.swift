import Foundation

/// Names the town a photo was taken in from a bundled city list. Nothing leaves the device.
public struct PlaceIndex: Sendable {
    public struct Place: Sendable, Equatable {
        public let town: String, region: String, country: String
        /// Where the town is and how many live there, for folding a suburb into its city.
        public var centre: GeoPoint?, population = 0.0
        public init(town: String, region: String, country: String, centre: GeoPoint? = nil, population: Double = 0) {
            self.town = town; self.region = region; self.country = country; self.centre = centre; self.population = population
        }
    }
    private struct City: Sendable { let place: Place, latitude: Double, longitude: Double, population: Double }
    /// Cities bucketed by whole degree, so a lookup reads nine small buckets.
    private let grid: [Int: [City]]

    public static let shared = PlaceIndex()

    public init() {
        guard let url = Bundle.module.url(forResource: "cities", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { grid = [:]; return }
        var grid: [Int: [City]] = [:]
        for line in text.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count == 6, let lat = Double(f[1]), let lon = Double(f[2]) else { continue }
            let city = City(place: Place(town: String(f[0]), region: String(f[4]), country: String(f[5]), centre: GeoPoint(latitude: lat, longitude: lon), population: Double(f[3]) ?? 15_000),
                            latitude: lat, longitude: lon, population: Double(f[3]) ?? 15_000)
            grid[Self.key(Int(lat.rounded(.down)), Int(lon.rounded(.down))), default: []].append(city)
        }
        self.grid = grid
    }

    private static func key(_ lat: Int, _ lon: Int) -> Int { (lat + 90) * 1000 + (lon + 180) }

    /// The town people would say they were in.
    /// Works like gravity, so a city wins over the suburb or airport town beside it but not over a hill
    /// station an hour away.
    public func place(near point: GeoPoint, within kilometres: Double = 35) -> Place? {
        let lat = Int(point.latitude.rounded(.down)), lon = Int(point.longitude.rounded(.down))
        var best: (score: Double, place: Place)?
        for dLat in -1...1 { for dLon in -1...1 {
            for city in grid[Self.key(lat + dLat, lon + dLon)] ?? [] {
                let distance = Self.kilometres(point, GeoPoint(latitude: city.latitude, longitude: city.longitude))
                guard distance <= kilometres else { continue }
                let score = pow(max(city.population, 5_000), 0.55) / pow(distance + 4, 2)
                if best == nil || score > best!.score { best = (score, city.place) }
            }
        } }
        return best?.place
    }

    /// People say "Kochi", not the name of the suburb they happened to stand in. A town close to a much bigger one
    /// that is also in the story takes the bigger one's name.
    public static func folded(_ places: [AssetID: Place]) -> [AssetID: Place] {
        var cities: [String: Place] = [:]
        for place in places.values { cities[place.town] = place }
        var into: [String: Place] = [:]
        for small in cities.values {
            let near = cities.values.filter { big in
                guard let a = small.centre, let b = big.centre, big.population > small.population * 3 else { return false }
                return kilometres(a, b) <= 35
            }
            into[small.town] = near.max { $0.population == $1.population ? $0.town > $1.town : $0.population < $1.population }
        }
        return places.mapValues { into[$0.town] ?? $0 }
    }

    public static func kilometres(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let r = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * r, dLon = (b.longitude - a.longitude) * r
        let h = pow(sin(dLat / 2), 2) + cos(a.latitude * r) * cos(b.latitude * r) * pow(sin(dLon / 2), 2)
        return 12_742 * asin(min(1, sqrt(h)))
    }
}
