"""Helpers for the hindfix action, standard library only.

  state.py copy-subset SRC DST   copy the durable part of a hindfix state dir
  state.py outputs SUMMARY_JSON  print step outputs (name=value lines) from summary.json

The durable part is what is worth keeping between runs and small enough for a
branch: tasks/, meta.json, runs/<id>/results.jsonl and runs/<id>/patches/.
Logs, validation logs, the repo clone and the report files are left out.
Copying never deletes: files already in DST that SRC lacks are kept (so runs
from other workflow runs survive), files in both are overwritten from SRC.
"""
from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path


def durable_files(src: Path):
    meta = src / "meta.json"
    if meta.is_file():
        yield meta
    tasks = src / "tasks"
    if tasks.is_dir():
        yield from (p for p in sorted(tasks.rglob("*")) if p.is_file())
    runs = src / "runs"
    if runs.is_dir():
        for run in sorted(p for p in runs.iterdir() if p.is_dir()):
            results = run / "results.jsonl"
            if results.is_file():
                yield results
            patches = run / "patches"
            if patches.is_dir():
                yield from (p for p in sorted(patches.rglob("*")) if p.is_file())


def copy_subset(src: Path, dst: Path) -> int:
    n = 0
    for f in durable_files(src):
        if f.is_symlink():  # never follow links out of the state dir
            continue
        target = dst / f.relative_to(src)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(f, target)
        n += 1
    return n


def outputs(summary_path: Path) -> dict[str, str]:
    data = json.loads(summary_path.read_text())
    results = {
        name: {k: a.get(k) for k in ("resolved", "total", "pct", "cost_usd", "cost_estimated")}
        for name, a in data.get("agents", {}).items()
    }
    return {
        "controls-ok": "true" if data.get("controls_ok") else "false",
        "results": json.dumps(results, separators=(",", ":"), sort_keys=True),
    }


def main(argv: list[str]) -> int:
    if len(argv) == 3 and argv[0] == "copy-subset":
        src, dst = Path(argv[1]), Path(argv[2])
        if not src.is_dir():
            print(f"copy-subset: no such directory {src}", file=sys.stderr)
            return 1
        print(copy_subset(src, dst))
        return 0
    if len(argv) == 2 and argv[0] == "outputs":
        for k, v in outputs(Path(argv[1])).items():
            print(f"{k}={v}")
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
