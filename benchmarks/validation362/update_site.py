"""Publish a completed v3.6.2 after/results.json to the standalone developer site."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

SITE = Path(__file__).resolve().parents[2] / "docs" / "index.html"
CASES = {"parents", "direct", "entry", "shared", "distinct", "changed", "prior", "reject", "mixed", "empty"}
FIELDS = ("cpu", "elapsed", "queries", "dml")
DETAIL = ("calls", "reused", "entryReuses", "prepare", "plan", "evaluate")


def clean(report, runs):
    if report.get("issues") or runs < 1:
        raise ValueError("Resolve benchmark issues and specify a positive run count.")
    rows, jobs, cases = [], set(), set()
    for item in report["samples"]:
        provider, case, level = item["key"].split("_")
        if provider not in ("native", "memory") or case not in CASES or level not in ("off", "basic", "profile"):
            raise ValueError(item["key"])
        if not item["job"] or item["job"] in jobs:
            raise ValueError("Expected distinct job IDs.")
        jobs.add(item["job"])
        cases.add(case)
        row = {"key": item["key"]}
        for k in FIELDS + (DETAIL if level == "profile" else ()):
            if type(item[k]) is not int or item[k] < 0:
                raise ValueError(k)
            row[k] = item[k]
        rows.append(row)
    expected = Counter({f"{p}_{c}_{l}": runs for p in ("native", "memory") for c in cases
                        for l in (("off", "basic", "profile") if c == "parents" else ("off", "profile"))})
    if cases not in ({"parents"}, CASES) or Counter(r["key"] for r in rows) != expected:
        raise ValueError("Expected a complete default or --all run with matching --runs.")
    return rows


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    rows = clean(json.loads(args.results.read_text()), args.runs)
    page = SITE.read_text()
    block = "const validation362 = [\n" + ",\n".join(json.dumps(r) for r in rows) + "\n];"
    updated, count = re.subn(r"const validation362 = \[.*?\n\];", block, page, flags=re.S)
    if count != 1:
        raise ValueError("Missing or duplicate benchmark block.")
    SITE.write_text(updated)
    print(f"Published {len(rows)} anonymized samples to {SITE}")
