from pathlib import Path
import os
from dotenv import load_dotenv

# Load environment variables from local .env file if present
load_dotenv()

# Paths
PROJECT_ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS_DIR = PROJECT_ROOT / "models_artifacts"
MODEL_ARTIFACT_PATH = ARTIFACTS_DIR / "airbnb_pricing_model.joblib"
METRICS_ARTIFACT_PATH = ARTIFACTS_DIR / "metrics.json"

# Database configuration (matches profiles.yml env_var keys)
DB_HOST = os.getenv("POSTGRES_HOST", "localhost")
DB_PORT = os.getenv("POSTGRES_PORT", "5432")
DB_USER = os.getenv("POSTGRES_USER", "postgres")
DB_PASSWORD = os.getenv("POSTGRES_PASSWORD", "")
DB_NAME = os.getenv("POSTGRES_DB", "airbnb_db")

MART_SCHEMA = "analytics_marts"
MART_TABLE = "mart_ml_pricing_features"

# Reproducibility & Split Settings
RANDOM_STATE = 42
TEST_SIZE = 0.20

# Schema Definitions
ID_COL = "listing_id"
TARGET_COL = "log_price"
RAW_PRICE_COL = "price"  # Retained only for dollar-scale error evaluation; strictly forbidden in X

NUMERIC_FEATURES = [
    "latitude",
    "longitude",
    "neighbourhood_listing_count",
    "building_age_years",
    "minimum_nights_cleaned",
    "host_listing_count",
    "availability_365_cleaned",
    "number_of_reviews",
    "days_since_last_review",
    "reviews_per_month",
    "review_rate_number",
]

BOOLEAN_FEATURES = [
    "is_instant_bookable",
    "has_house_rules",
    "is_extensive_house_rules",
    "is_verified_host",
    "is_zero_availability",
    "has_reviews",
]

CATEGORICAL_FEATURES = [
    "neighbourhood_group",
    "neighbourhood",
    "room_type",
    "cancellation_policy",
    "host_segment",
]

ALL_FEATURE_COLS = NUMERIC_FEATURES + BOOLEAN_FEATURES + CATEGORICAL_FEATURES
FORBIDDEN_FEATURE_COLS = {ID_COL, TARGET_COL, RAW_PRICE_COL}


def get_database_url() -> str:
    """Build SQLAlchemy PostgreSQL connection URL from environment variables."""
    if not DB_PASSWORD:
        raise ValueError(
            "POSTGRES_PASSWORD is not set. Check your .env file before running the ML pipeline."
        )
    return f"postgresql+psycopg2://{DB_USER}:{DB_PASSWORD}@{DB_HOST}:{DB_PORT}/{DB_NAME}"
