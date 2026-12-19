import Foundation
import MapKit

struct FootprintCityCoordinate: Codable, Equatable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double
}

enum FootprintCoordinateCache {
    static func load(forKey key: String, defaults: UserDefaults = .standard) -> [String: FootprintCityCoordinate] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: FootprintCityCoordinate].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func save(_ cache: [String: FootprintCityCoordinate], forKey key: String, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        defaults.set(data, forKey: key)
    }
}

@MainActor
final class FootprintCityCoordinateResolver {
    static let shared = FootprintCityCoordinateResolver()

    private let cacheKey = "FootprintCityCoordinateResolver.cache.v1"
    private var cache: [String: FootprintCityCoordinate]

    private init(defaults: UserDefaults = .standard) {
        cache = FootprintCoordinateCache.load(forKey: cacheKey, defaults: defaults)
    }

    func coordinates(for cityNames: [String]) async -> [String: FootprintCityCoordinate] {
        let names = Array(Set(cityNames.compactMap(FootprintTextNormalizer.nonEmptyTrimmed))).sorted()
        let missing = names.filter { cache[$0] == nil }
        guard !missing.isEmpty else {
            return cache.filter { names.contains($0.key) }
        }

        // Resolve each missing city in parallel. `resolve(_:)` is nonisolated
        // so its `MKLocalSearch` await does not serialize on the main actor.
        // The group collector re-enters `@MainActor` to write results into
        // `cache`, keeping the dictionary single-writer.
        let resolved = await withTaskGroup(
            of: (String, FootprintCityCoordinate?).self
        ) { group in
            for name in missing {
                group.addTask {
                    let coordinate = await self.resolve(name)
                    return (name, coordinate)
                }
            }
            var collected: [String: FootprintCityCoordinate] = [:]
            for await (name, coordinate) in group {
                if let coordinate {
                    self.cache[name] = coordinate
                    collected[name] = coordinate
                }
            }
            return collected
        }
        if !resolved.isEmpty {
            FootprintCoordinateCache.save(cache, forKey: cacheKey)
        }
        return cache.filter { names.contains($0.key) }
    }

    /// `nonisolated` so parallel `withTaskGroup` children can run their
    /// `MKLocalSearch` await off the main actor. The class owns the
    /// single-writer cache; this method must not touch `self.cache`.
    private nonisolated func resolve(_ name: String) async -> FootprintCityCoordinate? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.resultTypes = .address
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard let mapItem = response.mapItems.first else { return nil }
            let coordinate = mapItem.bsCoordinate
            return FootprintCityCoordinate(
                name: name,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        } catch {
            return nil
        }
    }
}
