SELECT
    room_type,
    COUNT(*) AS listings,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY price) AS median_price,
    AVG(price) AS mean_price
FROM {{ ref('mart_nyc_airbnb_analytics') }}
WHERE price IS NOT NULL
GROUP BY room_type
ORDER BY median_price DESC