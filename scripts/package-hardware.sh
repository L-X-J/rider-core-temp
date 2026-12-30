#!/usr/bin/env bash
# Package only explicitly versioned files. Never combine PCB and enclosure revisions.
set -euo pipefail
cd "$(dirname "$0")/../hardware"
files=(
    PACKAGE.md
    pcb/v0.0.6/README.md
    pcb/v0.0.6/Rider-v0.0.6-{Gerber.zip,Stencil.zip,C6-C7-DNP.GTP,impedance.txt}
    pcb/v0.0.6/Rider-v0.0.6-{BOM,SMT-BOM,CPL,Mechanical-XY}.csv
    pcb/v0.0.6/Rider-v0.0.6-{Assembly,Preview,Schematic}.png
    enclosure/v0.0.5/{NOTES.txt,dimensions.pdf,Rider-v005-Board.dxf,Rider-v005-Parts.step,Rider-v005-XY.csv}
    enclosure/v0.0.3/{Rider-v0.0.3-print.zip,Rider-CoreTemp-v0.0.3-装配图集.pdf,Control-lid-345.stl}
)
out=../dist/hardware
for item in "${files[@]}"; do
    [[ -s "$item" ]] || { echo "Missing file: $item" >&2; exit 1; }
    if [[ "$item" == *.zip ]]; then unzip -tq "$item"; fi
    mkdir -p "$out/$(dirname "$item")"
    if [[ "$item" == */README.md ]]; then
        # Keep local fabrication links usable when the bundle is extracted alone.
        sed -E 's@\[([^]]+)\]\(\.\./[^)]+\)@\1@g' "$item" > "$out/$item"
    else
        cp "$item" "$out/$item"
    fi
done
cd "$out"
shasum -a 256 "${files[@]}" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
