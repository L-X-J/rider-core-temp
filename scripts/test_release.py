"""Offline publication contract. Never contact GitHub or load signing material."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import publish_release as publisher
from release_bundle import check_increase, digest, prepare, release_notes, release_tag, version_at

SHA = "a" * 40
TAG = "firmware-OCBT-T1-0.6.2"


class ReleaseTest(unittest.TestCase):
    def test_only_master_push_from_product_workflow_can_publish(self):
        def caller(product):
            return f"{publisher.REPO}/.github/workflows/{product}-release.yml@refs/heads/master"

        env = dict(GITHUB_REPOSITORY=publisher.REPO, GITHUB_REF="refs/heads/master",
                   GITHUB_EVENT_NAME="push", GITHUB_WORKFLOW_REF=caller("android"),
                   GITHUB_SHA=SHA, PRODUCT="android")
        with patch.object(publisher, "build_version", return_value="1.6.0+9") as version:
            self.assertEqual(publisher.publication_target(env), ("android-1.6.0-9", SHA))
            version.assert_called_once_with("android", SHA)
            version.return_value = "0.6.2"
            self.assertEqual(publisher.publication_target(
                dict(env, PRODUCT="firmware", GITHUB_WORKFLOW_REF=caller("firmware"))), (TAG, SHA))

        for edits in [dict(GITHUB_EVENT_NAME="workflow_dispatch"), dict(GITHUB_EVENT_NAME="pull_request"),
                      dict(GITHUB_REF="refs/heads/dev"), dict(GITHUB_REPOSITORY="fork/OpenCoreBodyTemp"),
                      dict(GITHUB_WORKFLOW_REF=caller("firmware")), dict(PRODUCT="unsigned"),
                      dict(GITHUB_SHA="0" * 40), dict(GITHUB_SHA="master")]:
            with self.subTest(edits=edits), self.assertRaises(ValueError):
                publisher.publication_target({**env, **edits})

    def test_notes_use_build_commit_with_automatic_fallback(self):
        path = f"docs/release-notes/{TAG}.md"
        with patch("release_bundle.subprocess.check_output", side_effect=[path, "说明\n"]) as git:
            self.assertEqual(release_notes(SHA, TAG), "说明")
            git.assert_called_with(["git", "show", f"{SHA}:{path}"], text=True)
        with patch("release_bundle.subprocess.check_output", side_effect=["", "修复连接 @test\n"]):
            self.assertEqual(release_notes(SHA, TAG), "修复连接 ＠test")
        with patch("release_bundle.subprocess.check_output", side_effect=["", ""]):
            self.assertEqual(release_notes(SHA, TAG), "OpenCoreBodyTemp " + TAG)

    def test_first_publication_must_also_increase_from_before_push(self):
        self.assertEqual(release_tag("android", "1.6.0+9"), "android-1.6.0-9")
        self.assertEqual(release_tag("firmware", "0.6.2"), TAG)
        check_increase("android-1.5.2-8", "android-1.6.0-9")
        check_increase("firmware-v004-0.5.1", TAG)
        for previous, current in [("android-1.5.2-8", "android-1.6.0-8"),
                                  ("firmware-v004-0.10.0", TAG), (TAG, TAG)]:
            with self.assertRaises(ValueError):
                check_increase(previous, current)

    def test_stable_versions_only(self):
        self.assertEqual(version_at("android", "version: 1.6.0+9"), "1.6.0+9")
        for bad in ["1.6.0+0", "1.06.0+1", "1.6.0-beta+9"]:
            with self.assertRaises(ValueError):
                version_at("android", "version: " + bad)

    def test_versions_increase_per_product(self):
        releases = [{"tag_name": tag} for tag in
                    ("android-1.6.0-9", "firmware-v004-0.9.9", "firmware-v003-3.0.0",
                     "firmware-OCBT-T2-2.0.0")]
        with patch.object(publisher, "api", return_value=releases):
            for tag in ("android-1.7.0-8", "android-2.0.0-9", "firmware-OCBT-T1-0.9.8",
                        "firmware-OCBT-T1-0.9.9"):
                with self.assertRaises(ValueError):
                    publisher.reject_duplicate(tag)
            publisher.reject_duplicate("firmware-OCBT-T1-0.10.0")
            releases.append({"tag_name": "firmware-OCBT-T1-0.11.0"})
            with self.assertRaises(ValueError):
                publisher.reject_duplicate("firmware-OCBT-T1-0.10.0")
            publisher.reject_duplicate("firmware-OCBT-T1-0.12.0")
            publisher.reject_duplicate("android-1.7.0-10")

    def test_bundle_and_automatic_publish(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = "OCBT-T1-0.6.2"
            elf = root / (base + ".elf")
            fw = root / (base + ".fw")
            ufw = root / (base + ".ufw")
            fw.write_bytes(b"private")
            ufw.write_bytes(bytes(256) + b"JLUFW" + bytes(11))
            out = root / "bundle"

            def bundle():
                return prepare("firmware", "0.6.2", SHA, "升级说明", root, out)

            def checksum():
                (root / "SHA256SUMS").write_text("".join(f"{digest(p)}  {p.name}\n" for p in (elf, fw, ufw)))

            for marker in [b"OCBT-T1\0legacy", b"OCBT-T2\0RCT1:v004:rlog64-v1",
                           b"OCBT-T1\0RCT1:v004:rlog64-v1\0RIDER-FACTORY-V004"]:
                elf.write_bytes(b"\x7fELF\x000.6.2\0" + marker + b"\0")
                checksum()
                with self.assertRaises(ValueError):
                    bundle()
            elf.write_bytes(b"\x7fELF\x000.6.2\0OCBT-T1\0RCT1:v004:rlog64-v1\0")
            with self.assertRaises(ValueError):
                bundle()  # mismatched checksums
            checksum()
            manifest = bundle()
            self.assertEqual(manifest["schema"], 2)
            self.assertEqual(manifest["model"], "OCBT-T1")
            self.assertNotIn("board", manifest)
            self.assertEqual(json.loads((out / "update.json").read_text()), manifest)
            self.assertEqual((out / ufw.name).read_bytes(), ufw.read_bytes())
            self.assertEqual({p.name for p in out.iterdir()}, {"update.json", "SHA256SUMS", ufw.name})
            for wrong_tag, wrong_sha in [(TAG, "b" * 40), ("android-1.6.0-9", SHA),
                                         ("firmware-v004-0.6.1", SHA)]:
                with patch.object(publisher, "api") as api, self.assertRaises(ValueError):
                    publisher.publish(wrong_tag, wrong_sha, out)
                api.assert_not_called()
            self.simulate(out, TAG, SHA)
            (out / "update.json").write_text(json.dumps({**manifest, "schema": 1}))
            with patch.object(publisher, "api") as api, self.assertRaisesRegex(ValueError, "Unexpected manifest"):
                publisher.publish(TAG, SHA, out)
            api.assert_not_called()
            for fields in ({"model": "OCBT-T2"}, {"board": "v004"}):
                (out / "update.json").write_text(json.dumps({**manifest, **fields}))
                with patch.object(publisher, "api") as api, self.assertRaisesRegex(ValueError, "Wrong target"):
                    publisher.publish(TAG, SHA, out)
                api.assert_not_called()
            (out / "update.json").write_text(json.dumps({**manifest, "notes": "changed"}))
            with patch.object(publisher, "api") as api, self.assertRaises(ValueError):
                publisher.publish(TAG, SHA, out)
            api.assert_not_called()

    def simulate(self, out, tag, sha):
        manifest = json.loads((out / "update.json").read_text())
        for scenario in ("duplicate", "changed-tag", "bad-upload", "ok"):
            calls, assets = [], []

            def github(path, method="GET", data=None, upload=None):
                calls.append((method, path))
                if path.startswith("releases?"):
                    return [{"tag_name": tag}] if scenario == "duplicate" else []
                if path == "git/refs":
                    self.assertEqual(data, dict(sha=sha, ref="refs/tags/" + tag))
                elif path == "releases":
                    self.assertTrue(data["draft"])
                    self.assertEqual(data["tag_name"], tag)
                    self.assertEqual(data["target_commitish"], sha)
                    self.assertEqual(data["body"], manifest["notes"])
                    return {"id": 6}
                elif upload:
                    assets.append(dict(name=upload.name, state="uploaded",
                                       digest="wrong" if scenario == "bad-upload" else "sha256:" + digest(upload)))
                elif path == "releases/6" and method == "GET":
                    return dict(assets=assets, draft=True, prerelease=False, tag_name=tag, body=manifest["notes"])
                elif path == "git/ref/tags/" + tag:
                    return {"object": {"sha": "0" * 40 if scenario == "changed-tag" else sha}}
                elif path == "releases/6" and method == "PATCH":
                    self.assertFalse(data["draft"])
                    return dict(draft=False, html_url="simulated")
                else:
                    self.fail(path)

            with patch.object(publisher, "api", side_effect=github):
                if scenario == "ok":
                    self.assertEqual(publisher.publish(tag, sha, out), "simulated")
                    self.assertEqual({a["name"] for a in assets},
                                     {"update.json", "SHA256SUMS", manifest["asset"]["name"]})
                    self.assertIn(("PATCH", "releases/6"), calls)
                else:
                    with self.assertRaises(ValueError):
                        publisher.publish(tag, sha, out)
                    self.assertNotIn(("PATCH", "releases/6"), calls)
                    if scenario == "duplicate":
                        self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()
