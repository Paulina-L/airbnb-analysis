import os
import pandas as pd
from dotenv import load_dotenv
from sqlalchemy import create_engine

# Load credentials from root .env file
load_dotenv()

DB_HOST = os.getenv("DB_HOST")
DB_USER = os.getenv("DB_USER")
DB_PASSWORD = os.getenv("DB_PASSWORD")
DB_NAME = os.getenv("DB_NAME")
DB_PORT = os.getenv("DB_PORT", "3306")


def stream_csv_to_mysql(csv_path: str, table_name: str):
    print("Connecting to MySQL...")
    connection_string = f"mysql+pymysql://{DB_USER}:{DB_PASSWORD}@{DB_HOST}:{DB_PORT}/{DB_NAME}"
    engine = create_engine(connection_string)

    print(f"Reading '{csv_path}'...")
    df = pd.read_csv(csv_path)

    print(f"Uploading {len(df):,} rows into MySQL table '{table_name}'...")
    df.to_sql(
        name=table_name,
        con=engine,
        if_exists="replace",  # Overwrites existing raw table on rerun
        index=False,
        chunksize=1000  # Streams in 1000-row chunks for memory efficiency
    )

    print(f"Done! Successfully created table '{table_name}'.")


if __name__ == "__main__":
    raw_csv_path = "data/raw/Airbnb_Data.csv"  # RAW DATA FILENAME
    stream_csv_to_mysql(raw_csv_path, "raw_listings")