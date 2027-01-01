#!/usr/bin/env bash
# Build only the AC6321A4 DC/DC board. Use a disposable Linux worker with no USB devices.
set -euo pipefail
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || {
    echo "Run on Linux x86_64 (macOS: orb -m jieli bash scripts/build-firmware.sh)." >&2
    exit 1
}
cd "$(dirname "$0")/.."
root=$PWD
board=$root/apps/rider_core_temp/board/bd19
tools=$root/cpu/bd19/tools
jieli=$(realpath -m "${JIELI_ROOT:-"$HOME/.cache/rider-core-temp/jieli"}")
export OBJDUMP=$jieli/q32s/bin/objdump OBJCOPY=$jieli/q32s/bin/objcopy OBJSIZEDUMP=$jieli/q32s/bin/objsizedump
if [[ ! -x "$jieli/q32s/bin/clang" || ! -x "$jieli/post-build/isd_download" ]]; then
    echo "Run scripts/setup-jieli.sh first, or set JIELI_ROOT." >&2
    exit 1
fi

version=$(awk -F'"' '/^#define RIDER_CORE_TEMP_FIRMWARE_VERSION / {print $2}' apps/rider_core_temp/include/rider_core_temp.h)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$ ]] || { echo "Invalid firmware version" >&2; exit 1; }
model=$(awk -F'"' '/^#define RIDER_CORE_TEMP_NAME / {print $2}' apps/rider_core_temp/include/rider_core_temp.h)
[[ $model =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || { echo "Invalid firmware model" >&2; exit 1; }
name="$model-$version"
out="${RIDER_DIST:-$root/dist}/firmware"
factory=0
dura=0
if [[ $# == 1 && $1 == --provision-v004 && ${GITHUB_ACTIONS:-} != true ]]; then
    # Local wired fixture only. Never create a distributable UFW in this mode.
    factory=1
    out="${RIDER_DIST:-$root/dist}/factory-v004"
elif [[ $# == 1 && $1 == --dura-experiment && ${GITHUB_ACTIONS:-} != true ]]; then
    # Keep the OTA picker's exact model/version filename outside the release set.
    dura=1
    out="${RIDER_DIST:-$root/dist}/dura-experiment"
    [[ ! -e "$out" ]] || { echo "Choose a fresh RIDER_DIST for this experiment" >&2; exit 1; }
    echo "Local DURA-EXPERIMENT: v004, 2101 Reserved 0000 for all peers, no provisioning"
elif [[ $# != 0 ]]; then
    echo "Usage: $0 [--provision-v004 | --dura-experiment] (options local only)" >&2
    exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ulimit -Sn 8192
make -C "$board" -f Makefile -f "$root/scripts/firmware.mk" -j"$(nproc)" \
    RIDER_PROFILE=v004 RIDER_FACTORY="$factory" RIDER_DURA_EXPERIMENT="$dura" \
    TOOL_DIR="$jieli/q32s/bin" BUILD_DIR="$work" rider-package-inputs

cd "$work"
# Refuse to label an ELF from a different model or revision as this release.
LC_ALL=C grep -azFxq "$model" rider-v004.elf || { echo "Firmware model missing from ELF" >&2; exit 1; }
LC_ALL=C grep -azFxq "$version" rider-v004.elf || { echo "Firmware revision missing from ELF" >&2; exit 1; }
if LC_ALL=C grep -aFq 'DURA-EXPERIMENT: 2101 Reserved 0000' rider-v004.elf; then
    [[ $dura == 1 ]] || { echo "Unexpected experimental image" >&2; exit 1; }
elif [[ $dura == 1 ]]; then
    echo "Experiment marker missing from ELF" >&2
    exit 1
fi
if [[ $factory == 1 ]]; then
    LC_ALL=C grep -aq 'RIDER-FACTORY-V004' rider-v004.elf
    LC_ALL=C grep -azFxq 'RCT1:factory' rider-v004.elf
else
    LC_ALL=C grep -azFxq 'RCT1:v004:rlog64-v1' rider-v004.elf
    if LC_ALL=C grep -aq 'RIDER-FACTORY-V004' rider-v004.elf; then exit 1; fi
fi
# Run only the SDK's ELF-to-app.bin step. Never invoke strip-ini or host-client.
grep -q '^/opt/utils/strip-ini ' download.sh
sed '/^\/opt\/utils\/strip-ini /,$d' download.sh > extract.sh
install -m 755 "$tools/lz4_packet" .
export PATH="$work:$jieli/post-build:$PATH"
bash -eo pipefail extract.sh rider-v004
test -s app.bin
sed -i -e 's/\r$//' -e '/^[[:space:]]*$/d' isd_config.ini
grep -Eq '^RLOG_LEN[[:space:]]*=[[:space:]]*0x10000' isd_config.ini
for region in VM BTIF; do
    grep -Eq "^${region}_OPT[[:space:]]*=[[:space:]]*1[[:space:]]*;" isd_config.ini
done
cp "$tools"/{bd19loader.bin,cfg_tool.bin,flash_params.bin,ota.bin,p11_code.bin,script.ver,tone.cfg,uboot.boot} .

# The vendor packer may attempt device discovery. Refuse any non-root USB device.
if compgen -G '/sys/bus/usb/devices/[0-9]*-[1-9]*' >/dev/null; then
    echo "Use an isolated Linux runner with no USB passthrough." >&2
    exit 1
fi
rc=0
isd_download isd_config.ini -tonorflash -dev bd19 -boot 0x2000 -div8 -wait 300 \
    -uboot uboot.boot -app app.bin cfg_tool.bin -res p11_code.bin \
    -uboot_compress -flash-params flash_params.bin > pack.log 2>&1 || rc=$?
cat pack.log
# 245 is the packer's offline result. Reject every other error and require
# the fresh image and the RCSP space check, even on a zero exit status.
if (( rc != 0 && rc != 245 )); then exit "$rc"; fi
grep -Fq 'Device offline, only package the file.' pack.log
grep -Fq 'PASS: BLE rcsp upgrade' pack.log
grep -Fwq 'RLOG_RESERVED_START : 0x6e000' pack.log
grep -Fwq 'RLOG_RESERVED_END : 0x7e000' pack.log
grep -Fwq 'BTIF_RESERVED_START : 0x7e000' pack.log
test -s jl_isd.fw
fw_add -noenc -fw jl_isd.fw -add ota.bin -type 100 -out jl_isd.fw
fw_add -noenc -fw jl_isd.fw -add script.ver -out jl_isd.fw
if [[ $factory == 1 ]]; then
    mkdir -p "$out"
    cp jl_isd.fw "$out/$name-FACTORY-ONLY.fw"
    cd "$out"
    sha256sum "$name-FACTORY-ONLY.fw" > SHA256SUMS
    sha256sum -c SHA256SUMS
    exit 0
fi
ufw_maker --fw jl_isd.fw --output "$name.ufw"
# Match the file contract used by the mobile OTA picker.
test "$(stat -c %s "$name.ufw")" -ge 192
test "$(stat -c %s "$name.ufw")" -le 2097152
printf 'JLUFW\0\0\0\0\0\0\0\0\0\0\0' | cmp - <(tail -c 16 "$name.ufw")
mkdir -p "$out"
cp jl_isd.fw "$out/$name.fw"
cp "$name.ufw" "$out/"
cp rider-v004.elf "$out/$name.elf"
if [[ $dura == 1 ]]; then
    # Preserve this exact packer's inputs for a separately verified wired kit.
    mkdir "$out/usb-inputs"
    cp app.bin isd_config.ini bd19loader.bin cfg_tool.bin flash_params.bin \
        ota.bin p11_code.bin script.ver tone.cfg uboot.boot "$out/usb-inputs/"
    (cd "$out/usb-inputs" && sha256sum * > SHA256SUMS)
fi
cd "$out"
sha256sum "$name".{elf,fw,ufw} > SHA256SUMS
sha256sum -c SHA256SUMS
echo "Built $out/$name.{elf,fw,ufw}"
