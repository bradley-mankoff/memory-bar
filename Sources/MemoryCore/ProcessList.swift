/// The popup's process list: largest Memory footprint first. Narrowing
/// the list by the popup's Search field is bar-kit's affair now — its model
/// filters the rows of the Bar Snapshot it draws — so this module only ranks.
public enum ProcessList {
    /// The rows the popup lists: live readings named the way Activity Monitor
    /// names them, ranked largest Memory footprint first.
    public static func rows(from readings: [ProcessReading]) -> [MemoryProcess] {
        ranked(readings.map(row(from:)))
    }

    /// One live reading as a popup row.
    public static func row(from reading: ProcessReading) -> MemoryProcess {
        MemoryProcess(
            pid: reading.pid,
            name: ProcessName.resolved(for: reading),
            footprintBytes: reading.footprintBytes
        )
    }

    public static func ranked(_ processes: [MemoryProcess]) -> [MemoryProcess] {
        processes.sorted(by: precedes)
    }

    /// Largest first, rows no source could measure last, then by name and pid
    /// so rows of equal size keep one order between refreshes.
    private static func precedes(_ left: MemoryProcess, _ right: MemoryProcess) -> Bool {
        switch (left.footprintBytes, right.footprintBytes) {
        case let (left?, right?) where left != right:
            return left > right
        case (nil, .some):
            return false
        case (.some, nil):
            return true
        default:
            break
        }
        let leftName = left.name.lowercased()
        let rightName = right.name.lowercased()
        if leftName != rightName {
            return leftName < rightName
        }
        return left.pid < right.pid
    }
}
