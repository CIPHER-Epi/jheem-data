#!/usr/bin/env python3
"""Compare this repository's imported files with the source commit in import/manifest.tsv.

Usage (from the repository root):
  python3 -I import/check_source.py [--source-git-dir DIR] [--inventory OUT.tsv]

The source commit's objects must be in DIR (default: this repository, e.g. after
`git fetch --depth=1 https://github.com/tfojo1/jheem_analyses.git <sha>`). This
repository's side is its index (the committed tree in CI).

Checks:
  - every file here whose path exists in the source is byte-identical to it (same blob
    and mode), unless the manifest lists it as edited, and then it must differ;
  - every source file in the import scope is here, or the manifest excludes it;
  - nothing the manifest excludes is here;
  - every other file in the import scope is listed as added.
Exits 1 on any failure. Prints counts and the edited and excluded paths.
"""
import argparse
import subprocess
import sys

MANIFEST = "import/manifest.tsv"


def ls_tree(git_dir, rev):
    out = subprocess.run(["git", "-C", git_dir, "ls-tree", "-r", "-z", rev],
                         check=True, capture_output=True).stdout
    files = {}
    for entry in out.split(b"\0"):
        if entry:
            meta, path = entry.split(b"\t", 1)
            mode, _, blob = meta.split()
            files[path.decode()] = (mode.decode(), blob.decode())
    return files


def ls_index():
    out = subprocess.run(["git", "ls-files", "-s", "-z"], check=True, capture_output=True).stdout
    files = {}
    for entry in out.split(b"\0"):
        if entry:
            meta, path = entry.split(b"\t", 1)
            mode, blob, _ = meta.split()
            files[path.decode()] = (mode.decode(), blob.decode())
    return files


def read_manifest():
    rows = []
    with open(MANIFEST, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            kind, path, reason = (line.split("\t") + ["", ""])[:3]
            rows.append((kind, path, reason))
    return rows


def covers(prefix, path):
    return path == prefix or (prefix.endswith("/") and path.startswith(prefix))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-git-dir", default=".")
    parser.add_argument("--inventory")
    args = parser.parse_args()

    rows = read_manifest()
    sources = [p for k, p, _ in rows if k == "source"]
    if len(sources) != 1 or "@" not in sources[0]:
        sys.exit("The manifest must have one 'source' line: <owner/repo>@<sha>")
    source_repo, source_sha = sources[0].split("@", 1)
    scope = [p for k, p, _ in rows if k in ("scope", "shared")]
    edited = {p: r for k, p, r in rows if k == "edited"}
    excluded = {p: (k, r) for k, p, r in rows if k.startswith("excluded")}
    added = {p for k, p, _ in rows if k == "added"}
    kept = {p for k, p, _ in rows if k == "kept"}

    source = ls_tree(args.source_git_dir, source_sha)
    here = ls_index()
    in_scope = lambda p: any(covers(s, p) for s in scope)
    excluded_by = lambda p: next((e for e in excluded if covers(e, p)), None)

    failures, inventory = [], []
    counts = {"unchanged": 0, "edited": 0, "excluded": 0, "added": 0}
    for path in sorted(set(source) | set(here)):
        src, cur = source.get(path), here.get(path)
        if src and in_scope(path):
            rule = excluded_by(path)
            if rule:
                status = "excluded"
                if cur:
                    failures.append(f"excluded but present: {path}")
            elif not cur:
                status = "missing"
                failures.append(f"in the import scope but neither here nor excluded: {path}")
            elif path in edited:
                status = "edited"
                if cur == src:
                    failures.append(f"listed as edited but identical to the source: {path}")
            else:
                status = "unchanged"
                if cur != src:
                    failures.append(f"differs from the source but not listed as edited: {path} "
                                    f"(source {src[0]} {src[1][:12]}, here {cur[0]} {cur[1][:12]})")
        elif cur and src:
            # Outside the import scope but at a source path: must still be unchanged.
            status = "unchanged" if cur == src else "edited"
            if cur != src and path not in edited:
                failures.append(f"differs from the source but not listed as edited: {path}")
        elif cur and in_scope(path):
            status = "added"
            if path not in added and path not in kept:
                failures.append(f"in the import scope, not in the source, and not listed as added: {path}")
        else:
            continue
        counts[status] = counts.get(status, 0) + 1
        inventory.append((path, status, src[1] if src else "", cur[1] if cur else ""))

    for path in edited:
        if path not in source or path not in here:
            failures.append(f"listed as edited but not in both trees: {path}")
    for path in excluded:
        if not any(covers(path, p) for p in source):
            failures.append(f"listed as excluded but not in the source: {path}")
    for path in added:
        if path not in here or path in source:
            failures.append(f"listed as added but not a new file here: {path}")

    if args.inventory:
        with open(args.inventory, "w", encoding="utf-8") as f:
            f.write("path\tstatus\tsource_blob\tthis_blob\n")
            for row in inventory:
                f.write("\t".join(row) + "\n")

    print(f"Source: {source_repo}@{source_sha}")
    print("Files: " + ", ".join(f"{counts[k]} {k}" for k in ("unchanged", "edited", "excluded", "added")))
    for path in sorted(edited):
        print(f"  edited    {path}")
    for path, (kind, _) in sorted(excluded.items()):
        print(f"  {kind:<22} {path}")
    if failures:
        print(f"\n{len(failures)} failure(s):")
        for failure in failures:
            print(f"  FAIL {failure}")
        sys.exit(1)
    print("Every imported file matches the source, except the edits listed in the manifest.")


if __name__ == "__main__":
    main()
