#!/usr/bin/env bash
#
# Install the free tools that the Makefile builds the FPGA design with.
#
#   bash scripts/install_yosys_nextpnr.sh
#
# Takes about 5 minutes and 4 GB. Everything goes into ~/.local/share/pcxt-fpga, or into
# the directory named by FPGA_TOOLS (give make the same FPGA_TOOLS):
#
#   oss-cad-suite   Yosys for the synthesis, and openFPGALoader for the USB cable
#   nextpnr         nextpnr-himbaechel for the place and route, built from source because
#                   the one in OSS CAD Suite does not include the Xilinx parts
#   prjxray-db      Project X-Ray's description of the Artix-7
#   prjxray         Project X-Ray's tools that write the bitstream
#
# The versions are fixed below. Run the script again after changing one: it does only
# what is missing.
#
# For Ubuntu 24.04 on a PC (x86-64). It needs these packages, and stops if one is missing:
#
#   sudo apt install build-essential cmake ninja-build git curl python3-dev python3-venv \
#       libboost-all-dev libeigen3-dev
#
set -euo pipefail

OSS_CAD_SUITE=2026-12-28
NEXTPNR=7cc63e29313abe86667bc6ef36e350b8fe1545f0
PRJXRAY=c9f02d8576042325425824647ab5555b1bc77833
PRJXRAY_DB=0a0addedd73e7e4139d52a6d8db4258763e0f1f3

TOOLS=${FPGA_TOOLS:-$HOME/.local/share/pcxt-fpga}

if [ "$(uname -sm)" != "Linux x86_64" ]; then
    echo "This script is for Linux on x86-64." >&2
    exit 1
fi

missing=()
for package in build-essential cmake ninja-build git curl python3-dev python3-venv \
               libboost-all-dev libeigen3-dev; do
    dpkg-query -W -f '${Status}' "$package" 2>/dev/null | grep -q "ok installed" ||
        missing+=("$package")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "Install these packages first: sudo apt install ${missing[*]}" >&2
    exit 1
fi

mkdir -p "$TOOLS"
cd "$TOOLS"

# fetch DIRECTORY URL COMMIT: only that commit, without the history
fetch() {
    [ "$(git -C "$1" rev-parse HEAD 2>/dev/null)" = "$3" ] && return
    echo "== $1"
    git init -q "$1"
    git -C "$1" fetch -q --depth 1 "$2" "$3"
    git -C "$1" checkout -q --detach FETCH_HEAD
}

if [ "$(cat oss-cad-suite/.release 2>/dev/null)" != "$OSS_CAD_SUITE" ]; then
    echo "== oss-cad-suite (650 MB)"
    curl -fL --retry 3 -o oss-cad-suite.tgz "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/$OSS_CAD_SUITE/oss-cad-suite-linux-x64-${OSS_CAD_SUITE//-/}.tgz"
    rm -rf oss-cad-suite
    tar xzf oss-cad-suite.tgz
    rm oss-cad-suite.tgz
    echo "$OSS_CAD_SUITE" > oss-cad-suite/.release
fi

fetch prjxray-db https://github.com/f4pga/prjxray-db "$PRJXRAY_DB"

fetch prjxray https://github.com/F4PGA/prjxray "$PRJXRAY"
git -C prjxray submodule update -q --init --depth 1 third_party/{abseil-cpp,cctz,fasm,gflags,googletest,sanitizers-cmake,yaml-cpp}
# The policy setting lets newer versions of CMake read the old project files
cmake -S prjxray -B prjxray/build -G Ninja -DCMAKE_POLICY_VERSION_MINIMUM=3.5 > prjxray-cmake.log 2>&1 ||
    { cat prjxray-cmake.log; exit 1; }
ninja -C prjxray/build xc7frames2bit

[ -x venv/bin/python ] || python3 -m venv venv
venv/bin/pip install -q simplejson intervaltree pyyaml numpy ./prjxray/third_party/fasm

fetch nextpnr https://github.com/YosysHQ/nextpnr "$NEXTPNR"
git -C nextpnr submodule update -q --init --depth 1
cmake -S nextpnr -B nextpnr/build -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DARCH=himbaechel -DHIMBAECHEL_UARCH=xilinx -DBUILD_PYTHON=OFF \
    -DHIMBAECHEL_PRJXRAY_DB="$TOOLS/prjxray-db" -DHIMBAECHEL_XILINX_DEVICES="xc7a100t;xc7a50t" \
    -DCMAKE_INSTALL_PREFIX="$TOOLS" > nextpnr-cmake.log 2>&1 ||
    { cat nextpnr-cmake.log; exit 1; }
ninja -C nextpnr/build install

echo "Installed the tools in $TOOLS"
