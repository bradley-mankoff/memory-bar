import Foundation
import MemoryCore

// memory-bar-snapshot: print one fresh Bar Snapshot of memory as JSON on
// standard output, for a Mac where the app is not running or its Snapshot
// file is stale. It takes one fresh reading — a fresh `top` run included —
// writes no file, touches no Wanted file and reuses no cache, so it finishes
// in about a second. Total CPU Used is measured over the window around the
// `top` run: the CPU ticks read before it and after it, with no added wait
// and never the average since the Mac started.

/// Prints one plain sentence on standard error and exits non-zero: the one
/// failure the command reports, when it cannot read memory at all.
func reportFailureAndExit(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

let ticksBeforeTop = LiveCPU.read()
let top = LiveProcesses.topSample()
let processes = ProcessList.rows(from: LiveProcesses.readings(topSample: top))
let processesReadAt = Date()
let ticksAfterTop = LiveCPU.read()
let totals = LiveTotals.read()

guard totals.physicalMemory > 0 else {
    reportFailureAndExit("memory-bar-snapshot could not read memory on this Mac.")
}

let totalCPUUsed: Double
if let ticksBeforeTop, let ticksAfterTop,
   let measured = ticksAfterTop.totalUsed(since: ticksBeforeTop) {
    totalCPUUsed = measured
} else {
    // The window around the top run produced no tick delta; report 0 rather
    // than the average since boot, which is not this moment's pulse.
    totalCPUUsed = 0
}

let snapshot = BarSnapshotBuilder.make(
    reading: MemoryReading(
        totals: totals,
        totalCPUUsed: totalCPUUsed,
        processes: processes
    ),
    sizesAreApproximate: top.isApproximate,
    processesReadAt: processesReadAt,
    generatedAt: Date(),
    refreshSeconds: 60
)

guard var data = try? snapshot.encodedData() else {
    reportFailureAndExit("memory-bar-snapshot could not write its Bar Snapshot as JSON.")
}
data.append(Data("\n".utf8))
FileHandle.standardOutput.write(data)
