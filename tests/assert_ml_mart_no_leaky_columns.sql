-- Fails if any target-derived or post-pricing column exists in mart_ml_pricing_features
SELECT column_name
FROM information_schema.columns
WHERE table_schema = '{{ target.schema }}'
  AND table_name = 'mart_ml_pricing_features'
  AND column_name IN (
      'service_fee',
      'service_fee_ratio',
      'total_first_night_cost',
      'neighbourhood_avg_price',
      'borough_avg_price',
      'price_vs_neighbourhood_ratio',
      'price_tier',
      'estimated_annual_revenue'
  )