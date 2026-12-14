# memory-bar

A macOS menu bar app that shows memory load and total CPU load from Activity Monitor.

## Language

**Memory Used**:
Total RAM now in use, equal to App Memory plus Wired Memory plus Compressed.
_Avoid_: Used

**Physical Memory**:
Total RAM installed on the Mac.
_Avoid_: Total memory

**App Memory**:
RAM used by apps and their data.
_Avoid_: App

**Wired Memory**:
RAM locked by the system that cannot be paged out.
_Avoid_: Wired

**Compressed**:
RAM compressed by the system to fit more into physical memory.
_Avoid_: Compressed memory

**Cached Files**:
RAM holding recently used files for fast reuse.
_Avoid_: Cache, File Cache

**Swap Used**:
Disk space used as overflow when RAM is full.
_Avoid_: Swap

**Memory Pressure**:
How hard the Mac works to manage RAM. Its green, yellow, and red bands decide the Bar label color. The popup shows no pressure widget.
_Avoid_: Pressure

**Process Name**:
The name of a running process as Activity Monitor shows it, except browser web content rows which show the app content label such as Safari Web Content.
_Avoid_: Process, app name

**Memory footprint**:
Physical RAM used by one process, the value in the Activity Monitor Memory column.
_Avoid_: RSS, memory size

**Total CPU Used**:
Share of CPU capacity now in use, equal to System plus User, which is 100 minus Idle.
_Avoid_: CPU, load, cores in use

**Total cores**:
The number of CPU cores reported by the system.
_Avoid_: Cores, CPUs

**Bar label**:
Text in the menu bar when the popup is closed, showing used memory, a middle dot, and Total CPU Used.
_Avoid_: Title, label

**Search field**:
A text box that filters the process list by case insensitive substring on Process Name.
_Avoid_: Search, filter

**Memory Use Sample**:
One reading of Memory Used, App Memory, Wired Memory, Compressed, and the ten largest processes by Memory footprint, stored about once a minute.
_Avoid_: Snapshot, reading

**Memory Use Record**:
The rolling day of Memory Use Samples on disk, capped at 2 MiB, that answers which processes released memory when Memory Used fell.
_Avoid_: Log, history

**Memory Drop**:
A fall in Memory Used of at least one gigabyte between two Memory Use Samples, with the processes whose Memory footprint shrank or left the top list.
_Avoid_: Decrease, release

**Memory Release**:
The Memory footprint one process gave back between two Memory Use Samples, by shrinking or by leaving the top list. A Memory Drop holds one Memory Release for each process its top list names.
_Avoid_: Drop, decrease

**Wanted file**:
The file `~/.local/state/bars/memory-bar.wanted`, whose modification time the Factory's status page renews while its Memory page is open, to say someone is looking from there.
_Avoid_: Flag, lock

**Watched**:
memory-bar is Watched while its popup is open or its Wanted file was renewed less than a minute ago, the same rule bar-kit calls Looking. While Watched memory-bar reads the totals, Total CPU Used, the Bar label and the process list every 15 seconds, and otherwise once a minute.
_Avoid_: Active, visible, open

**Bar Snapshot**:
One description of everything memory-bar shows, the Bar label, the figures and the process list, in bar-kit's `bar-snapshot/1` shape. bar-kit draws it in the menu bar and popup, and the Factory's status page draws the same one from the Snapshot file.
_Avoid_: Snapshot alone, which the Memory Use Sample also avoids

**Snapshot file**:
The file `~/.local/state/bars/memory-bar.json`, which the running app replaces whole with its newest Bar Snapshot after each refresh. The status page only reads it.
_Avoid_: State file, cache

**memory-bar-snapshot**:
The command at `~/.local/bin/memory-bar-snapshot` that takes one fresh reading and prints its Bar Snapshot, for a Mac where the app is not running or its Snapshot file is stale. It writes no file.
_Avoid_: CLI, snapshot tool
