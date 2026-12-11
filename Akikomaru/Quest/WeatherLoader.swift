import Combine
import Foundation

@MainActor
final class WeatherLoader: ObservableObject {
    @Published private(set) var forecast: WeatherForecast?
    @Published private(set) var lastFailed = false

    private let store: WeatherStore
    private var isRefreshing = false

    init(directory: URL) {
        store = WeatherStore(directory: directory)
        forecast = store.load()
    }

    func refreshIfNeeded(now: Date = Date()) async {
        guard !isRefreshing, WeatherAPI.shouldRefresh(last: forecast?.fetchedAt, now: now) else { return }
        guard let url = WeatherAPI.forecastURL() else {
            lastFailed = true
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let request = URLRequest(url: url, timeoutInterval: 10)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let updated = try WeatherForecast.decode(data, fetchedAt: Date())
            guard !updated.hours.isEmpty else { throw URLError(.cannotParseResponse) }
            forecast = updated
            lastFailed = false
            // 保存に失敗しても、取れた予報はそのまま出す（次に開いたときに古い予報が出るだけ）
            try? store.save(updated)
        } catch {
            lastFailed = true
        }
    }
}
