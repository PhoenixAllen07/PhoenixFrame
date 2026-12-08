import Foundation

struct FrameWeather: Equatable {
    let temperature: Int
    let code: Int
    let updated: Date

    var icon: String {
        switch code {
        case 0: return "sun.max"
        case 1...2: return "cloud.sun"
        case 3: return "cloud"
        case 45, 48: return "cloud.fog"
        case 71...77, 85...86: return "cloud.snow"
        case 95...99: return "cloud.bolt.rain"
        default: return "cloud.rain"
        }
    }

    static func fetch(latitude: Double, longitude: Double) async throws -> FrameWeather {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            .init(name: "latitude", value: String(latitude)), .init(name: "longitude", value: String(longitude)),
            .init(name: "current", value: "temperature_2m,weather_code"), .init(name: "temperature_unit", value: "fahrenheit")
        ]
        let (data, response) = try await URLSession.shared.data(from: components.url!)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Response: Decodable {
            struct Current: Decodable { let temperature_2m: Double; let weather_code: Int }
            let current: Current
        }
        let current = try JSONDecoder().decode(Response.self, from: data).current
        guard current.temperature_2m.isFinite, abs(current.temperature_2m) < 500 else { throw URLError(.cannotDecodeContentData) }
        return FrameWeather(temperature: Int(current.temperature_2m.rounded()), code: current.weather_code, updated: Date())
    }
}
