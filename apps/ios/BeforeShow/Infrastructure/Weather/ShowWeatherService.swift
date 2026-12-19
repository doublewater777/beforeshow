import Foundation
import CoreLocation
import WeatherKit

private final class ShowWeatherCacheBox: @unchecked Sendable {
    let dto: ShowWeatherDTO
    let expiresAt: Date

    init(dto: ShowWeatherDTO, ttlSeconds: TimeInterval = 1800) {
        self.dto = dto
        self.expiresAt = Date().addingTimeInterval(ttlSeconds)
    }

    var isExpired: Bool {
        Date() > expiresAt
    }
}

/// One WeatherKit answer for a place, reused for every day of the same show.
private final class ShowWeatherRawBox: @unchecked Sendable {
    let daily: [RawDayForecast]
    let hourly: [RawHourForecast]
    let timeZone: TimeZone?
    let expiresAt = Date().addingTimeInterval(1800)

    init(daily: [RawDayForecast], hourly: [RawHourForecast], timeZone: TimeZone?) {
        self.daily = daily
        self.hourly = hourly
        self.timeZone = timeZone
    }
}

final class LiveShowWeatherService: @unchecked Sendable {
    static let shared = LiveShowWeatherService()

    private let cache = NSCache<NSString, ShowWeatherCacheBox>()
    private let rawCache = NSCache<NSString, ShowWeatherRawBox>()
    private let geocoder = CLGeocoder()
    private let policy = ShowWeatherAtmospherePolicy()

    init() {}

    func cachedWeather(for showID: UUID) -> ShowWeatherDTO? {
        guard let box = cache.object(forKey: showID.uuidString as NSString), !box.isExpired else {
            return nil
        }
        return box.dto
    }

    @MainActor
    func fetchWeather(for show: Show) async throws -> ShowWeatherDTO {
        if let cached = cachedWeather(for: show.id) {
            return cached
        }
        let days = try await fetchWeatherDays(for: show)
        let relevant = ShowWeatherDays.relevantIndex(of: days, now: Date())
        guard let dto = days.indices.contains(relevant) ? days[relevant].weather ?? days.compactMap(\.weather).first : nil else {
            throw ShowWeatherError.forecastUnavailable
        }
        // A multi-day show moves on to its next day at the venue's midnight, whatever the TTL says.
        var venueCalendar = Calendar(identifier: .gregorian)
        venueCalendar.timeZone = days[relevant].timeZone
        let midnight = venueCalendar.date(byAdding: .day, value: 1, to: venueCalendar.startOfDay(for: Date()))
        let ttl = min(1800, midnight.map { $0.timeIntervalSinceNow } ?? 1800)
        cache.setObject(ShowWeatherCacheBox(dto: dto, ttlSeconds: days.count > 1 ? ttl : 1800), forKey: show.id.uuidString as NSString)
        return dto
    }

    @MainActor
    func fetchWeatherDays(for show: Show) async throws -> [ShowWeatherDay] {
        let raw = try await rawForecast(for: show)
        try Task.checkCancellation()

        let eventCalendar = try policy.weatherCalendar(
            timing: show.timingFields, locationTimeZone: raw.timeZone, fallback: .current
        )
        let venueEnv = ShowWeatherAtmospherePolicy.resolveVenueEnvironment(
            name: show.name,
            venueName: show.venueName,
            venueAddress: show.venueAddress
        )
        let now = Date()
        return ShowWeatherDays.slots(timing: show.timingFields, calendar: eventCalendar).enumerated().map { offset, slot in
            // A day the forecast doesn't reach yet stays in the list without weather.
            let dto = try? policy.resolveForecast(
                for: show.id,
                showDate: slot.date,
                showStartTime: slot.start,
                showEndTime: slot.end,
                calendar: eventCalendar,
                dailyForecasts: raw.daily,
                hourlyForecasts: raw.hourly,
                venueEnvironment: venueEnv,
                now: now
            )
            return ShowWeatherDay(index: offset + 1, date: slot.date, weather: dto, timeZone: eventCalendar.timeZone, start: slot.start, end: slot.end)
        }
    }

    @MainActor
    private func rawForecast(for show: Show) async throws -> ShowWeatherRawBox {
        let key = show.id.uuidString as NSString
        if let cached = rawCache.object(forKey: key), Date() < cached.expiresAt {
            return cached
        }
        try Task.checkCancellation()

        // 1. 地理编码场地地址或城市
        let placemark = try await resolveLocation(city: show.city, venueName: show.venueName, venueAddress: show.venueAddress)
        guard let location = placemark.location else { throw ShowWeatherError.locationUnavailable }

        try Task.checkCancellation()

        // 2. WeatherKit 数据获取
        let weather = try await WeatherService.shared.weather(for: location)

        // 3. 提取 Raw Daily & Hourly Forecast
        let rawDaily = weather.dailyForecast.map { day in
            RawDayForecast(
                date: day.date,
                highCelsius: Int(round(day.highTemperature.converted(to: .celsius).value)),
                lowCelsius: Int(round(day.lowTemperature.converted(to: .celsius).value)),
                condition: mapCondition(from: day.condition),
                conditionDescription: day.condition.description,
                sunsetTime: day.sun.sunset,
                precipitationChance: day.precipitationChance,
                uvIndex: day.uvIndex.value
            )
        }
        let rawHourly = weather.hourlyForecast.map { hour in
            RawHourForecast(
                date: hour.date,
                temperatureCelsius: Int(round(hour.temperature.converted(to: .celsius).value)),
                apparentTemperatureCelsius: Int(round(hour.apparentTemperature.converted(to: .celsius).value)),
                condition: mapCondition(from: hour.condition),
                uvIndex: hour.uvIndex.value,
                windSpeedMps: Int(round(hour.wind.speed.converted(to: .metersPerSecond).value)),
                windDirectionDescription: hour.wind.compassDirection.description,
                precipitationChance: hour.precipitationChance,
                conditionDescription: hour.condition.description
            )
        }
        let box = ShowWeatherRawBox(daily: rawDaily, hourly: rawHourly, timeZone: placemark.timeZone)
        rawCache.setObject(box, forKey: key)
        return box
    }

    private func resolveLocation(city: String?, venueName: String?, venueAddress: String?) async throws -> CLPlacemark {
        let queryParts = [city, venueName, venueAddress].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !queryParts.isEmpty else {
            throw ShowWeatherError.locationUnavailable
        }
        let query = queryParts.joined(separator: " ")
        let placemarks = try await geocoder.geocodeAddressString(query)
        guard let placemark = placemarks.first, placemark.location != nil else {
            throw ShowWeatherError.locationUnavailable
        }
        return placemark
    }

    private func mapCondition(from weatherCondition: WeatherKit.WeatherCondition) -> ShowWeatherCondition {
        switch weatherCondition {
        case .clear: return .clear
        case .mostlyClear, .partlyCloudy: return .partlyCloudy
        case .cloudy, .mostlyCloudy: return .cloudy
        case .rain, .drizzle: return .rain
        case .heavyRain, .isolatedThunderstorms, .thunderstorms: return .heavyRain
        case .windy, .breezy: return .windy
        default: return .clear
        }
    }
}
