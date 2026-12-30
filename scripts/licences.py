#!/usr/bin/env python3
"""Writes rust/LICENSES/libraries.txt: every Rust library that is compiled into the app, with its
licence texts. With --check it only says whether the file is what it would write."""
import json, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RUST, OUT = os.path.join(ROOT, "rust"), os.path.join(ROOT, "rust/LICENSES/libraries.txt")
TARGET = "aarch64-apple-darwin"


def run(*words):
    return subprocess.run(["cargo", *words], cwd=RUST, check=True, capture_output=True, text=True).stdout


tree = run("tree", "-p", "chat-bridge", "-e", "normal", "--target", TARGET, "--prefix", "none", "--format", "{p}", "--locked")
shipped = {tuple(line.split()[:2]) for line in tree.splitlines() if line.strip() and "(proc-macro)" not in line}
packages = json.loads(run("metadata", "--format-version", "1", "--locked", "--filter-platform", TARGET))["packages"]
texts, missing = {}, []
for package in sorted(packages, key=lambda one: (one["name"], one["version"])):
    if not package["source"] or (package["name"], "v" + package["version"]) not in shipped:
        continue
    folder = os.path.dirname(package["manifest_path"])
    files = sorted(name for name in os.listdir(folder) if name.upper().startswith(("LICENSE", "LICENCE", "COPYING", "NOTICE", "UNLICENSE")) and os.path.isfile(os.path.join(folder, name)))
    label = f"{package['name']} {package['version']} ({package['license'] or 'see its text'})"
    if not files:
        missing.append(f"{label}\n    {'; '.join(package['authors']) or 'authors: see the repository'}\n    {package['repository'] or ''}")
    for name in files:
        with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as file:
            text = "\n".join(line.rstrip() for line in file.read().strip().splitlines())
        texts.setdefault(text, []).append(label)

line = "=" * 80
parts = ["Libraries that are compiled into Matter Moka, and their licences. Written by scripts/licences.py.\n"
         "The source of each is at https://crates.io/crates/<name>, unchanged; this holds for those under the MPL-2.0 too."]
for text, labels in sorted(texts.items(), key=lambda one: one[1][0]):
    parts.append(f"{line}\n" + "\n".join(labels) + f"\n{line}\n\n{text}")
if missing:
    parts.append(f"{line}\nWithout a licence text in their package, under the licence that is named\n{line}\n\n" + "\n".join(missing))
new = "\n\n".join(parts) + "\n"
if "--check" in sys.argv:
    old = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
    if old != new:
        sys.exit("rust/LICENSES/libraries.txt is not up to date: run scripts/licences.py")
else:
    with open(OUT, "w", encoding="utf-8") as file:
        file.write(new)
    print(f"{sum(map(len, texts.values()))} texts, {len(texts)} different, {len(missing)} without one")
