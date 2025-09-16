"""
Glue ETL script for NYC Yellow Taxi CSV -> processed Parquet partitioned by year/month/day.

Behavior:
 - Attempts to read CSV with inferSchema and samplingRatio=1.0 (full sample).
 - If Spark fails to infer schema (AnalysisException), falls back to an explicit schema
   matching common NYC Yellow Taxi columns.
 - Writes partitioned parquet to WRITE_PATH (year/month/day derived from pickup timestamp).

Provide --READ_PATH and --WRITE_PATH as Glue Job Arguments.
"""
import sys
import os
from pyspark.sql import SparkSession
from pyspark.sql.functions import to_timestamp, year, month, dayofmonth, col
from pyspark.sql.types import StructType, StructField, StringType, DoubleType, IntegerType, TimestampType

# Try to import Glue helper (safe even if running outside Glue)
try:
    from awsglue.utils import getResolvedOptions
except Exception:
    getResolvedOptions = None

def get_arg(name, default=None):
    if getResolvedOptions is not None:
        try:
            args = getResolvedOptions(sys.argv, [name])
            if args and name in args:
                return args[name]
        except Exception:
            pass
    env = os.environ.get(name)
    if env:
        return env
    return default

def explicit_nyc_schema():
    # Common subset of Yellow Taxi schema. Adjust if your CSV includes other fields.
    return StructType([
        StructField("vendorid", StringType(), True),
        StructField("tpep_pickup_datetime", StringType(), True),
        StructField("tpep_dropoff_datetime", StringType(), True),
        StructField("passenger_count", DoubleType(), True),
        StructField("trip_distance", DoubleType(), True),
        StructField("ratecodeid", StringType(), True),
        StructField("store_and_fwd_flag", StringType(), True),
        StructField("pulocationid", StringType(), True),
        StructField("dolocationid", StringType(), True),
        StructField("payment_type", StringType(), True),
        StructField("fare_amount", DoubleType(), True),
        StructField("extra", DoubleType(), True),
        StructField("mta_tax", DoubleType(), True),
        StructField("tip_amount", DoubleType(), True),
        StructField("tolls_amount", DoubleType(), True),
        StructField("improvement_surcharge", DoubleType(), True),
        StructField("total_amount", DoubleType(), True)
    ])

def read_csv_with_fallback(spark, path):
    """
    Try to read CSV with inferSchema. If that fails, use explicit schema fallback.
    Returns a DataFrame.
    """
    try:
        # First attempt: infer with full sampling (samplingRatio=1.0)
        df = (spark.read
              .option("header", "true")
              .option("inferSchema", "true")
              .option("samplingRatio", "1.0")
              .option("mode", "PERMISSIVE")
              .option("multiLine", "false")
              .csv(path))
        # If df has zero columns (weird edge case), raise to trigger fallback
        if not df.columns or len(df.columns) == 0:
            raise ValueError("Inferred dataframe has no columns; forcing fallback to explicit schema")
        return df
    except Exception as e:
        # Log to stdout (accessible in CloudWatch)
        print("WARN: inferSchema failed or produced no columns; falling back to explicit schema. Error:", str(e))
        schema = explicit_nyc_schema()
        df = (spark.read
              .option("header", "true")
              .schema(schema)
              .option("mode", "PERMISSIVE")
              .option("multiLine", "false")
              .csv(path))
        return df

def main():
    spark = SparkSession.builder.appName("glue_etl_nyc_taxi").getOrCreate()

    read_path = get_arg("READ_PATH", os.environ.get("READ_PATH", None))
    write_path = get_arg("WRITE_PATH", os.environ.get("WRITE_PATH", None))

    if not read_path:
        raise ValueError("READ_PATH not provided. Pass --READ_PATH s3://<bucket>/raw/ or set READ_PATH env var.")
    if not write_path:
        raise ValueError("WRITE_PATH not provided. Pass --WRITE_PATH s3://<bucket>/processed/ or set WRITE_PATH env var.")

    print(f"Reading from: {read_path}")
    print(f"Writing to: {write_path}")

    df = read_csv_with_fallback(spark, read_path)

    # Normalize column names to lower-case
    for c in df.columns:
        df = df.withColumnRenamed(c, c.lower())

    # Parse pickup/dropoff timestamps
    # Prefer common column names, fallback to heuristics
    pickup_col = None
    for c in df.columns:
        if "pickup" in c and ("datetime" in c or "date" in c):
            pickup_col = c
            break
    dropoff_col = None
    for c in df.columns:
        if "dropoff" in c and ("datetime" in c or "date" in c):
            dropoff_col = c
            break

    if pickup_col:
        df = df.withColumn("pickup_ts", to_timestamp(col(pickup_col)))
    else:
        # if no pickup found, try the first column (will likely be wrong but keeps pipeline moving)
        df = df.withColumn("pickup_ts", to_timestamp(col(df.columns[0])))

    if dropoff_col:
        df = df.withColumn("dropoff_ts", to_timestamp(col(dropoff_col)))
    else:
        df = df.withColumn("dropoff_ts", to_timestamp(col(df.columns[0])))

    # Partitioning columns
    df = df.withColumn("year", year(col("pickup_ts"))) \
           .withColumn("month", month(col("pickup_ts"))) \
           .withColumn("day", dayofmonth(col("pickup_ts")))

    # Ensure numeric columns are cast
    numeric_cols = ["passenger_count", "trip_distance", "fare_amount", "extra",
                    "mta_tax", "tip_amount", "tolls_amount", "total_amount", "improvement_surcharge"]
    for nc in numeric_cols:
        if nc in df.columns:
            df = df.withColumn(nc, col(nc).cast("double"))

    # Repartition and write partitioned parquet
    df = df.repartition(40)  # smaller sample → fewer partitions; tune for real data
    (df.write
       .mode("append")
       .option("compression", "snappy")
       .partitionBy("year", "month", "day")
       .parquet(write_path)
    )

    spark.stop()

if __name__ == "__main__":
    main()
