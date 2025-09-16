CREATE EXTERNAL TABLE IF NOT EXISTS data_lake_db.yellow_taxi (
  vendorid                 string,
  tpep_pickup_datetime     string,
  tpep_dropoff_datetime    string,
  passenger_count          double,
  trip_distance            double,
  ratecodeid               string,
  store_and_fwd_flag       string,
  pulocationid             string,
  dolocationid             string,
  payment_type             string,
  fare_amount              double,
  extra                    double,
  mta_tax                  double,
  tip_amount               double,
  tolls_amount             double,
  improvement_surcharge    double,
  total_amount             double
)
PARTITIONED BY (
  year   int,
  month  int,
  day    int
)
STORED AS PARQUET
LOCATION 's3://nyc-taxi-datalake-rvce-ise/processed/'
TBLPROPERTIES ('parquet.compress'='SNAPPY');

