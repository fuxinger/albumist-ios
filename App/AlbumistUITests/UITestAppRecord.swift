import Foundation

/// The app's own record of a UI run (`-AlbumistUITestProgressLog <path>`, `ProgressLineLog` in
/// the app): a file in the runner's temporary folder, which the simulator's app writes to. Its
/// marks ("# <seconds since 1970> <what>") say what the app saw of a gesture the screen does not
/// show: the grid's pinches and drags (`PhotoGridUITests`), the photo view's swipes
/// (`AlbumistFlowUITests`, "viewer gesture …").
enum UITestAppRecord {
    /// One mark: when the app wrote it (seconds since 1970, the app's clock) and what it says.
    struct Mark {
        var time: Double
        var text: String
    }

    /// The marks of the record at `path` since `since` that begin with `prefix`, in the order the
    /// app wrote them. Nil without a record.
    static func marks(at path: String, since: Date, prefix: String) -> [Mark]? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return text.split(separator: "\n").compactMap { row -> Mark? in
            let fields = row.split(separator: " ", maxSplits: 2).map(String.init)
            guard fields.count == 3, fields[0] == "#", let time = Double(fields[1]), time >= since.timeIntervalSince1970,
                  fields[2].hasPrefix(prefix) else { return nil }
            return Mark(time: time, text: fields[2])
        }
    }
}
