"""Candidate baseline models. Each predicts a car's normal value of a target from the
conditions, and exports to JSON that can be evaluated without scikit-learn.

Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
ml/model.py: the ridge model and the condition-median ("regime") model are his two
candidates; PulseDrive adds outside temperature and AC to the conditions and a
Random Forest as the compared model (report, Chapter 1).
"""
from __future__ import annotations

import math

import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestRegressor
from sklearn.linear_model import Ridge

from .targets import Target

MIN_CELL = 20


def condition_cell(frame: pd.DataFrame) -> pd.Series:
    """Driving state | AC | 5 °C band of outside temperature."""
    ambient = frame["ambient_c"] if "ambient_c" in frame else pd.Series(np.nan, index=frame.index)
    band = ambient.map(lambda a: "na" if pd.isna(a) else str(int(math.floor(a / 5) * 5)))
    ac = frame["ac"] if "ac" in frame else pd.Series("unknown", index=frame.index)
    return frame["state"].astype(str) + "|" + ac.astype(str) + "|" + band


def _matrix(frame: pd.DataFrame, features) -> np.ndarray:
    return frame[list(features)].to_numpy(dtype=float)


class RidgeModel:
    name = "ridge"

    def fit(self, frame: pd.DataFrame, target: Target) -> None:
        self.features = list(target.features)
        x = _matrix(frame, self.features)
        self.mean = x.mean(axis=0)
        self.scale = np.where(x.std(axis=0) > 1e-9, x.std(axis=0), 1.0)
        self.model = Ridge(alpha=1.0).fit((x - self.mean) / self.scale,
                                          frame[target.column].to_numpy(dtype=float))

    def predict(self, frame: pd.DataFrame) -> np.ndarray:
        return self.model.predict((_matrix(frame, self.features) - self.mean) / self.scale)

    def to_json(self) -> dict:
        return {"algorithm": self.name, "features": self.features,
                "mean": self.mean.tolist(), "scale": self.scale.tolist(),
                "coef": self.model.coef_.tolist(), "intercept": float(self.model.intercept_)}


class CellMedianModel:
    name = "cell_median"

    def fit(self, frame: pd.DataFrame, target: Target) -> None:
        values = frame[target.column].astype(float)
        cells = condition_cell(frame)
        self.global_median = float(values.median())
        groups = values.groupby(cells)
        self.cells = {key: float(group.median()) for key, group in groups
                      if len(group) >= MIN_CELL}

    def predict(self, frame: pd.DataFrame) -> np.ndarray:
        return condition_cell(frame).map(
            lambda c: self.cells.get(c, self.global_median)).to_numpy(dtype=float)

    def to_json(self) -> dict:
        return {"algorithm": self.name, "cells": self.cells, "global": self.global_median}


class ForestModel:
    name = "forest"

    def fit(self, frame: pd.DataFrame, target: Target) -> None:
        self.features = list(target.features)
        self.model = RandomForestRegressor(
            n_estimators=100, max_depth=8, min_samples_leaf=20, random_state=0, n_jobs=1)
        self.model.fit(_matrix(frame, self.features), frame[target.column].to_numpy(dtype=float))

    def predict(self, frame: pd.DataFrame) -> np.ndarray:
        return self.model.predict(_matrix(frame, self.features))

    def to_json(self) -> dict:
        trees = []
        for estimator in self.model.estimators_:
            tree = estimator.tree_
            trees.append({
                "left": tree.children_left.tolist(),
                "right": tree.children_right.tolist(),
                "feature": tree.feature.tolist(),
                "threshold": tree.threshold.tolist(),
                "value": tree.value[:, 0, 0].tolist(),
            })
        return {"algorithm": self.name, "features": self.features, "trees": trees}


def candidates() -> list:
    return [RidgeModel(), CellMedianModel(), ForestModel()]


def predict_from_json(model: dict, frame: pd.DataFrame) -> np.ndarray:
    """Evaluates an exported model; the app's evaluator must match this."""
    algorithm = model["algorithm"]
    if algorithm == "ridge":
        x = (_matrix(frame, model["features"]) - np.array(model["mean"])) / np.array(model["scale"])
        return x @ np.array(model["coef"]) + model["intercept"]
    if algorithm == "cell_median":
        cells, fallback = model["cells"], model["global"]
        return condition_cell(frame).map(lambda c: cells.get(c, fallback)).to_numpy(dtype=float)
    if algorithm == "forest":
        x = _matrix(frame, model["features"])
        total = np.zeros(len(x))
        rows = np.arange(len(x))
        for tree in model["trees"]:
            left, right = np.array(tree["left"]), np.array(tree["right"])
            feature, threshold = np.array(tree["feature"]), np.array(tree["threshold"])
            node = np.zeros(len(x), dtype=int)
            while True:
                inner = left[node] != -1
                if not inner.any():
                    break
                idx = rows[inner]
                go_left = x[idx, feature[node[idx]]] <= threshold[node[idx]]
                node[idx] = np.where(go_left, left[node[idx]], right[node[idx]])
            total += np.array(tree["value"])[node]
        return total / len(model["trees"])
    raise ValueError(f"Unknown model algorithm {algorithm}")
