WITH source AS (
    SELECT * FROM {{ source('raw_nyc_airbnb', 'airbnb_listings') }}
),

type_cast_and_cleaned AS (
    SELECT
        -- Primary & foreign keys
        CAST(NULLIF(TRIM(id), '') AS BIGINT) AS listing_id,
        CAST(NULLIF(TRIM(host_id), '') AS BIGINT) AS host_id,

        -- Blank strings ('', '    ') -> NULL
        NULLIF(TRIM(name), '') AS listing_name,
        NULLIF(TRIM(host_name), '') AS host_name,
        NULLIF(TRIM(host_identity_verified), '') AS host_identity_verified,

        -- Standardize konwn typos in the NYC Airbnb dataset
        CASE LOWER(TRIM(neighbourhood_group))
            WHEN 'manhattan' THEN 'Manhattan'
            WHEN 'manhatan' THEN 'Manhattan'
            WHEN 'brooklyn' THEN 'Brooklyn'
            WHEN 'brookln' THEN 'Brooklyn'
            WHEN 'queens' THEN 'Queens'
            WHEN 'bronx' THEN 'Bronx'
            WHEN 'staten island' THEN 'Staten Island'
            ELSE 'Unknown'
        END AS neighbourhood_group,

        --- big number of nieghbourhoods, if null = unknown
        COALESCE(NULLIF(TRIM(neighbourhood), ''), 'Unknown') AS neighbourhood,

        CASE
            WHEN LOWER(TRIM(room_type)) = 'entire home/apt' THEN 'Entire home/apt'
            WHEN LOWER(TRIM(room_type)) = 'private room' THEN 'Private room'
            WHEN LOWER(TRIM(room_type)) = 'shared room' THEN 'Shared room'
            WHEN LOWER(TRIM(room_type)) = 'hotel room' THEN 'Hotel room'
            ELSE 'Unknown'
        END AS room_type,

        CASE
            WHEN LOWER(TRIM(cancellation_policy)) = 'flexible' THEN 'Flexible'
            WHEN LOWER(TRIM(cancellation_policy)) = 'moderate' THEN 'Moderate'
            WHEN LOWER(TRIM(cancellation_policy)) = 'strict' THEN 'Strict'
            ELSE 'Unknown'
        END AS cancellation_policy,


        -- Geo coordinates (validated within NYC metro bounding box)
        CASE
            WHEN CAST(NULLIF(TRIM(lat), '') AS NUMERIC(10, 8)) BETWEEN 40.47 AND 40.92
             AND CAST(NULLIF(TRIM(long), '') AS NUMERIC(11, 8)) BETWEEN -74.26 AND -73.70
                THEN CAST(NULLIF(TRIM(lat), '') AS NUMERIC(10, 8))
            ELSE NULL
        END AS latitude,
        CASE
            WHEN CAST(NULLIF(TRIM(lat), '') AS NUMERIC(10, 8)) BETWEEN 40.47 AND 40.92
             AND CAST(NULLIF(TRIM(long), '') AS NUMERIC(11, 8)) BETWEEN -74.26 AND -73.70
                THEN CAST(NULLIF(TRIM(long), '') AS NUMERIC(11, 8))
            ELSE NULL
        END AS longitude,

        -- BOOLEAN flag
        COALESCE(
            CASE
                WHEN LOWER(TRIM(instant_bookable)) IN ('true', 't', '1', 'yes') THEN TRUE
                WHEN LOWER(TRIM(instant_bookable)) IN ('false', 'f', '0', 'no') THEN FALSE
                ELSE NULL
            END,
            FALSE
        ) AS is_instant_bookable,

        -- Currency parsing (regex-guarded against malformed text & negative/overflow values)
        CASE
            WHEN REGEXP_REPLACE(TRIM(price), '[\$,\s]', '', 'g') ~ '^[0-9]{1,8}(\.[0-9]{1,2})?$'
             AND CAST(REGEXP_REPLACE(TRIM(price), '[\$,\s]', '', 'g') AS NUMERIC(10, 2)) > 0
                THEN CAST(REGEXP_REPLACE(TRIM(price), '[\$,\s]', '', 'g') AS NUMERIC(10, 2))
            ELSE NULL
        END AS price,

        CASE
            WHEN REGEXP_REPLACE(TRIM(service_fee), '[\$,\s]', '', 'g') ~ '^[0-9]{1,8}(\.[0-9]{1,2})?$'
                THEN CAST(REGEXP_REPLACE(TRIM(service_fee), '[\$,\s]', '', 'g') AS NUMERIC(10, 2))
            ELSE NULL
        END AS service_fee,

        -- Numerical metrics (kept as INTEGER to allow negative outlier inspection in intermediate)
        
        -- Minimum nights (regex-guarded against malformed strings & integer overflow)
        CASE
            WHEN TRIM(minimum_nights) ~ '^-?[0-9]{1,9}(\.0+)?$'
                THEN CAST(TRIM(minimum_nights) AS NUMERIC)::INTEGER
            ELSE NULL
        END AS minimum_nights,


        -- Reviews & rating metrics (regex-guarded for future-load resilience)
        CASE
            WHEN TRIM(number_of_reviews) ~ '^[0-9]{1,9}(\.0+)?$'
                THEN CAST(TRIM(number_of_reviews) AS NUMERIC)::INTEGER
            ELSE NULL
        END AS number_of_reviews,

        CASE
            WHEN TRIM(last_review) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
             AND CAST(TRIM(last_review) AS DATE) BETWEEN DATE '2008-01-01' AND CAST('{{ var("snapshot_date") }}' AS DATE)
                THEN CAST(TRIM(last_review) AS DATE)
            WHEN TRIM(last_review) ~ '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}$'
             AND TO_DATE(TRIM(last_review), 'MM/DD/YYYY') BETWEEN DATE '2008-01-01' AND CAST('{{ var("snapshot_date") }}' AS DATE)
                THEN TO_DATE(TRIM(last_review), 'MM/DD/YYYY')
            ELSE NULL
        END AS last_review_date,

        CASE
            WHEN TRIM(reviews_per_month) ~ '^[0-9]{1,6}(\.[0-9]+)?$'
                THEN CAST(TRIM(reviews_per_month) AS NUMERIC(8, 2))
            ELSE NULL
        END AS reviews_per_month,

        CASE
            WHEN TRIM(review_rate_number) ~ '^[1-5](\.0+)?$'
                THEN CAST(TRIM(review_rate_number) AS NUMERIC)::INTEGER
            ELSE NULL
        END AS review_rate_number,


        CAST(NULLIF(TRIM(calculated_host_listings_count), '') AS INTEGER) AS calculated_host_listings_count,


        -- Construction year (regex-guarded against malformed text & overflow, bounded to valid NYC range)
        CASE
            WHEN TRIM(construction_year) ~ '^[0-9]{4}(\.0+)?$'
             AND CAST(TRIM(construction_year) AS NUMERIC)::INTEGER BETWEEN 1800 AND {{ var('snapshot_year') }}
                THEN CAST(TRIM(construction_year) AS NUMERIC)::INTEGER
            ELSE NULL
        END AS construction_year,

        -- Availability, house rules & ingestion lineage
        CASE
            WHEN TRIM(availability_365) ~ '^-?[0-9]{1,9}(\.0+)?$'
                THEN CAST(TRIM(availability_365) AS NUMERIC)::INTEGER
            ELSE NULL
        END AS availability_365,

        NULLIF(TRIM(house_rules), '') AS house_rules,


        CAST(_loaded_at AS TIMESTAMP) AS _loaded_at

    FROM source
),

filtered_and_deduplicated AS (
    SELECT
        *,
        -- Keep the most recently reviewed record per listing_id
        ROW_NUMBER() OVER (
            PARTITION BY listing_id
            ORDER BY last_review_date DESC NULLS LAST, price DESC
        ) AS row_num
    FROM type_cast_and_cleaned
    WHERE listing_id IS NOT NULL
      AND host_id IS NOT NULL
      AND price IS NOT NULL
      AND price > 0
)

SELECT
    listing_id,
    host_id,
    listing_name,
    host_name,
    host_identity_verified,
    neighbourhood_group,
    neighbourhood,
    latitude,
    longitude,
    is_instant_bookable,
    cancellation_policy,
    room_type,
    construction_year,
    price,
    service_fee,
    minimum_nights,
    number_of_reviews,
    last_review_date,
    reviews_per_month,
    review_rate_number,
    calculated_host_listings_count,
    availability_365,
    house_rules,
    _loaded_at
FROM filtered_and_deduplicated
WHERE row_num = 1