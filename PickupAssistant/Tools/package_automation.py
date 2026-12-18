"""Check an Apple-exported .shortcut before copying it into the iOS 27 resources.

Checks the signed payload and expected actions. Apple's Shortcuts app checks
certificate trust at import. Never publish the unsigned source plist.
"""
import argparse
import hashlib
import json
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path
from make_shortcut import KEYWORDS, TRIGGER, workflow


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def read_payload(path):
    data = path.read_bytes()
    require(data.startswith(b"AEA1"), "A signed shortcut export is required")
    size = int.from_bytes(data[8:12], "little")
    certificate = plistlib.loads(data[12:12 + size])["SigningCertificateChain"][0]
    with tempfile.TemporaryDirectory() as directory:
        key = Path(directory) / "public.pem"
        key.write_bytes(subprocess.check_output(
            ["openssl", "x509", "-inform", "DER", "-pubkey", "-noout"], input=certificate))
        archive = subprocess.check_output(
            ["aea", "decrypt", "-i", str(path), "-sign-pub", str(key)])
        entries = subprocess.check_output(["aa", "list"], input=archive).decode().splitlines()
        require([n for n in entries if n] == ["Shortcut.wflow"], "Unexpected attached files")
        return plistlib.loads(archive[archive.index(b"bplist00"):])


def validate(record, reference):
    def clean(value):
        if isinstance(value, list):
            return [clean(item) for item in value]
        if isinstance(value, dict):
            return {k: clean(v) for k, v in value.items() if k not in ("UUID", "WFTriggerUUID")}
        return value
    require(not record.get("WFWorkflowImportQuestions"), "Unexpected import questions")
    def triggers(value):
        items = value.get("WFWorkflowTriggers", [])
        ids = [item.get("WFTriggerUUID") for item in items]
        require(all(ids) and len(ids) == len(set(ids)), "Missing or duplicate trigger ID")
        # The editor may reorder independent triggers. Never reorder workflow actions.
        return sorted(plistlib.dumps(clean(item)) for item in items)
    require(triggers(record) == triggers(reference),
            "Missing or changed message trigger. Export from iOS 27 or later.")
    require(clean(record["WFWorkflowActions"]) == clean(reference["WFWorkflowActions"]),
            "Unexpected actions, team, parameters or message source")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("file", type=Path)
    parser.add_argument("--link")
    parser.add_argument("--published", type=Path, help="The public record's downloaded workflow")
    parser.add_argument("--multi", action="store_true", help="Require all independent keyword triggers")
    parser.add_argument("--install", action="store_true")
    args = parser.parse_args()
    source = Path(__file__).parent / "取件助手短信自动化.plist"
    reference = plistlib.loads(source.read_bytes())
    if args.multi:
        app = reference["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["AppIntentDescriptor"]
        reference = workflow(app["TeamIdentifier"], app["BundleIdentifier"], multi=True)
    payload = read_payload(args.file)
    validate(payload, reference)
    if args.published:
        public = args.published.read_bytes()
        validate(plistlib.loads(public), reference)
    if args.link:
        require(args.published, "Supply the downloaded record for this link")
        require(re.fullmatch(r"https://www\.icloud\.com/shortcuts/[0-9a-fA-F]{32}", args.link),
                "Expected a public iCloud shortcut link")
    digest = hashlib.sha256(args.file.read_bytes()).hexdigest()
    if args.install:
        require(bool(args.link) == bool(args.published), "Provide both public record and link, or neither for offline installation")
        directory = source.parent.parent / "App" / "Shortcut27"
        directory.mkdir(exist_ok=True)
        # Without a fresh link, use the verified offline file only. Do not link to the old rule.
        snapshot = public if args.published else plistlib.dumps(payload, fmt=plistlib.FMT_BINARY)
        (directory / "Published.plist").write_bytes(snapshot)
        (directory / "取件助手短信自动化.shortcut").write_bytes(args.file.read_bytes())
        release = {"sha256": digest, "publishedSHA256": hashlib.sha256(snapshot).hexdigest(),
                   "keywords": KEYWORDS if args.multi else [TRIGGER]}
        if args.link:
            release["link"] = args.link
        (directory / "Release.json").write_text(json.dumps(release, ensure_ascii=False, indent=2) + "\n")
    print("Verified independent message triggers:", len(payload["WFWorkflowTriggers"]), digest)


if __name__ == "__main__":
    main()
