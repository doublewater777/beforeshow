import CoreLocation
import MapKit

struct AddressSuggestion: Identifiable, Equatable {
    let id: String
    let name: String
    let address: String
    let district: String

    var subtitle: String {
        let parts = [district, address]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    var fillText: String {
        MapKitAddressFormatter.displayAddress(
            name: name,
            address: address,
            district: district
        )
    }
}

enum VenueAddressSearchPolicy {
    static func shouldApplyResults(
        revision: Int,
        currentRevision: Int,
        taskIsCancelled: Bool
    ) -> Bool {
        !taskIsCancelled && revision == currentRevision
    }
}

@MainActor
protocol AddressSuggestionProviding: Sendable {
    func suggestions(for query: String, city: String?) async throws -> [AddressSuggestion]
}

enum MapKitAddressFormatter {
    static func displayAddress(name: String, address: String, district: String) -> String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDistrict = district.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedAddress.isEmpty {
            if trimmedAddress.contains("市") || trimmedAddress.contains("区") || trimmedAddress.contains("县") {
                return trimmedAddress
            }
            if !trimmedDistrict.isEmpty {
                return "\(trimmedDistrict)\(trimmedAddress)"
            }
            if !trimmedName.isEmpty, !trimmedAddress.contains(trimmedName) {
                return "\(trimmedName) \(trimmedAddress)"
            }
            return trimmedAddress
        }

        if !trimmedDistrict.isEmpty {
            return trimmedName.isEmpty ? trimmedDistrict : "\(trimmedName) \(trimmedDistrict)"
        }

        return trimmedName
    }

    static func displayAddress(for mapItem: MKMapItem) -> String {
        let address = mapItem.bsFullAddress
            ?? mapItem.name
            ?? ""
        return address.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct MapKitAddressSuggestionProvider: AddressSuggestionProviding {
    func suggestions(for query: String, city: String?) async throws -> [AddressSuggestion] {
        let keywords = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard keywords.count >= 2 else { return [] }

        let request = MKLocalSearch.Request()
        if let city = city?.trimmingCharacters(in: .whitespacesAndNewlines),
           !city.isEmpty,
           !keywords.contains(city) {
            request.naturalLanguageQuery = "\(city) \(keywords)"
        } else {
            request.naturalLanguageQuery = keywords
        }
        request.resultTypes = [.address, .pointOfInterest]

        let response = try await MKLocalSearch(request: request).start()
        var seen = Set<String>()
        return response.mapItems
            .compactMap(AddressSuggestion.init(mapItem:))
            .filter { suggestion in
                guard suggestion.fillText.count >= 2 else { return false }
                return seen.insert(suggestion.fillText).inserted
            }
            .prefix(6)
            .map { $0 }
    }
}

private extension AddressSuggestion {
    init?(mapItem: MKMapItem) {
        let name = (mapItem.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let district = (mapItem.bsCityName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let address = MapKitAddressFormatter.displayAddress(for: mapItem)

        guard !name.isEmpty || !district.isEmpty || !address.isEmpty else {
            return nil
        }

        let identifier = [
            name,
            district,
            address,
            "\(mapItem.bsCoordinate.latitude)",
            "\(mapItem.bsCoordinate.longitude)"
        ].joined(separator: "|")

        self.init(
            id: identifier,
            name: name.isEmpty ? district : name,
            address: address,
            district: address.contains(district) ? "" : district
        )
    }
}
