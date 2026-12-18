import Foundation

enum Lyrics {
    static func plain(_ raw: String) -> String { raw }
    static func clean(_ raw: String?) -> String? { raw }
}
