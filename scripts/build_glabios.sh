#!/usr/bin/env bash
#
# Build GLaBIOS, an open-source BIOS that writes POST codes, for the 5150.
#
#   bash scripts/build_glabios.sh
#
# Writes roms/glabios.u33 and roms/glabios.u33.mem. It goes in socket U33 in place of
# IBM's BIOS, and the BASIC ROMs stay. To build the PC with it:
#
#   bash scripts/build_vivado.sh 100t glabios
#
# IBM's 5150 BIOS writes no POST codes, so the POST card (boards/post_card.sv) has nothing
# to show with it. GLaBIOS writes them to port 80h, but only when it is built that way,
# and its ready-made ROMs are not. This script changes two settings in its source: the
# machine is a 5150, and POST_CARD is on.
#
# What the display shows with it
#   -- 01   the self-test has started. It stays like this if nothing is wrong
#   01 xy   a test failed: x short and y long beeps, which the speaker repeats
#
#           21  CPU               52  8259A registers
#           22  BIOS checksum     53  8259A interrupts
#           32  timer             13  first 16 KB of RAM, read or write
#           42  DMA controller    14  first 16 KB of RAM, parity
#                                 33  video adapter ROM
#
#   A later error, such as in the rest of the RAM, is only on the screen.
#
# GLaBIOS is by 640KB and contributors, under the GPL version 3:
# https://github.com/640-KB/GLaBIOS. JWasm, the assembler, is compiled here first. Both
# are fixed versions, and the ROM is compared with a checksum. Everything but the ROM goes
# into build/glabios.
#
# Needs curl, tar, make, gcc, python3 and sha256sum. On Ubuntu:
# sudo apt install build-essential curl python3. A ROM that is already there and correct is
# not built again.
#
set -euo pipefail

GLABIOS=fa6b4df86535014c20d8d44c94be4d202a4bfa50        # 0.8.0
JWASM=ac54827ff40b77ecd6e77ed0866a43fc60cd5fe1          # 2.20
SUM=2ff21bb040e64db29377289f4ad451ae194c0862c02857f969990f673b27a9f9

cd "$(dirname "$0")/.."
ROM=$PWD/roms/glabios.u33
BUILD=$PWD/build/glabios

correct() { [ -f "$1" ] && [ "$(sha256sum < "$1" | cut -d ' ' -f 1)" = "$SUM" ]; }

if ! correct "$ROM"; then
    rm -rf "$BUILD"
    mkdir -p "$BUILD/jwasm" "$BUILD/source" "$(dirname "$ROM")"

    curl -fsSL --retry 3 -o "$BUILD/jwasm.tgz" "https://codeload.github.com/Baron-von-Riedesel/JWasm/tar.gz/$JWASM"
    curl -fsSL --retry 3 -o "$BUILD/source.tgz" "https://codeload.github.com/640-KB/GLaBIOS/tar.gz/$GLABIOS"
    tar xzf "$BUILD/jwasm.tgz" -C "$BUILD/jwasm" --strip-components 1
    tar xzf "$BUILD/source.tgz" -C "$BUILD/source" --strip-components 1

    make -C "$BUILD/jwasm" -f GccUnix.mak > "$BUILD/jwasm.log" 2>&1 || { tail -20 "$BUILD/jwasm.log"; exit 1; }

    # The assembler's -D could set the machine, but not POST_CARD
    sed -e 's/^;\(ARCH_TYPE[[:space:]]*EQU[[:space:]]*ARCH_5150[[:space:]]\)/\1/' \
        -e 's/^\(ARCH_TYPE[[:space:]]*EQU[[:space:]]*ARCH_TURBO[[:space:]]\)/;\1/' \
        -e 's/^\(POST_CARD[[:space:]]*=[[:space:]]*\)0/\11/' \
        "$BUILD/source/src/GLABIOS.ASM" > "$BUILD/GLABIOS.ASM"

    (cd "$BUILD" && jwasm/build/GccUnixR/jwasm -nologo -Zm -bin -Fo=glabios.bin GLABIOS.ASM) > "$BUILD/glabios.log" 2>&1 ||
        { cat "$BUILD/glabios.log"; exit 1; }

    # Takes the last 8 KB and sets the checksum byte
    python3 "$BUILD/source/src/gla2rom/gla2rom.py" "$BUILD/glabios.bin" "$BUILD/glabios.u33" > /dev/null

    if ! correct "$BUILD/glabios.u33"; then
        echo "The ROM differs from the expected one: see $BUILD" >&2
        exit 1
    fi
    cp "$BUILD/glabios.u33" "$ROM"
    echo "built       glabios.u33"
else
    echo "ok          glabios.u33"
fi

bash scripts/rom_to_mem.sh "$ROM"
