#!/usr/bin/env bash
#
# Convert binary ROM images to text for $readmemh, one byte per line.
#
#   bash scripts/rom_to_mem.sh             every chip in roms/
#   bash scripts/rom_to_mem.sh FILE...     only these files
#
# Writes FILE.mem next to each FILE. boards/nexys_a7_top.sv names the .mem files
# it uses: add those to the Vivado project as memory files.
#
# The images in roms/ are copyrighted by IBM, and so are the .mem files made from
# them. roms/ is in .gitignore: do not commit either.
#
set -euo pipefail

if [ $# -eq 0 ]; then
    ROMS=$(cd "$(dirname "$0")/.." && pwd)/roms
    shopt -s nullglob
    set -- "$ROMS"/*.u[0-9][0-9]
    if [ $# -eq 0 ]; then
        echo "No ROMs in $ROMS. Run scripts/download_roms.sh first." >&2
        exit 1
    fi
fi

for file in "$@"; do
    od -An -v -tx1 -w1 "$file" | tr -d ' ' > "$file.mem"
    echo "converted  $file.mem"
done
