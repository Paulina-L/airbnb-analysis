import pandas as pd
import numpy as np
from sqlalchemy import create_engine, text

from ml.config import (
    ALL_FEATURE_COLS,
    BOOLEAN_FEATURES,
    CATEGORICAL_FEATURES,
    FORBIDDEN_FEATURE_COLS,
    ID_COL,
    MART_SCHEMA,
    MART_TABLE,
    NUMERIC_FEATURES,
    RAW_PRICE_COL,
    TARGET_COL,
    get_database_url,
)


def validate_mart_dataframe(df: pd.DataFrame) -> None:
    """Run defensive schema and data-integrity assertions on the mart DataFrame."""
    if df.empty:
        raise ValueError(f"{MART_SCHEMA}.{MART_TABLE} returned 0 rows.")

    expected_cols = set(ALL_FEATURE_COLS + [ID_COL, TARGET_COL, RAW_PRICE_COL])
    missing_cols = expected_cols - set(df.columns)
    if missing_cols:
        raise ValueError(f"Missing expected columns from mart: {sorted(missing_cols)}")

    if df[ID_COL].duplicated().any():
        raise ValueError(f"Duplicate {ID_COL} values detected in mart.")

    if df[TARGET_COL].isna().any():
        raise ValueError(f"Null values detected in target column '{TARGET_COL}'.")


def prepare_features_and_target(
    df: pd.DataFrame,
) -> tuple[pd.DataFrame, pd.Series, pd.Series]:
    """
    Validate raw mart DataFrame, enforce clean dtypes, and separate X, y (log_price),
    and raw_price (for dollar-scale evaluation only).
    """
    validate_mart_dataframe(df)

    # Guardrail: guarantee forbidden columns never enter X
    overlap = set(ALL_FEATURE_COLS) & FORBIDDEN_FEATURE_COLS
    if overlap:
        raise AssertionError(f"Leakage guardrail triggered: {overlap} found in feature list.")

    X = df[ALL_FEATURE_COLS].copy()

    # Cast PostgreSQL numeric/Decimal columns to float64 and booleans to int64
    for col in NUMERIC_FEATURES:
        X[col] = pd.to_numeric(X[col], errors="raise").astype("float64")

    for col in BOOLEAN_FEATURES:
        X[col] = X[col].astype("int64")

    for col in CATEGORICAL_FEATURES:
        X[col] = X[col].astype("object").where(X[col].notna(), np.nan)

    y = pd.to_numeric(df[TARGET_COL], errors="raise").astype("float64")
    raw_price = pd.to_numeric(df[RAW_PRICE_COL], errors="raise").astype("float64")

    return X, y, raw_price


def load_training_data() -> tuple[pd.DataFrame, pd.Series, pd.Series]:
    """Query PostgreSQL mart table and return validated (X, y, raw_price)."""
    engine = create_engine(get_database_url())
    query = text(f"SELECT * FROM {MART_SCHEMA}.{MART_TABLE}")

    with engine.connect() as conn:
        df = pd.read_sql(query, conn)

    return prepare_features_and_target(df)


if __name__ == "__main__":
    X, y, raw_price = load_training_data()
    print(f"Loaded {len(X):,} rows x {X.shape[1]} features from {MART_SCHEMA}.{MART_TABLE}")
    print(f"Target ({TARGET_COL}) mean={y.mean():.3f}, std={y.std():.3f}")
    print(f"Raw price median=${raw_price.median():.2f}, mean=${raw_price.mean():.2f}")
