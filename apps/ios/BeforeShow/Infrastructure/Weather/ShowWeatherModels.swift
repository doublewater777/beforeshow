import Foundation
import SwiftUI

enum ShowWeatherCondition: String, Codable, Sendable, CaseIterable {
    case clear
    case sunset
    case partlyCloudy
    case cloudy
    case rain
    case heavyRain
    case coldNight
    case windy

    var systemSymbolName: String {
        switch self {
        case .clear: return "sun.max.fill"
        case .sunset: return "sunset.fill"
        case .partlyCloudy: return "cloud.sun.fill"
        case .cloudy: return "cloud.fill"
        case .rain: return "cloud.rain.fill"
        case .heavyRain: return "cloud.heavyrain.fill"
        case .coldNight: return "moon.stars.fill"
        case .windy: return "wind"
        }
    }
}

enum WeatherAtmosphereTone: String, Codable, Sendable, CaseIterable {
    case sunsetGold
    case rainBlue
    case coldNightIndigo
    case neutral

    var primaryTint: Color {
        switch self {
        case .sunsetGold:
            return Color(red: 255/255, green: 180/255, blue: 90/255)
        case .rainBlue:
            return Color(red: 100/255, green: 170/255, blue: 255/255)
        case .coldNightIndigo:
            return Color(red: 160/255, green: 180/255, blue: 255/255)
        case .neutral:
            return Color.white.opacity(0.85)
        }
    }
}

struct ShowWeatherHourlyDTO: Codable, Sendable, Identifiable, Equatable {
    var id: String { "\(time.timeIntervalSince1970)" }
    let time: Date
    let temperatureCelsius: Int
    let condition: ShowWeatherCondition
    var milestoneLabel: String? = nil
    var precipitationProbability: Double? = nil
}

struct ShowWeatherPackingItemDTO: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let emoji: String
    let title: String
    let subtitle: String
}

struct ShowWeatherDTO: Codable, Sendable, Equatable {
    let showID: UUID
    var fetchedAt: Date = Date()
    var timeZoneIdentifier: String? = nil
    var forecastTime: Date? = nil
    let temperatureCelsius: Int
    let highCelsius: Int
    let lowCelsius: Int
    let condition: ShowWeatherCondition
    let conditionDescription: String
    let summaryCallout: String
    let hourly: [ShowWeatherHourlyDTO]
    let precipitationProbability: Double
    var showPeriodPrecipitationProbability: Double? = nil
    let sunsetTime: Date?
    let uvIndex: Int
    let feelsLikeCelsius: Int
    let windDescription: String
    let packingList: [ShowWeatherPackingItemDTO]
    let tone: WeatherAtmosphereTone
}

enum ShowWeatherError: LocalizedError, Equatable, Sendable {
    case locationUnavailable
    case forecastUnavailable
    case timeZoneUnavailable

    var errorDescription: String? {
        switch self {
        case .locationUnavailable:
            return BSLocalization.text("无法定位演出场地")
        case .forecastUnavailable:
            return BSLocalization.text("暂时无法获取演出当天的天气预报")
        case .timeZoneUnavailable:
            return BSLocalization.text("暂时无法确定演出地时区，请稍后重试")
        }
    }
}

struct RawDayForecast: Sendable {
    let date: Date
    let highCelsius: Int
    let lowCelsius: Int
    let condition: ShowWeatherCondition
    let conditionDescription: String
    let sunsetTime: Date?
    let precipitationChance: Double
    let uvIndex: Int
}

struct RawHourForecast: Sendable {
    let date: Date
    let temperatureCelsius: Int
    let apparentTemperatureCelsius: Int
    let condition: ShowWeatherCondition
    let uvIndex: Int
    let windSpeedMps: Int
    let windDirectionDescription: String
    var precipitationChance: Double? = nil
    var conditionDescription: String? = nil
}
