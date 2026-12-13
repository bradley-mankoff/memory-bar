import Foundation

/// The Wanted file, `~/.local/state/bars/memory-bar.wanted`. The Factory's
/// status page renews it while its Memory page is open and memory-bar only
/// reads it, so its modification time alone says whether someone is
/// looking from there.
public enum WantedFile {
    /// The Wanted file in the folder the three bars share.
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/state/bars", isDirectory: true)
            .appendingPathComponent("memory-bar.wanted")
    }

    /// The file's modification time, or nil when the file is missing or
    /// unreadable, which means nobody is looking from the status page.
    public static func modificationTime(at url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
