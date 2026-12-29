#!/usr/bin/env bash
# Install the Linux toolchain without root privileges or an SDK checkout mutation.
set -euo pipefail
[[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] || {
    echo "Jieli requires Linux x86_64." >&2
    exit 1
}

root=${JIELI_ROOT:-"$HOME/.cache/rider-core-temp/jieli"}
if [[ -e "$root" ]]; then
    echo "Target already exists: $root. Choose a new JIELI_ROOT or use the existing installation." >&2
    exit 1
fi
mkdir -p "$(dirname "$root")"
work=$(mktemp -d "$root.XXXXXX")
trap 'rm -rf "$work"' EXIT

fetch() {
    local file=$1 hash=$2 target=$3
    curl -fLsS --retry 3 --connect-timeout 20 --max-time 300 --proto '=https' \
        "https://jl-update.oss-cn-shenzhen.aliyuncs.com/$file" -o "$work/$file"
    echo "$hash  $work/$file" | sha256sum --check -
    mkdir -p "$target"
    tar -xJf "$work/$file" -C "$target" --strip-components=1
}

fetch jieli-linux-toolchains-20260730.1.tar.xz \
    a1545cddbc451a06bac43eb5cd96d831470c42a97c5c0b1f98879a20fc7647bd "$work/jieli"
fetch jieli-linux-post-build-tools-20261215.1.tar.xz \
    eef685b78c3513b5241144bd42345002d6d5014a894c8c639584192896c66b5b "$work/jieli/post-build"

"$work/jieli/q32s/bin/clang" --version
"$work/jieli/post-build/ufw_maker" --version
mv -T "$work/jieli" "$root"
echo "Installed Jieli tools in $root"
