#!/usr/bin/env bash
#
# Download the IBM 5150 system board ROMs, and the character generator of the
# monochrome adapter, into roms/.
#
#   bash scripts/download_roms.sh
#
# Writes one 8 KB image per ROM chip, named PART_NUMBER.uSOCKET. All BIOS and
# BASIC versions are downloaded; a machine uses one file per socket:
#
#   Socket  Address      Chip select   Cassette BASIC C1.00   C1.10
#   U29     F6000-F7FFF  CS3           5700019                5000019
#   U30     F8000-F9FFF  CS4           5700027                5000021
#   U31     FA000-FBFFF  CS5           5700035                5000022
#   U32     FC000-FDFFF  CS6           5700043                5000023
#
#   Socket  Address      Chip select   BIOS                   Goes with BASIC
#   U33     FE000-FFFFF  CS7           5700051  (04/24/81)    C1.00
#                                      5700671  (10/19/81)    C1.00
#                                      1501476  (10/27/82)    C1.00 or C1.10
#
# The monochrome display adapter (boards/mda.v) has its character generator in a
# socket that is also called U33, so that file is named 5788005.mda.u33.
#
# The images come from the PCjs project, at a fixed commit. The checksums are of
# files whose SHA-1 matches the chip dumps listed in MAME. Files that are already
# in roms/ and correct are not downloaded again.
#
# The ROMs are copyrighted by IBM. roms/ is in .gitignore: do not commit them.
#
# Needs curl, and sha256sum or shasum.
#
set -euo pipefail

BASE_URL=https://raw.githubusercontent.com/jeffpar/pcjs/a254433538134ae4bf1ef0ba2992b2f1c5d5d51a/machines/pcx86/ibm
ROMS=$(cd "$(dirname "$0")/.." && pwd)/roms
CHIP_SIZE=8192

# File in roms/, SHA-256, 8 KB part of the source image, source image
CHIPS="
5700019.u29 164c53566d9e88d4dbc1615913c9035fac8cb91be5243446b64ae9b5ca74c5fd 0 5150/rom/basic/BASIC100.rom
5700027.u30 302e0cbedd84ab16d83519b93767c164720a7671988d2ea61c616b5cb29f315b 1 5150/rom/basic/BASIC100.rom
5700035.u31 a9759dbf7a97511ee5cdf47a23e62acb2913bc12d353428ddc7812e01b079025 2 5150/rom/basic/BASIC100.rom
5700043.u32 a95d3db2f945a20ec587692913ed8b253ab22bf5e6c38f1ea568dae1d087d2f3 3 5150/rom/basic/BASIC100.rom
5000019.u29 9f5716f27665516f1fa98b8aa8dfbf49d8f7441ec3ef1be0c736826e247bc1ae 0 5160/rom/basic/BASIC110.rom
5000021.u30 cabb5e8dce3c88ae8c31e4821c675f9e160f6221368e383734f6b498486cbf74 1 5160/rom/basic/BASIC110.rom
5000022.u31 836d41a2e5444a2edd1c3f226658742a4ff7d9831fef7217614e2e8faaf6bd68 2 5160/rom/basic/BASIC110.rom
5000023.u32 71c3c6ff3ac0c5c9a832d2270cede939db0bda19c17f26baf0f38eca03b79a8f 3 5160/rom/basic/BASIC110.rom
5700051.u33 a259306c47b43e14ef6378d7bdeff67331a2519d363bc36b3f354bc91a6874c8 0 5150/rom/bios/1981-04-24/PCBIOS-REV1.rom
5700671.u33 0932d30f91df12761e05bb0229508b4255329990e76264fdc8f1cdc3bf07c0e4 0 5150/rom/bios/1981-10-19/PCBIOS-REV2.rom
1501476.u33 9f97e95febfcb1374d04dba55fcbd53a51bf6f6fdbdda184ae5e76fa24663643 0 5150/rom/bios/1982-10-27/PCBIOS-REV3.rom
5788005.mda.u33 37527f661580e5a09710051cec67422abfadf31c61b841537a91e7f27be19304 0 video/mda/IBM-MDA.rom
"

if command -v sha256sum > /dev/null; then
    sha256() { sha256sum < "$1" | cut -d ' ' -f 1; }
else
    sha256() { shasum -a 256 < "$1" | cut -d ' ' -f 1; }
fi

mkdir -p "$ROMS"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

while read -r name sum part source; do
    [ -n "$name" ] || continue

    if [ -f "$ROMS/$name" ] && [ "$(sha256 "$ROMS/$name")" = "$sum" ]; then
        echo "ok          $name"
        continue
    fi

    image=$TMP/$(basename "$source")
    if [ ! -f "$image" ]; then
        curl -fsSL --retry 3 -o "$image.part" "$BASE_URL/$source"
        mv "$image.part" "$image"
    fi

    # Check the chip before it goes into roms/, so a bad file never gets there
    dd if="$image" of="$TMP/$name" bs=$CHIP_SIZE skip="$part" count=1 2> /dev/null
    if [ "$(sha256 "$TMP/$name")" != "$sum" ]; then
        echo "FAIL: wrong checksum for $name from $BASE_URL/$source" >&2
        exit 1
    fi
    mv "$TMP/$name" "$ROMS/$name"
    echo "downloaded  $name"
done <<< "$CHIPS"
