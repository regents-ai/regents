# /// script
# requires-python = ">=3.12,<3.13"
# dependencies = ["numpy==2.3.5", "onnxruntime==1.23.2", "scipy==1.16.3", "scikit-learn==1.7.2", "tokenizers==0.22.1", "threadpoolctl==3.6.0"]
# ///
"""Run uv run scripts/techtree_case_maps.py from platform after adding Train reports."""

import json

import numpy as np
from threadpoolctl import threadpool_limits

from semantic_grid import MODEL, REVISION, ROOT, embed, layout

DATA = ROOT / "priv/techtree"


def main():
    # Revisions with identical public names share a layout, regardless of their scores.
    sets = {}
    for path in sorted((DATA / "train").glob("*.json")):
        cases = json.loads(path.read_text())["final"]
        names = tuple(sorted(row["case"] for row in cases))
        sets.setdefault(names, []).append(path.stem)

    names = sorted(set().union(*sets))
    vectors = dict(zip(names, embed([name.replace("-", " ") for name in names])))
    maps = []
    for cases, reports in sets.items():
        positions, nearest = layout(np.array([vectors[name] for name in cases]))
        # Neighbor indices refer to the same alphabetically ordered list.
        cells = {name: [x, y, near] for name, (x, y), near in zip(cases, positions, nearest)}
        maps.append({"reports": reports, "cells": cells})

    output = {"model": f"{MODEL}@{REVISION}", "maps": maps}
    (DATA / "case_maps.json").write_text(json.dumps(output, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    with threadpool_limits(limits=1):
        main()
