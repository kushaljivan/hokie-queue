import Foundation
import HokieQueueCore

enum AppConfig {
    /// Supabase client from this bundle's Info.plist (SUPABASE_URL / SUPABASE_ANON_KEY), or nil if unset.
    static func makeAPI(bundle: Bundle = .main) -> QueueAPI? {
        let info = bundle.infoDictionary
        guard let urlString = info?["SUPABASE_URL"] as? String, let url = URL(string: urlString),
              let key = info?["SUPABASE_ANON_KEY"] as? String, !key.isEmpty else { return nil }
        return QueueAPI(config: SupabaseConfig(url: url, anonKey: key))
    }
}

/// `hokiequeue://spot/<id>`: opens the Now tab on that spot (or hall).
enum DeepLink {
    static let scheme = "hokiequeue"

    static func url(spotId: String) -> URL {
        var c = URLComponents()
        c.scheme = scheme; c.host = "spot"; c.path = "/" + spotId
        return c.url ?? URL(string: "\(scheme)://")!
    }

    static func spotId(from url: URL) -> String? {
        guard url.scheme == scheme, url.host == "spot" else { return nil }
        let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return id.isEmpty ? nil : id
    }
}
