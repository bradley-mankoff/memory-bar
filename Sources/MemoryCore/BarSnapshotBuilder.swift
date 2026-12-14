import BarSnapshot
import Foundation

/// Builds the Bar Snapshot from one memory reading: the Bar label, the eight
/// memory and CPU figures, and the searchable process list, in bar-kit's
/// `bar-snapshot/1` shape. The app and the `memory-bar-snapshot` command both
/// call this one builder, so the menu, the Snapshot file and the command's
/// output can never differ. Every figure carries its exact number beside the
/// text the popup shows today: sizes as exact byte counts with unit `bytes`,
/// Total CPU Used as the unrounded percent with unit `%`.
public enum BarSnapshotBuilder {
    /// The Bar Snapshot for one reading.
    ///
    /// - `reading`: the totals, Total CPU Used and the process rows of this
    ///   refresh. The rows are ranked here — largest Memory footprint first,
    ///   rows no source could measure last — so a caller may hand over its
    ///   rows in any order.
    /// - `sizesAreApproximate`: whether some sizes came from `top`, which the
    ///   process list says with its "Sizes approximate" note.
    /// - `processesReadAt`: when the process list was read, or nil when none
    ///   has been read yet, which the list's subtitle says either way.
    /// - `generatedAt`: when this Bar Snapshot was made.
    /// - `refreshSeconds`: the refresh interval in force — 15 while Watched,
    ///   60 otherwise.
    /// - `locale` and `timeZone`: the wording and timeline the "Read" line
    ///   uses. They default to the Mac's own, so the line reads in the same
    ///   style as bar-kit's "Updated" line beside it, and a caller (a test)
    ///   may name its own to pin the wording.
    public static func make(
        reading: MemoryReading,
        sizesAreApproximate: Bool,
        processesReadAt: Date?,
        generatedAt: Date,
        refreshSeconds: Int,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> Snapshot {
        Snapshot(
            source: "memory-bar",
            title: "Memory",
            generatedAt: generatedAt,
            refreshSeconds: refreshSeconds,
            label: SnapshotLabel(
                text: BarLabel.text(
                    used: reading.totals.memoryUsed,
                    totalCPUUsed: reading.totalCPUUsed
                ),
                color: SnapshotColor(
                    MemoryColor(
                        forUsedMemory: reading.totals.memoryUsed,
                        physicalMemory: reading.totals.physicalMemory
                    )
                )
            ),
            sections: [
                .figures(FiguresSection(
                    id: "memory",
                    title: "Memory",
                    items: figures(from: reading)
                )),
                .list(ListSection(
                    id: "processes",
                    title: "Processes",
                    subtitle: subtitle(processesReadAt: processesReadAt, locale: locale, timeZone: timeZone),
                    searchable: true,
                    searchColumn: "name",
                    note: sizesAreApproximate ? "Sizes approximate" : nil,
                    columns: [
                        ListColumn(id: "name", title: "Process Name"),
                        ListColumn(id: "footprint", title: "Memory footprint", align: "right"),
                    ],
                    rows: ProcessList.ranked(reading.processes).map(row)
                )),
            ]
        )
    }

    /// The eight figures in the popup's order, each with its exact number,
    /// unit and today's popup text.
    private static func figures(from reading: MemoryReading) -> [FigureItem] {
        let totals = reading.totals
        func size(_ id: String, _ name: String, _ bytes: UInt64) -> FigureItem {
            FigureItem(
                id: id,
                name: name,
                value: SnapshotValue(
                    text: MemoryFormat.bytes(bytes),
                    value: Double(bytes),
                    unit: "bytes"
                )
            )
        }
        return [
            size("memory-used", "Memory Used", totals.memoryUsed),
            size("physical-memory", "Physical Memory", totals.physicalMemory),
            size("cached-files", "Cached Files", totals.cachedFiles),
            size("swap-used", "Swap Used", totals.swapUsed),
            size("app-memory", "App Memory", totals.appMemory),
            size("wired-memory", "Wired Memory", totals.wiredMemory),
            size("compressed", "Compressed", totals.compressed),
            FigureItem(
                id: "total-cpu-used",
                name: "Total CPU Used",
                value: SnapshotValue(
                    text: MemoryFormat.percent(reading.totalCPUUsed),
                    value: reading.totalCPUUsed * 100,
                    unit: "%"
                )
            ),
        ]
    }

    /// One process row: its id is the pid, its name cell the Process Name,
    /// and its footprint cell the exact byte count with today's text, or no
    /// number with the text "Unavailable".
    private static func row(from process: MemoryProcess) -> ListRow {
        ListRow(
            id: String(process.pid),
            cells: [
                "name": SnapshotValue(text: process.name),
                "footprint": SnapshotValue(
                    text: MemoryFormat.footprint(process.footprintBytes),
                    value: process.footprintBytes.map { Double($0) },
                    unit: process.footprintBytes.map { _ in "bytes" }
                ),
            ]
        )
    }

    /// When the list was read, as "Read <time>" in the Mac's own time style
    /// (the same `date: .omitted, time: .standard` bar-kit's "Updated" line),
    /// or "Reading processes…" before the first read.
    private static func subtitle(processesReadAt: Date?, locale: Locale, timeZone: TimeZone) -> String {
        guard let processesReadAt else { return "Reading processes\u{2026}" }
        var style = Date.FormatStyle(date: .omitted, time: .standard)
        style.locale = locale
        style.timeZone = timeZone
        return "Read \(processesReadAt.formatted(style))"
    }
}

private extension SnapshotColor {
    /// The same color word bar-kit draws, from memory-bar's own band.
    init(_ color: MemoryColor) {
        switch color {
        case .green: self = .green
        case .yellow: self = .yellow
        case .red: self = .red
        }
    }
}
