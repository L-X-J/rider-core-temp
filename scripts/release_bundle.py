"""Build the three public assets from one verified, immutable Actions artifact."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

PACKAGE = "com.icxl.icxl_rtemp_companion"
FIRMWARE_MODEL = "OCBT-T1"
FIRMWARE_TAG_PREFIX = f"firmware-{FIRMWARE_MODEL}-"
MANIFEST_SCHEMA = {"android": 1, "firmware": 2}
CERT = "4c314a4fc876b0e8a92789d26a029e43c7d68e2f36e91e28cd08098bdce14302"
TARGETS = {
    "android": "mobile/pubspec.yaml",
    "firmware": "apps/rider_core_temp/include/rider_core_temp.h",
}
NUMBER = r"(?:0|[1-9][0-9]*)"
STABLE = rf"{NUMBER}\.{NUMBER}\.{NUMBER}"


def check(condition, why):
    if not condition:
        raise ValueError(why)


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def version_at(product, source):
    pattern = (rf"^version:[ \t]+({STABLE}\+[1-9][0-9]*)[ \t]*(?:#.*)?$" if product == "android"
               else rf'^#define RIDER_CORE_TEMP_FIRMWARE_VERSION "({STABLE})"[ \t]*$')
    matches = re.findall(pattern, source, re.M)
    check(len(matches) == 1, "Expected a single stable version")
    return matches[0]


def build_version(product, commit):
    check(re.fullmatch("[a-f0-9]{40}", commit) and commit != "0" * 40, "Invalid build commit")
    source = subprocess.check_output(["git", "show", f"{commit}:{TARGETS[product]}"], text=True)
    return version_at(product, source)


def release_tag(product, version):
    check(product in TARGETS and len(version) <= 100 and
          re.fullmatch(STABLE + (r"\+[1-9][0-9]*" if product == "android" else ""), version),
          "Invalid stable version or product")
    return "android-" + version.replace("+", "-") if product == "android" else FIRMWARE_TAG_PREFIX + version


def release_notes(commit, tag):
    path = f"docs/release-notes/{tag}.md"
    if subprocess.check_output(["git", "ls-tree", "--name-only", commit, "--", path], text=True).strip():
        return subprocess.check_output(["git", "show", f"{commit}:{path}"], text=True).strip()
    # Keep a merge title as data. Do not interpolate it in shell commands or ping GitHub users.
    title = subprocess.check_output(["git", "show", "-s", "--format=%s", commit], text=True).strip()
    return title.replace("@", "＠")[:4000] or f"OpenCoreBodyTemp {tag}"


def check_increase(previous_tag, tag):
    previous = previous_tag.split("-")[-1]
    current = tag.split("-")[-1]
    if tag.startswith("android-"):
        check(int(previous) < int(current), "Increase versionCode")
    else:
        check(tuple(map(int, previous.split("."))) < tuple(map(int, current.split("."))),
              "Increase firmware version")


def verify_inputs(folder, names):
    checksums = (folder / "SHA256SUMS").read_text().splitlines()
    check(len(checksums) == len(names), "Unexpected checksum count")
    for name in names:
        path = folder / name
        check(path.is_file() and not path.is_symlink() and path.stat().st_size > 0, "Missing file " + name)
        check(f"{digest(path)}  {name}" in checksums, "Checksum mismatch for " + name)


def android_metadata(apk, version):
    tools = Path(os.environ["ANDROID_HOME"]) / "build-tools/36.0.0"
    name, code = version.split("+")
    check(int(code) <= 2100000000 and apk.stat().st_size <= 150 * 1024 * 1024, "APK outside client limits")
    badging = subprocess.check_output([tools / "aapt", "dump", "badging", apk], text=True)
    identity = f"package: name='{PACKAGE}' versionCode='{code}' versionName='{name}' "
    check(badging.startswith(identity) and "application-debuggable" not in badging, "Unexpected APK identity")
    check("native-code: 'arm64-v8a'" in badging.splitlines(), "Expected only arm64-v8a")
    sdk = re.findall(r"^sdkVersion:'([0-9]+)'$", badging, re.M)
    check(len(sdk) == 1 and int(sdk[0]) >= 29, "Invalid minSdk")
    report = subprocess.check_output([tools / "apksigner", "verify", "--print-certs", apk], text=True)
    check(re.findall(r"^Signer #\d+ certificate SHA-256 digest: (\S+)$", report, re.M) == [CERT],
          "Not the Rider release certificate")
    subprocess.run([tools / "zipalign", "-c", "-P", "16", "4", apk], check=True)
    return dict(platform="android", version=name, versionCode=int(code), packageName=PACKAGE,
                abi="arm64-v8a", minSdk=int(sdk[0]), certificateSha256=CERT)


def firmware_metadata(folder, base, version):
    check(tuple(map(int, version.split("."))) > (0, 5, 0), "Not an upgrade for this partition")
    elf = (folder / (base + ".elf")).read_bytes()
    fields = elf.split(b"\0")
    check(elf.startswith(b"\x7fELF") and version.encode() in fields and FIRMWARE_MODEL.encode() in fields and
          b"RCT1:v004:rlog64-v1" in fields and b"RIDER-FACTORY-V004" not in elf,
          "Unverified model, board, factory image or firmware version")
    ufw = (folder / (base + ".ufw")).read_bytes()
    check(192 <= len(ufw) <= 2 * 1024 * 1024 and ufw.endswith(b"JLUFW" + bytes(11)), "Invalid UFW")
    return dict(model=FIRMWARE_MODEL, version=version, minimumVersion="0.5.0",
                partition="rlog64-v1", method="jl-rcsp-single-bank")


def prepare(product, version, commit, notes, folder, output):
    tag = release_tag(product, version)
    check(re.fullmatch("[a-f0-9]{40}", commit) and commit != "0" * 40, "Invalid build commit")
    check(0 < len(notes.strip()) <= 4000, "Missing or oversized release notes")
    if product == "android":
        original = f"rider-core-temp-android-{version}-arm64-release.apk"
        verify_inputs(folder, [original])
        fields = android_metadata(folder / original, version)
    else:
        base = f"{FIRMWARE_MODEL}-{version}"
        original = base + ".ufw"
        verify_inputs(folder, [base + ext for ext in (".elf", ".fw", ".ufw")])
        fields = firmware_metadata(folder, base, version)
    # Avoid '+' normalization on upload. Only the name changes, never the signed bytes.
    output.mkdir(parents=True, exist_ok=False)
    asset = output / original.replace("+", "-")
    shutil.copyfile(folder / original, asset)
    check(digest(asset) == digest(folder / original), "Asset copy failed")
    manifest = dict(schema=MANIFEST_SCHEMA[product], product=product, **fields, commit=commit, notes=notes.strip(),
                    asset=dict(name=asset.name, size=asset.stat().st_size, sha256=digest(asset)))
    update = output / "update.json"
    update.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    check(update.stat().st_size <= 32768, "Manifest outside client limits")
    (output / "SHA256SUMS").write_text("".join(f"{digest(p)}  {p.name}\n" for p in (asset, update)))
    print(f"Verified {tag} at {commit}")
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("product", choices=TARGETS)
    parser.add_argument("commit")
    parser.add_argument("folder", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--before", help="Check the version at the start of this push")
    args = parser.parse_args()
    version = build_version(args.product, args.commit)
    tag = release_tag(args.product, version)
    if args.before is not None:
        previous = build_version(args.product, args.before)
        check_increase(release_tag(args.product, previous), tag)
    notes = release_notes(args.commit, tag)
    prepare(args.product, version, args.commit, notes, args.folder, args.output)
