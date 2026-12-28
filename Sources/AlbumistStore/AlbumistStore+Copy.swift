import Foundation

extension AlbumistStore {
    /// Writes the whole database, as it is at this moment, into a new file at `url`: for work that must not touch this one (the big
    /// self-test tries edits on it, E30-164). This one is only read, also while others read and write it. Throws when something is at
    /// `url` already or the disk is full. Who asks for the copy deletes it.
    public func copy(to url: URL) throws {
        try db.execute("VACUUM INTO ?", [.text(url.path)])
    }
}
