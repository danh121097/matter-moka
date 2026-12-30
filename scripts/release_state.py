"""Retain one verified build and its PR across interruptions during publication."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tempfile

from release_github import require


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(folder, image, record):
    # Both files must be available before asking GitHub to merge. The private
    # copy survives a lost merge response, a new checkout or a failed upload.
    with tempfile.TemporaryDirectory(dir=folder.parent) as tmp:
        copy = Path(tmp) / image.name
        shutil.copyfile(image, copy)
        require(digest(copy) == record["digest"], "Signed image changed before merge.")
        (Path(tmp) / "request.json").write_text(json.dumps(record))
        Path(tmp).rename(folder)


def restore(folder, image, previous, version):
    require(not folder.is_symlink() and not (folder / "request.json").is_symlink()
            and not (folder / image.name).is_symlink(), "Unexpected release cache link.")
    record = json.loads((folder / "request.json").read_text())
    require(record["previous"] == previous and record["version"] == version
            and re.fullmatch(r"[1-9][0-9]*", record["number"])
            and all(re.fullmatch("[0-9a-f]{40}", record[k]) for k in ("base", "tree", "tip")),
            "The saved release does not match. Inspect the PR first.")
    image.parent.mkdir(exist_ok=True)
    with (folder / image.name).open("rb") as src, image.open("xb") as dst:
        shutil.copyfileobj(src, dst)
    require(digest(image) == record["digest"], "Saved DMG does not match the signed build.")
    return record


def save_local(image, output, expected):
    # Never upload from dist. Another process may write there at any time.
    output.parent.mkdir(exist_ok=True)
    require(not output.parent.is_symlink(), "Expected a local dist directory.")
    if not output.exists():
        # Expose a complete, independent copy or leave the name unused.
        with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
            copy = Path(tmp) / image.name
            shutil.copyfile(image, copy)
            require(digest(copy) == expected, "Local image changed.")
            os.link(copy, output)
    require(not output.is_symlink() and digest(output) == expected,
            f"Local image changed. Move {output} to safety before retrying.")
    print(f"{output}\nSHA-256 {expected}", flush=True)


def clear(folder, image):
    (folder / "request.json").unlink()
    (folder / image.name).unlink()
    folder.rmdir()
