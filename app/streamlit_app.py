"""Interactive NYC Airbnb Analytics & Pricing Estimator (Streamlit)."""

from __future__ import annotations

import json
import sys
from pathlib import Path

import altair as alt
import joblib
import numpy as np
import pandas as pd
import streamlit as st
from sqlalchemy import create_engine, text

# Ensure repository root is importable when running `streamlit run app/streamlit_app.py`
PROJECT_ROOT = Path(__file__).resolve().parent.parent
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from ml.config import (  # noqa: E402
    ALL_FEATURE_COLS,
    ARTIFACTS_DIR,
    BOOLEAN_FEATURES,
    CATEGORICAL_FEATURES,
    MART_SCHEMA,
    METRICS_ARTIFACT_PATH,
    MODEL_ARTIFACT_PATH,
    NUMERIC_FEATURES,
    get_database_url,
)

ANALYTICS_MART_TABLE = "mart_nyc_airbnb_analytics"
CV_EVALUATION_PATH = ARTIFACTS_DIR / "cv_evaluation.json"

st.set_page_config(
    page_title="NYC Airbnb Analytics & Price Estimator",
    page_icon="🗽",
    layout="wide",
)


@st.cache_resource
def load_model():
    if not MODEL_ARTIFACT_PATH.exists():
        st.error(
            f"Model artifact not found at `{MODEL_ARTIFACT_PATH}`. "
            "Run `python -m ml.train` first."
        )
        st.stop()
    return joblib.load(MODEL_ARTIFACT_PATH)


@st.cache_data
def load_json_artifact(path: Path) -> dict:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {}


@st.cache_data(ttl=300)
def load_analytics_mart() -> pd.DataFrame:
    engine = create_engine(get_database_url())
    query = text(f"SELECT * FROM {MART_SCHEMA}.{ANALYTICS_MART_TABLE}")
    with engine.connect() as conn:
        return pd.read_sql(query, conn)


def build_inference_frame(raw_inputs: dict) -> pd.DataFrame:
    """Build a single-row DataFrame matching ml/data_loader.py dtypes and column order."""
    df = pd.DataFrame([raw_inputs])[ALL_FEATURE_COLS].copy()

    for col in NUMERIC_FEATURES:
        df[col] = pd.to_numeric(df[col], errors="coerce").astype("float64")
    for col in BOOLEAN_FEATURES:
        df[col] = df[col].astype("int64")
    for col in CATEGORICAL_FEATURES:
        df[col] = df[col].astype("object").where(df[col].notna(), np.nan)

    return df


