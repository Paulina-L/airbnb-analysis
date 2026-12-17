"""5-fold cross-validation comparison for the NYC Airbnb pricing pipeline."""

from __future__ import annotations

import json
from pathlib import Path

import pandas as pd
from sklearn.ensemble import HistGradientBoostingRegressor
from sklearn.linear_model import Ridge
from sklearn.model_selection import KFold, cross_validate
from sklearn.pipeline import Pipeline

from ml.data_loader import load_training_data
from ml.features import build_preprocessor


def build_models() -> dict[str, Pipeline]:
    return {
        "ridge_baseline": Pipeline(
            [
                ("prep", build_preprocessor()),
                ("model", Ridge()),
            ]
        ),
        "hist_gradient_boosting": Pipeline(
            [
                ("prep", build_preprocessor()),
                ("model", HistGradientBoostingRegressor(random_state=42)),
            ]
        ),
    }


def run_cv_comparison(
    X: pd.DataFrame,
    y: pd.Series,
    n_splits: int = 5,
    random_state: int = 42,
) -> dict[str, dict[str, float]]:
    """Run 5-fold KFold CV and return mean/std metrics on log_price."""
    scoring = {
        "rmse": "neg_root_mean_squared_error",
        "mae": "neg_mean_absolute_error",
        "r2": "r2",
    }

    kf = KFold(n_splits=n_splits, shuffle=True, random_state=random_state)
    results: dict[str, dict[str, float]] = {}

    for name, pipe in build_models().items():
        scores = cross_validate(
            pipe,
            X,
            y,
            cv=kf,
            scoring=scoring,
            n_jobs=-1,
            return_train_score=False,
        )
        results[name] = {
            "log_rmse_mean": float(-scores["test_rmse"].mean()),
            "log_rmse_std": float(scores["test_rmse"].std()),
            "log_mae_mean": float(-scores["test_mae"].mean()),
            "log_mae_std": float(scores["test_mae"].std()),
            "log_r2_mean": float(scores["test_r2"].mean()),
            "log_r2_std": float(scores["test_r2"].std()),
        }

    return results


def main() -> None:
    X, y, raw_price = load_training_data()
    print(
        f"Loaded {len(X):,} rows x {X.shape[1]} features "
        f"(median price: ${raw_price.median():.2f})"
    )

    results = run_cv_comparison(X, y)
    print(json.dumps(results, indent=2))

    artifacts_dir = Path("artifacts")
    artifacts_dir.mkdir(exist_ok=True)
    out_path = artifacts_dir / "cv_evaluation.json"
    out_path.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"Saved CV evaluation to {out_path}")


if __name__ == "__main__":
    main()
