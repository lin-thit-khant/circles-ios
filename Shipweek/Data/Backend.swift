import Foundation
import Supabase

/// Reads SUPABASE_URL and SUPABASE_ANON_KEY from Info.plist, which gets them
/// from Config/Secrets.xcconfig (not committed).
enum Backend {
    static let client: SupabaseClient = {
        guard
            let urlString = Bundle.main.object(forInfoDictionaryKey: "SupabaseURL") as? String,
            let url = URL(string: urlString),
            let key = Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String,
            !key.isEmpty
        else {
            fatalError("Set SUPABASE_URL and SUPABASE_ANON_KEY in Config/Secrets.xcconfig")
        }
        return SupabaseClient(supabaseURL: url, supabaseKey: key)
    }()
}
