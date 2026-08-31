
WITH source AS (
    SELECT * FROM {{ source('airbnb', 'raw_listings') }}
),

type_cast_and_cleaned AS (
    SELECT
        
        CAST(id AS UNSIGNED) AS listing_id,
        CAST(`host id` AS UNSIGNED) AS host_id,

        -- blanks as '' or '    ' in raw data -> cast to NULL
        NULLIF(TRIM(name), '') AS listing_name,
        NULLIF(TRIM(`host name`), '') AS host_name,
        NULLIF(TRIM(host_identity_verified), '') AS host_identity_verified,
        NULLIF(TRIM(`neighbourhood group`), '') AS neighbourhood_group,
        NULLIF(TRIM(neighbourhood), '') AS neighbourhood,
        NULLIF(TRIM(`room type`), '') AS room_type,
        NULLIF(TRIM(cancellation_policy), '') AS cancellation_policy,
        NULLIF(TRIM(house_rules), '') AS house_rules,

        -- geo coordinates
        CAST(lat AS DECIMAL(10, 8)) AS latitude,
        CAST(`long` AS DECIMAL(10, 8)) AS longitude,

        -- boolean flag
        CAST(COALESCE(instant_bookable, 0) AS UNSIGNED) AS is_instant_bookable,

        -- currency parsing (strip '$' and ',')
        CAST(
            NULLIF(
                REPLACE(REPLACE(price, '$', ''), ',', ''), 
                ''
            ) AS DECIMAL(10, 2)
        ) AS price,
        CAST(
            NULLIF(
                REPLACE(REPLACE(`service fee`, '$', ''), ',', ''), 
                ''
            ) AS DECIMAL(10, 2)
        ) AS service_fee,

        -- numerical data, some as singed for now (there are some nagitves to check later)
        CAST(`minimum nights` AS SIGNED) AS minimum_nights,
        CAST(`number of reviews` AS UNSIGNED) AS number_of_reviews,
        CAST(`reviews per month` AS DECIMAL(5, 2)) AS reviews_per_month,
        CAST(`review rate number` AS UNSIGNED) AS review_rate_number,
        CAST(`calculated host listings count` AS UNSIGNED) AS calculated_host_listings_count,
        CAST(`availability 365` AS SIGNED) AS availability_365,
        CAST(`Construction year` AS UNSIGNED) AS construction_year,

        -- date parsing
        STR_TO_DATE(`last review`, '%m/%d/%Y') AS last_review_date

    FROM source
),

filtered_and_deduplicated AS (
    SELECT 
        *,
        -- deduplication rule: keep the record with the most recent review (in case of a tie pick one with higher price)
        ROW_NUMBER() OVER (
            PARTITION BY listing_id 
            ORDER BY last_review_date DESC, price DESC
        ) AS row_num
    FROM type_cast_and_cleaned
    WHERE listing_id IS NOT NULL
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
    house_rules
FROM filtered_and_deduplicated
WHERE row_num = 1