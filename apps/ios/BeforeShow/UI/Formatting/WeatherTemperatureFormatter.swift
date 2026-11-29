import Foundation

/// Weather degrees in the reader's unit: Fahrenheit in US regions or when chosen in Settings, else Celsius.
enum WeatherTemperatureFormatter {
    static func degrees(_ celsius: Int, locale: Locale = .autoupdatingCurrent) -> Int {
        let unit = UnitTemperature(forLocale: locale, usage: .weather)
        return Int(Measurement(value: Double(celsius), unit: UnitTemperature.celsius).converted(to: unit).value.rounded())
    }

    /// "26°" — the unit is implied by the reader's region.
    static func text(_ celsius: Int, locale: Locale = .autoupdatingCurrent) -> String {
        "\(degrees(celsius, locale: locale))°"
    }

    /// "26°C" / "79°F", for sentences that name the unit.
    static func textWithUnit(_ celsius: Int, locale: Locale = .autoupdatingCurrent) -> String {
        "\(degrees(celsius, locale: locale))\(UnitTemperature(forLocale: locale, usage: .weather).symbol)"
    }
}
