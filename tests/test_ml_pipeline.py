import numpy as np
import pandas as pd
import pytest

from ml.config import (
    ALL_FEATURE_COLS,
    BOOLEAN_FEATURES,
    CATEGORICAL_FEATURES,
    FORBIDDEN_FEATURE_COLS,
    ID_COL,
    NUMERIC_FEATURES,
    RAW_PRICE_COL,
    TARGET_COL,
)
from ml.features import build_preprocessor, split_dataset
from ml.train import build_models, evaluate_model


@pytest.fixture
def sample_ml_dataframe() -> pd.DataFrame:
    """Create a synthetic 20-row DataFrame matching mart_ml_pricing_features schema."""
    rng = np.random.default_rng(42)
    n_rows = 20

    data: dict[str, object] = {
        ID_COL: [f"id_{i}" for i in range(n_rows)],
        RAW_PRICE_COL: rng.uniform(50.0, 500.0, size=n_rows),
    }
    data[TARGET_COL] = np.log(data[RAW_PRICE_COL])  # type: ignore[arg-type]

    for col in NUMERIC_FEATURES:
        values = rng.normal(loc=10.0, scale=3.0, size=n_rows)
        values[0] = np.nan  # Inject a deliberate null to test imputation + indicators
        data[col] = values

    for col in BOOLEAN_FEATURES:
        data[col] = rng.choice([True, False], size=n_rows)

    for col in CATEGORICAL_FEATURES:
        data[col] = rng.choice(["Manhattan", "Brooklyn", "Queens"], size=n_rows)

    return pd.DataFrame(data)


def test_no_leakage_between_features_and_blocked_columns() -> None:
    """Verify allowlisted model features never overlap with targets, IDs, or leaky columns."""
    feature_set = set(ALL_FEATURE_COLS)
    blocked_set = set(FORBIDDEN_FEATURE_COLS) | {TARGET_COL, RAW_PRICE_COL, ID_COL}

    assert feature_set.isdisjoint(blocked_set)
    assert len(ALL_FEATURE_COLS) == len(feature_set)


def test_preprocessor_handles_nulls_and_unseen_categories(
    sample_ml_dataframe: pd.DataFrame,
) -> None:
    """Verify ColumnTransformer imputes nulls cleanly and ignores unseen test categories."""
    X = sample_ml_dataframe[ALL_FEATURE_COLS]
    y = sample_ml_dataframe[TARGET_COL]
    raw_price = sample_ml_dataframe[RAW_PRICE_COL]

    X_train, X_test, _, _, _, _ = split_dataset(X, y, raw_price)

    X_test_unseen = X_test.copy()
    X_test_unseen.iloc[0, X_test_unseen.columns.get_loc(CATEGORICAL_FEATURES[0])] = (
        "Staten_Island_Unseen"
    )

    preprocessor = build_preprocessor(scale_numeric=True)
    X_train_t = preprocessor.fit_transform(X_train)
    X_test_t = preprocessor.transform(X_test_unseen)

    assert X_train_t.shape[1] == X_test_t.shape[1]
    assert not np.isnan(X_train_t).any()
    assert not np.isnan(X_test_t).any()


def test_end_to_end_models_fit_and_evaluate(
    sample_ml_dataframe: pd.DataFrame,
) -> None:
    """Verify both candidate pipelines fit, predict finite values, and return expected metrics."""
    X = sample_ml_dataframe[ALL_FEATURE_COLS]
    y = sample_ml_dataframe[TARGET_COL]
    raw_price = sample_ml_dataframe[RAW_PRICE_COL]

    X_train, X_test, y_train, y_test, _, raw_price_test = split_dataset(
        X, y, raw_price
    )

    models = build_models()
    expected_metric_keys = {"log_rmse", "log_mae", "log_r2", "dollar_rmse", "dollar_mae"}

    for name, pipeline in models.items():
        pipeline.fit(X_train, y_train)
        metrics = evaluate_model(pipeline, X_test, y_test, raw_price_test)

        assert set(metrics.keys()) == expected_metric_keys
        assert all(np.isfinite(val) for val in metrics.values()), f"Non-finite metric in {name}"


