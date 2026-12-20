import pandas as pd
import os
from sqlalchemy import create_engine
import psycopg2

print("All libraries are ready!")
from sqlalchemy import create_engine

# PostgreSQL connection
engine = create_engine(
    "postgresql+psycopg2://postgres:Tripti@localhost:5432/ecommerce_db"
)

# Test database connection
with engine.connect() as connection:
    print("Successfully connected to PostgreSQL!")
data_folder = "Data"

for file in os.listdir(data_folder):
    if file.endswith(".csv"):
        file_path = os.path.join(data_folder, file)

        df = pd.read_csv(file_path)

        table_name = file.replace(".csv", "")

        df.to_sql(
            table_name,
            engine,
            if_exists="replace",
            index=False
        )

        print(f"{table_name} imported successfully | Rows: {len(df)}")