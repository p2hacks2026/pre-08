import Foundation
import XCTest
@testable import AkikomaruCore

final class WeatherTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 36_000)

    func testDecodePreservesNullsAndUsesShortestArray() throws {
        let data = Data("""
        {"hourly": {
            "time": [36000, 39600, 43200, 46800],
            "temperature_2m": [3.4, null, 5.2],
            "weather_code": [null, 61, 0, 3],
            "precipitation_probability": [40, null]
        }}
        """.utf8)

        let forecast = try WeatherForecast.decode(data, fetchedAt: start)
        XCTAssertEqual(forecast, WeatherForecast(fetchedAt: start, hours: [
            HourlyWeather(time: start, temperature: 3.4, code: nil, precipitationProbability: 40),
            HourlyWeather(time: start.addingTimeInterval(3600), temperature: nil,
                          code: 61, precipitationProbability: nil)
        ]))
    }

    func testWeatherCodeLabelsAndSymbols() {
        XCTAssertEqual(WeatherCode.label(0), "快晴")
        XCTAssertEqual(WeatherCode.symbol(0), "sun.max")
        XCTAssertEqual(WeatherCode.label(48), "霧")
        XCTAssertEqual(WeatherCode.symbol(65), "cloud.heavyrain")
        XCTAssertEqual(WeatherCode.label(99), "ひょうを伴う雷雨")
        XCTAssertEqual(WeatherCode.symbol(99), "cloud.bolt.rain")
        XCTAssertEqual(WeatherCode.label(nil), "—")
        XCTAssertEqual(WeatherCode.symbol(100), "questionmark")
    }

    func testUpcomingIncludesCurrentHourUntilNextHour() {
        let hours = (0..<6).map { offset in
            HourlyWeather(time: start.addingTimeInterval(TimeInterval(offset * 3600)),
                          temperature: nil, code: nil, precipitationProbability: nil)
        }
        let forecast = WeatherForecast(fetchedAt: start, hours: hours)

        XCTAssertEqual(forecast.upcoming(from: start), Array(hours.prefix(5)))
        XCTAssertEqual(forecast.upcoming(from: start.addingTimeInterval(3599), count: 1), [hours[0]])
        XCTAssertEqual(forecast.upcoming(from: start.addingTimeInterval(3600)), Array(hours.dropFirst()))
        XCTAssertEqual(forecast.upcoming(from: start.addingTimeInterval(-1), count: 1), [hours[0]])
        XCTAssertTrue(forecast.upcoming(from: start.addingTimeInterval(6 * 3600)).isEmpty)
        XCTAssertTrue(forecast.upcoming(from: start, count: 0).isEmpty)
    }

    func testShouldRefreshAtThirtyMinutes() {
        XCTAssertTrue(WeatherAPI.shouldRefresh(last: nil, now: start))
        XCTAssertFalse(WeatherAPI.shouldRefresh(last: start, now: start.addingTimeInterval(29 * 60)))
        XCTAssertTrue(WeatherAPI.shouldRefresh(last: start, now: start.addingTimeInterval(30 * 60)))
    }

    func testWeatherStoreRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WeatherStore(directory: directory)
        let forecast = WeatherForecast(fetchedAt: start, hours: [
            HourlyWeather(time: start, temperature: -3.5, code: 71, precipitationProbability: nil)
        ])

        XCTAssertNil(store.load())
        try store.save(forecast)
        XCTAssertEqual(WeatherStore(directory: directory).load(), forecast)
    }
}
