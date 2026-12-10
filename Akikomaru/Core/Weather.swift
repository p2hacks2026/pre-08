import Foundation

struct HourlyWeather: Codable, Equatable {
    let time: Date
    let temperature: Double?
    let code: Int?
    let precipitationProbability: Int?
}

struct WeatherForecast: Codable, Equatable {
    let fetchedAt: Date
    let hours: [HourlyWeather]

    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [Int]
            let temperature2m: [Double?]
            let weatherCode: [Int?]
            let precipitationProbability: [Int?]

            enum CodingKeys: String, CodingKey {
                case time
                case temperature2m = "temperature_2m"
                case weatherCode = "weather_code"
                case precipitationProbability = "precipitation_probability"
            }
        }

        let hourly: Hourly
    }

    static func decode(_ data: Data, fetchedAt: Date) throws -> WeatherForecast {
        let hourly = try JSONDecoder().decode(Response.self, from: data).hourly
        let count = min(hourly.time.count, hourly.temperature2m.count,
                        hourly.weatherCode.count, hourly.precipitationProbability.count)
        let hours = (0..<count).map { index in
            HourlyWeather(time: Date(timeIntervalSince1970: TimeInterval(hourly.time[index])),
                          temperature: hourly.temperature2m[index],
                          code: hourly.weatherCode[index],
                          precipitationProbability: hourly.precipitationProbability[index])
        }
        return WeatherForecast(fetchedAt: fetchedAt, hours: hours)
    }

    func upcoming(from now: Date, count: Int = 5) -> [HourlyWeather] {
        Array(hours.lazy.filter { now < $0.time.addingTimeInterval(3600) }.prefix(max(0, count)))
    }
}

enum WeatherCode {
    static func label(_ code: Int?) -> String { description(for: code).label }
    static func symbol(_ code: Int?) -> String { description(for: code).symbol }

    private static func description(for code: Int?) -> (label: String, symbol: String) {
        guard let code else { return ("—", "questionmark") }
        switch code {
        case 0: return ("快晴", "sun.max")
        case 1: return ("晴れ", "sun.max")
        case 2: return ("くもり時々晴れ", "cloud.sun")
        case 3: return ("くもり", "cloud")
        case 45, 48: return ("霧", "cloud.fog")
        case 51, 53, 55: return ("霧雨", "cloud.drizzle")
        case 56, 57: return ("着氷性の霧雨", "cloud.sleet")
        case 61: return ("弱い雨", "cloud.rain")
        case 63: return ("雨", "cloud.rain")
        case 65: return ("強い雨", "cloud.heavyrain")
        case 66, 67: return ("着氷性の雨", "cloud.sleet")
        case 71: return ("弱い雪", "cloud.snow")
        case 73: return ("雪", "cloud.snow")
        case 75: return ("強い雪", "cloud.snow")
        case 77: return ("霧雪", "cloud.snow")
        case 80, 81: return ("にわか雨", "cloud.rain")
        case 82: return ("にわか雨", "cloud.heavyrain")
        case 85, 86: return ("にわか雪", "cloud.snow")
        case 95: return ("雷雨", "cloud.bolt.rain")
        case 96, 99: return ("ひょうを伴う雷雨", "cloud.bolt.rain")
        default: return ("—", "questionmark")
        }
    }
}

struct WeatherStore {
    private let file: JSONStore<WeatherForecast>

    init(directory: URL) {
        file = JSONStore(directory: directory, filename: "weather.json")
    }

    func load() -> WeatherForecast? { try? file.load() }

    func save(_ forecast: WeatherForecast) throws {
        try file.save(forecast)
    }
}

enum WeatherAPI {
    static func shouldRefresh(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= 30 * 60
    }

    static func forecastURL() -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.open-meteo.com"
        components.path = "/v1/forecast"
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(Rules.Attendance.latitude)),
            URLQueryItem(name: "longitude", value: String(Rules.Attendance.longitude)),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability"),
            URLQueryItem(name: "timezone", value: "Asia/Tokyo"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "forecast_hours", value: "6")
        ]
        return components.url
    }
}
