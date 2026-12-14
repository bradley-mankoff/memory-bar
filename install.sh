#!/bin/sh
# Builds MemoryBar in release and installs it as ~/Applications/MemoryBar.app, with the
# login job com.bradley-mankoff.memory-bar that opens it at login and restarts it after an
# unclean exit, and puts the memory-bar-snapshot command in ~/.local/bin, where the
# Factory's status page looks for it. The careful install steps come from bar-kit's shared
# scripts/install-bar.sh, which all three bars use; running this again when nothing
# changed changes nothing.
#
# No --remove-old: the older login job com.bradley-mankoff.memorybar shared this same
# MemoryBar.app, which --remove-old would delete, and the rename's install already
# removed that job on this Mac.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
swift package resolve --package-path "$here"
bar_kit=$here/.build/checkouts/bar-kit
exec "$bar_kit/scripts/install-bar.sh" MemoryBar com.bradley-mankoff.memory-bar "$here" \
  --command memory-bar-snapshot
