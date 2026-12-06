import csv
import io
import os
import sys
import boto3
import psycopg
from psycopg import sql
from dotenv import load_dotenv

load_dotenv()

LOCAL_CSV_PATH = "data/raw/Airbnb_Data.csv"

PG_CONNINFO = (
    f"host={os.environ['POSTGRES_HOST']} "
    f"port={os.environ['POSTGRES_PORT']} "
    f"dbname={os.environ['POSTGRES_DB']} "
    f"user={os.environ['POSTGRES_USER']} "
    f"password={os.environ['POSTGRES_PASSWORD']}"
)


def extract_headers(csv_bytes: bytes) -> list[str]:
    text_stream = io.StringIO(csv_bytes.decode("utf-8"))
    reader = csv.reader(text_stream)
    raw_headers = next(reader)
    return [col.strip().lower().replace(" ", "_") for col in raw_headers]


def main() -> None:
    use_local = "--local" in sys.argv

    if use_local:
        print(f"Reading local file: {LOCAL_CSV_PATH} ...")
        with open(LOCAL_CSV_PATH, "rb") as f:
            csv_bytes = f.read()
    else:
        s3_bucket = os.environ["S3_BUCKET_NAME"]
        s3_key = os.environ["S3_KEY"]
        print(f"Downloading s3://{s3_bucket}/{s3_key} ...")
        s3 = boto3.client("s3")
        response = s3.get_object(Bucket=s3_bucket, Key=s3_key)
        csv_bytes = response["Body"].read()

    headers = extract_headers(csv_bytes)
    print(f"Detected {len(headers)} columns: {headers[:5]} ...")

    col_defs = sql.SQL(", ").join(
        sql.SQL("{} TEXT").format(sql.Identifier(col)) for col in headers
    )
    col_names = sql.SQL(", ").join(sql.Identifier(col) for col in headers)

    create_table_query = sql.SQL("""
        CREATE SCHEMA IF NOT EXISTS raw;
        DROP TABLE IF EXISTS raw.airbnb_listings CASCADE;
        CREATE TABLE raw.airbnb_listings (
            {fields},
            _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
        );
    """).format(fields=col_defs)

    copy_query = sql.SQL("""
        COPY raw.airbnb_listings ({columns})
        FROM STDIN WITH (FORMAT csv, HEADER true);
    """).format(columns=col_names)

    print("Loading into PostgreSQL raw.airbnb_listings ...")
    with psycopg.connect(PG_CONNINFO) as conn:
        with conn.cursor() as cur:
            cur.execute(create_table_query)
            with cur.copy(copy_query) as copy:
                copy.write(csv_bytes)
            cur.execute("SELECT COUNT(*) FROM raw.airbnb_listings;")
            row_count = cur.fetchone()[0]
        conn.commit()

    print(f"Success! Loaded {row_count:,} rows into raw.airbnb_listings.")


if __name__ == "__main__":
    main()