import json
import joblib
import numpy as np
import pandas as pd
from sklearn.ensemble import HistGradientBoostingRegressor
from sklearn.linear_model import Ridge
from sklearn.metrics import mean_absolute_error, r2_score, root_mean_squared_error
from sklearn.pipeline import Pipeline

from ml.config import (
    ARTIFACTS_DIR,
    METRICS_ARTIFACT_PATH,
    MODEL_ARTIFACT_PATH,
    RANDOM_STATE,
)
from ml.data_loader import load_training_data
from ml.features import build_preprocessor, split_dataset


def build_models() -> dict[str, Pipeline]:
    """Create candidate end-to-end Pipelines (preprocessor + estimator)."""
    ridge_pipeline = Pipeline(
        steps=[
            ("preprocessor", build_preprocessor(scale_numeric=True)),
            ("model", Ridge(alpha=1.0)),
        ]
    )

    hgb_pipeline = Pipeline(
        steps=[
            ("preprocessor", build_preprocessor(scale_numeric=False)),
            (
                "model",
                HistGradientBoostingRegressor(
                    max_iter=300,
                    learning_rate=0.05,
                    max_leaf_nodes=31,
                    random_state=RANDOM_STATE,
                ),
            ),
        ]
    )

    return {
        "ridge_baseline": ridge_pipeline,
        "hist_gradient_boosting": hgb_pipeline,
    }

def evaluate_model(
    model: Pipeline,
    X_test: pd.DataFrame,
    y_test: pd.Series,
    raw_price_test: pd.Series,
) -> dict[str, float]:
    """Evaluate predictions on both log_price (training scale) and USD price (business scale)."""
    y_pred_log = model.predict(X_test)

    # Convert log_price predictions back to dollar prices (clamped at 0 for safety)
    y_pred_dollar = np.maximum(np.exp(y_pred_log), 0.0)

    return {
        "log_rmse": float(root_mean_squared_error(y_test, y_pred_log)),
        "log_mae": float(mean_absolute_error(y_test, y_pred_log)),
        "log_r2": float(r2_score(y_test, y_pred_log)),
        "dollar_rmse": float(root_mean_squared_error(raw_price_test, y_pred_dollar)),
        "dollar_mae": float(mean_absolute_error(raw_price_test, y_pred_dollar)),
    }

def train_and_save() -> dict[str, dict[str, float]]:
    """Train all candidate models, evaluate on holdout test set, and save the winner."""
    X, y, raw_price = load_training_data()
    X_train, X_test, y_train, y_test, _, raw_price_test = split_dataset(
        X, y, raw_price
    )

    models = build_models()
    results: dict[str, dict[str, float]] = {}

    for name, pipeline in models.items():
        pipeline.fit(X_train, y_train)
        results[name] = evaluate_model(pipeline, X_test, y_test, raw_price_test)

    # Select the model with the lowest holdout log_rmse
    best_model_name = min(results, key=lambda m: results[m]["log_rmse"])
    best_pipeline = models[best_model_name]

    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    joblib.dump(best_pipeline, MODEL_ARTIFACT_PATH)

    summary = {
        "best_model": best_model_name,
        "train_rows": int(len(X_train)),
        "test_rows": int(len(X_test)),
        "metrics": results,
    }
    METRICS_ARTIFACT_PATH.write_text(json.dumps(summary, indent=2), encoding="utf-8")

    return summary


if __name__ == "__main__":
    report = train_and_save()
    print(json.dumps(report, indent=2))
