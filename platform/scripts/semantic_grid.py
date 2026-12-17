"""Offline placement for Regents semantic grids. Pass short public labels to
embed, then give layout the normalized vectors in stable ID order. It returns
(x, y) half-column and row pairs, plus up to four nearest indices per item.
Use the inline dependencies in techtree_case_maps.py to run a new producer.
"""

from pathlib import Path
from urllib.request import urlretrieve

import numpy as np
import onnxruntime as ort
from scipy.optimize import linear_sum_assignment
from sklearn.manifold import TSNE
from sklearn.preprocessing import normalize
from tokenizers import Tokenizer

ROOT = Path(__file__).resolve().parents[1]
MODEL = "sentence-transformers/all-MiniLM-L6-v2"
REVISION = "1110a243fdf4706b3f48f1d95db1a4f5529b4d41"


def weights(filename):
    path = ROOT / "_build" / REVISION / filename
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        temp = path.with_suffix(".download")
        urlretrieve(f"https://huggingface.co/{MODEL}/resolve/{REVISION}/{filename}", temp)
        temp.replace(path)
    return str(path)


def embed(texts):
    tokenizer = Tokenizer.from_file(weights("tokenizer.json"))
    tokenizer.enable_padding()
    batch = tokenizer.encode_batch(texts)
    ids = np.array([row.ids for row in batch], dtype=np.int64)
    mask = np.array([row.attention_mask for row in batch], dtype=np.int64)
    model = ort.InferenceSession(weights("onnx/model.onnx"), providers=["CPUExecutionProvider"])
    hidden = model.run(None, {
        "input_ids": ids, "attention_mask": mask, "token_type_ids": np.zeros_like(ids)
    })[0]
    # Mean pool the real tokens. Normalization cancels the length divisor.
    return normalize((hidden * mask[:, :, None]).sum(axis=1))


def hexagons(count):
    """Compact hexagonal lattice. One horizontal step is two half-columns."""
    radius = int(np.ceil(np.sqrt(count / 3)))
    slots = [(2 * x + y % 2, y) for x in range(-radius, radius + 1)
             for y in range(-radius, radius + 1)]
    slots.sort(key=lambda p: (p[0] ** 2 + 3 * p[1] ** 2, abs(p[1])))
    grid = np.array(sorted(slots[:count], key=lambda p: (p[1], p[0])))
    return grid - grid.min(axis=0)


def layout(vectors):
    """Project meaning to a grid, choosing the rotation with the best local matches."""
    n = len(vectors)
    if n == 1:
        return [[0, 0]], [[]]
    grid = hexagons(n)
    xy = grid * [0.5, np.sqrt(3) / 2]
    xy -= xy.mean(axis=0)
    points = TSNE(n_components=2, init="pca", random_state=42, perplexity=min(7, n - 1),
                  method="exact", max_iter=1500, learning_rate=30).fit_transform(vectors)
    similarity = vectors @ vectors.T
    np.fill_diagonal(similarity, -np.inf)
    nearest = np.argsort(-similarity, kind="stable")[:, :min(4, n - 1)]
    adjacent = np.isclose(np.linalg.norm(xy[:, None] - xy, axis=-1), 1)

    def assignment(angle):
        c, s = np.cos(angle), np.sin(angle)
        rotated = points @ [[c, -s], [s, c]]
        _, positions = linear_sum_assignment(((rotated[:, None] - xy) ** 2).sum(axis=2))
        hits = adjacent[positions[:, None], positions[nearest]]
        return (hits @ np.array([4, 3, 2, 1])[:nearest.shape[1]]).sum(), positions

    _, positions = max((assignment(a) for a in np.deg2rad(range(0, 180, 5))), key=lambda v: v[0])
    return grid[positions].tolist(), nearest.tolist()
