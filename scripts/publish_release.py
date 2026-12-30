"""Publish the verified artifact of this repository’s master push."""
import json
import os
from pathlib import Path
import re
from urllib.request import build_opener, HTTPRedirectHandler, Request

from release_bundle import (
    FIRMWARE_MODEL, FIRMWARE_TAG_PREFIX, MANIFEST_SCHEMA, STABLE, TARGETS, build_version, check, check_increase,
    digest, release_tag, verify_inputs,
)

REPO = "L-X-J/OpenCoreBodyTemp"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None  # Never forward the workflow token.


def api(path, method="GET", data=None, upload=None):
    host = "api.github.com" if upload is None else "uploads.github.com"
    headers = {"Authorization": "Bearer " + os.environ["GH_TOKEN"],
               "Accept": "application/vnd.github+json",
               "Content-Type": "application/json" if upload is None else "application/octet-stream"}
    payload = upload.read_bytes() if upload else (json.dumps(data).encode() if data else None)
    req = Request(f"https://{host}/repos/{REPO}/{path}", payload, headers, method=method)
    with build_opener(NoRedirect).open(req, timeout=120) as response:
        return json.load(response)


def publication_target(env):
    product = env["PRODUCT"]
    branch = "refs/heads/master"
    # A local reusable workflow inherits the caller's github context.
    check(product in TARGETS and env["GITHUB_REPOSITORY"] == REPO
          and env["GITHUB_EVENT_NAME"] == "push" and env["GITHUB_REF"] == branch
          and env["GITHUB_WORKFLOW_REF"] == f"{REPO}/.github/workflows/{product}-release.yml@{branch}",
          "Expected this product's release workflow on a master push")
    sha = env["GITHUB_SHA"]
    return release_tag(product, build_version(product, sha)), sha


def reject_duplicate(tag):
    # Include drafts in the check. The create-ref API will also reject existing
    # tags atomically, including tags without a release.
    # The original v004 tags and the T1 tags share one version history.
    firmware_tags = (FIRMWARE_TAG_PREFIX, "firmware-v004-")
    page = 1
    while True:
        releases = api(f"releases?per_page=100&page={page}")
        for release in releases:
            old = release["tag_name"]
            check(old != tag, "Release already exists")
            if ((tag.startswith("android-") and re.fullmatch(r"android-\d+\.\d+\.\d+-\d+", old)) or
                    (tag.startswith(FIRMWARE_TAG_PREFIX) and
                     any(re.fullmatch(re.escape(prefix) + STABLE, old) for prefix in firmware_tags))):
                check_increase(old, tag)
        if len(releases) < 100:
            return
        page += 1


def publish(tag, sha, folder):
    manifest = json.loads((folder / "update.json").read_text())
    check(manifest["commit"] == sha and re.fullmatch("[a-f0-9]{40}", sha), "Build SHA changed")
    check(manifest["product"] in TARGETS and type(manifest["schema"]) is int and
          manifest["schema"] == MANIFEST_SCHEMA[manifest["product"]] and
          re.fullmatch(STABLE, manifest["version"]), "Unexpected manifest")
    version = manifest["version"]
    if manifest["product"] == "android":
        version += f'+{manifest["versionCode"]}'
    check(tag == release_tag(manifest["product"], version), "Tag mismatch")
    if manifest["product"] == "android":
        name = f'rider-core-temp-{tag}-arm64-release.apk'
    else:
        check(manifest.get("model") == FIRMWARE_MODEL and "board" not in manifest and
              manifest["partition"] == "rlog64-v1" and manifest["method"] == "jl-rcsp-single-bank",
              "Wrong target")
        name = f'{FIRMWARE_MODEL}-{version}.ufw'
    check(manifest["asset"]["name"] == name and manifest["asset"]["size"] == (folder / name).stat().st_size,
          "Unexpected release binary")
    assets = [manifest["asset"]["name"], "update.json", "SHA256SUMS"]
    check(set(p.name for p in folder.iterdir()) == set(assets), "Unexpected public assets")
    verify_inputs(folder, assets[:2])
    hashes = {name: "sha256:" + digest(folder / name) for name in assets}
    check(hashes[assets[0]] == "sha256:" + manifest["asset"]["sha256"], "Payload changed")
    reject_duplicate(tag)
    api("git/refs", "POST", dict(ref="refs/tags/" + tag, sha=sha))
    draft = api("releases", "POST", dict(tag_name=tag, target_commitish=sha, name=tag,
                                         body=manifest["notes"], draft=True, prerelease=False))
    path = f'releases/{int(draft["id"])}'
    for name in assets:
        api(path + "/assets?name=" + name, "POST", upload=folder / name)
    current = api(path)
    check(current["draft"] and current["tag_name"] == tag and not current["prerelease"]
          and current["body"].replace("\r\n", "\n") == manifest["notes"].replace("\r\n", "\n")
          and len(current["assets"]) == 3 and
          {a["name"]: a["digest"] for a in current["assets"] if a["state"] == "uploaded"} == hashes,
          "Draft or uploaded asset changed")
    check(api("git/ref/tags/" + tag)["object"]["sha"] == sha, "Tag moved")
    published = api(path, "PATCH", {"draft": False, "make_latest": "false"})
    check(not published["draft"] and api("git/ref/tags/" + tag)["object"]["sha"] == sha,
          "Verify published release")
    return published["html_url"]


if __name__ == "__main__":
    tag, sha = publication_target(os.environ)
    url = publish(tag, sha, Path("bundle"))
    print(url)
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as summary:
        print(f"Published [{tag}]({url}) · {sha}", file=summary)
