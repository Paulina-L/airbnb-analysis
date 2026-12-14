-- Fails if row counts across intermediate and both marts diverge
WITH counts AS (
    SELECT
        (SELECT COUNT(*) FROM {{ ref('int_airbnb_listings') }}) AS int_cnt,
        (SELECT COUNT(*) FROM {{ ref('mart_nyc_airbnb_analytics') }}) AS bi_cnt,
        (SELECT COUNT(*) FROM {{ ref('mart_ml_pricing_features') }}) AS ml_cnt
)
SELECT *
FROM counts
WHERE int_cnt <> bi_cnt
   OR int_cnt <> ml_cnt