def main() -> None:
    st.title("NYC Airbnb Analytics & Pricing Pipeline")
    st.caption(
        "End-to-end dbt + PostgreSQL + scikit-learn portfolio project | "
        f"Schema: `{MART_SCHEMA}`"
    )

    tab_market, tab_estimator, tab_model = st.tabs(
        ["📊 Market Overview", "💵 Price Estimator", "🧪 Model Evaluation"]
    )

    # ------------------------------------------------------------------
    # TAB 1: MARKET OVERVIEW (reads from analytics_marts.mart_nyc_airbnb_analytics)
    # ------------------------------------------------------------------
    with tab_market:
        try:
            df = load_analytics_mart()
        except Exception as exc:
            st.error(f"Could not load `{MART_SCHEMA}.{ANALYTICS_MART_TABLE}`: {exc}")
            st.stop()

        st.sidebar.header("Market Filters")
        boroughs = sorted(df["neighbourhood_group"].dropna().unique().tolist())
        selected_boroughs = st.sidebar.multiselect(
            "Borough", options=boroughs, default=boroughs
        )
        room_types = sorted(df["room_type"].dropna().unique().tolist())
        selected_rooms = st.sidebar.multiselect(
            "Room Type", options=room_types, default=room_types
        )

        filtered = df[
            df["neighbourhood_group"].isin(selected_boroughs)
            & df["room_type"].isin(selected_rooms)
        ]

        c1, c2, c3, c4 = st.columns(4)
        c1.metric("Listings", f"{len(filtered):,}")
        if "price" in filtered.columns and len(filtered) > 0:
            c2.metric("Median Nightly Price", f"${filtered['price'].median():,.0f}")
            c3.metric("Mean Nightly Price", f"${filtered['price'].mean():,.0f}")
        if "availability_365_cleaned" in filtered.columns and len(filtered) > 0:
            c4.metric(
                "Avg Availability (days/yr)",
                f"{filtered['availability_365_cleaned'].mean():.0f}",
            )

        col_left, col_right = st.columns(2)

        with col_left:
            st.subheader("Listings by Borough")
            if len(filtered) > 0:
                borough_counts = (
                    filtered["neighbourhood_group"]
                    .value_counts()
                    .reset_index()
                )
                borough_counts.columns = ["neighbourhood_group", "listings"]

                bars_b = (
                    alt.Chart(borough_counts)
                    .mark_bar()
                    .encode(
                        x=alt.X("neighbourhood_group:N", sort="-y", title="Borough"),
                        y=alt.Y("listings:Q", title="Listings"),
                    )
                )
                labels_b = bars_b.mark_text(dy=-8, fontSize=12).encode(
                    text=alt.Text("listings:Q", format=",")
                )
                st.altair_chart(bars_b + labels_b, use_container_width=True)

        with col_right:
            st.subheader("Median Price by Room Type")
            if "price" in filtered.columns and len(filtered) > 0:
                room_medians = (
                    filtered.groupby("room_type", as_index=False)["price"]
                    .median()
                    .rename(columns={"price": "median_price"})
                )

                bars_r = (
                    alt.Chart(room_medians)
                    .mark_bar()
                    .encode(
                        x=alt.X("room_type:N", sort="-y", title="Room Type"),
                        y=alt.Y("median_price:Q", title="Median Price ($)"),
                    )
                )
                labels_r = bars_r.mark_text(dy=-8, fontSize=12).encode(
                    text=alt.Text("median_price:Q", format="$,.0f")
                )
                st.altair_chart(bars_r + labels_r, use_container_width=True)

        with st.expander("Preview filtered mart rows"):
            st.dataframe(filtered.head(50), use_container_width=True)

    # ------------------------------------------------------------------
    # TAB 2: INTERACTIVE PRICE ESTIMATOR
    # ------------------------------------------------------------------
    with tab_estimator:
        model = load_model()
        df = load_analytics_mart()

        st.subheader("Estimate Nightly Price")
        st.info(
            "Note: This dataset omits photos, amenities, seasonality, and real-time demand. "
            "With leakage columns excluded, 5-fold CV `log_r2` is ~0.015, so treat predictions "
            "as a directional baseline rather than an exact appraisal."
        )

        with st.form("price_estimator_form"):
            col1, col2, col3 = st.columns(3)

            with col1:
                borough = st.selectbox(
                    "Neighbourhood Group (Borough)",
                    sorted(df["neighbourhood_group"].dropna().unique().tolist()),
                )
                nh_options = sorted(
                    df.loc[df["neighbourhood_group"] == borough, "neighbourhood"]
                    .dropna()
                    .unique()
                    .tolist()
                )
                neighbourhood = st.selectbox("Neighbourhood", nh_options)
                room_type = st.selectbox(
                    "Room Type",
                    sorted(df["room_type"].dropna().unique().tolist()),
                )
                cancellation_policy = st.selectbox(
                    "Cancellation Policy",
                    sorted(df["cancellation_policy"].dropna().unique().tolist()),
                )
                host_segment = st.selectbox(
                    "Host Segment",
                    sorted(df["host_segment"].dropna().unique().tolist()),
                )

            with col2:
                # Default lat/lon/listing count silently from selected neighbourhood's median
                nh_slice = df[df["neighbourhood"] == neighbourhood]
                default_lat = float(nh_slice["latitude"].median())
                default_lon = float(nh_slice["longitude"].median())
                default_nh_count = float(nh_slice["neighbourhood_listing_count"].median())

                # Default host_listing_count silently from selected host_segment's median
                seg_slice = df[df["host_segment"] == host_segment]
                default_host_count = (
                    float(seg_slice["host_listing_count"].median())
                    if "host_listing_count" in df.columns and len(seg_slice) > 0
                    else 1.0
                )

                minimum_nights = st.slider("Minimum Nights", 1, 365, 3)
                availability_365 = st.slider("Availability (days/year)", 0, 365, 180)
                building_age_years = st.number_input(
                    "Building Age (years)", min_value=0.0, max_value=150.0, value=15.0
                )

            with col3:
                number_of_reviews = st.number_input(
                    "Number of Reviews", min_value=0, max_value=1000, value=10
                )
                days_since_last_review = st.number_input(
                    "Days Since Last Review", min_value=0.0, max_value=5000.0, value=30.0
                )
                reviews_per_month = st.number_input(
                    "Reviews per Month", min_value=0.0, max_value=50.0, value=1.0
                )
                review_rate_number = st.slider("Review Rating (1-5)", 1.0, 5.0, 4.0, step=1.0)

                is_instant_bookable = st.checkbox("Instant Bookable", value=False)
                is_verified_host = st.checkbox("Verified Host", value=True)
                has_house_rules = st.checkbox("Has House Rules", value=True)
                is_extensive_house_rules = st.checkbox("Extensive House Rules", value=False)

            submitted = st.form_submit_button("Predict Nightly Price")

        if submitted:
            if availability_365 == 0:
                st.warning(
                    "Availability is 0 days/year (listing is likely booked out or paused). "
                    "Showing the estimated baseline nightly rate if it were listed."
                )

            inputs = {
                "latitude": default_lat,
                "longitude": default_lon,
                "neighbourhood_listing_count": default_nh_count,
                "building_age_years": building_age_years,
                "minimum_nights_cleaned": minimum_nights,
                "host_listing_count": default_host_count,
                "availability_365_cleaned": availability_365,
                "number_of_reviews": number_of_reviews,
                "days_since_last_review": days_since_last_review if number_of_reviews > 0 else np.nan,
                "reviews_per_month": reviews_per_month if number_of_reviews > 0 else np.nan,
                "review_rate_number": review_rate_number if number_of_reviews > 0 else np.nan,
                "is_instant_bookable": is_instant_bookable,
                "has_house_rules": has_house_rules,
                "is_extensive_house_rules": is_extensive_house_rules,
                "is_verified_host": is_verified_host,
                "is_zero_availability": availability_365 == 0,
                "has_reviews": number_of_reviews > 0,
                "neighbourhood_group": borough,
                "neighbourhood": neighbourhood,
                "room_type": room_type,
                "cancellation_policy": cancellation_policy,
                "host_segment": host_segment,
            }

            X_input = build_inference_frame(inputs)
            pred_log = float(model.predict(X_input)[0])
            pred_dollar = float(np.exp(pred_log))

            m1, m2 = st.columns(2)
            m1.metric("Predicted Nightly Price", f"${pred_dollar:,.2f}")
            m2.metric("Predicted log_price", f"{pred_log:.4f}")

            with st.expander("Inspect exact inference payload"):
                st.dataframe(X_input, use_container_width=True)

    # ------------------------------------------------------------------
    # TAB 3: MODEL EVALUATION METRICS
    # ------------------------------------------------------------------
    with tab_model:
        col_holdout, col_cv = st.columns(2)

        with col_holdout:
            st.subheader("Holdout Metrics (`models_artifacts/metrics.json`)")
            metrics = load_json_artifact(METRICS_ARTIFACT_PATH)
            if metrics:
                st.json(metrics)
            else:
                st.warning(f"No metrics file found at `{METRICS_ARTIFACT_PATH}`.")

        with col_cv:
            st.subheader("5-Fold CV (`models_artifacts/cv_evaluation.json`)")
            cv_metrics = load_json_artifact(CV_EVALUATION_PATH)
            if cv_metrics:
                st.json(cv_metrics)
            else:
                st.warning(f"No CV evaluation file found at `{CV_EVALUATION_PATH}`.")


if __name__ == "__main__":
    main()
