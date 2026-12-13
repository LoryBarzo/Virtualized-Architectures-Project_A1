import os
from contextlib import asynccontextmanager
from typing import Literal, Optional

from fastapi import FastAPI, HTTPException
from psycopg2 import pool
from pydantic import BaseModel, Field

# Configurazione tramite variabili d'ambiente
INSTANCE_ID = os.getenv("INSTANCE_ID", "chf-1")
DATABASE_URL = os.getenv(
    "DATABASE_URL",
    "postgresql://chf_user:chf_pass@localhost:5432/chf_db",
)

db_pool: Optional[pool.SimpleConnectionPool] = None


@asynccontextmanager
async def lifespan(app: FastAPI):
    global db_pool
    db_pool = pool.SimpleConnectionPool(minconn=1, maxconn=20, dsn=DATABASE_URL)
    conn = db_pool.getconn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                CREATE TABLE IF NOT EXISTS cdrs (
                    id SERIAL PRIMARY KEY,
                    subscriber_id VARCHAR(32) NOT NULL,
                    service_type VARCHAR(10) NOT NULL,
                    slice_sst INT NOT NULL,
                    duration_sec INT DEFAULT 0,
                    data_volume_mb DOUBLE PRECISION DEFAULT 0.0,
                    sms_status VARCHAR(20),
                    served_by VARCHAR(32) NOT NULL,
                    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
                );
                """
            )
            conn.commit()
    finally:
        db_pool.putconn(conn)
    yield
    if db_pool:
        db_pool.closeall()


app = FastAPI(
    title="5G Charging Function (CHF) - CDR Service",
    description="Simplified 5G SBA Charging Function for VNF vs CNF benchmarking",
    version="1.0.0",
    lifespan=lifespan,
)


class CDRPayload(BaseModel):
    subscriber_id: str = Field(..., example="208011234567890", description="5G SUPI/IMSI")
    service_type: Literal["VOICE", "SMS", "DATA"]
    slice_sst: int = Field(default=1, ge=1, le=4, description="5G Slice/Service Type (1=eMBB, 2=URLLC)")
    duration_sec: int = Field(default=0, ge=0)
    data_volume_mb: float = Field(default=0.0, ge=0.0)
    sms_status: Optional[Literal["DELIVERED", "FAILED", "PENDING"]] = None


@app.get("/health")
def health_check():
    """Endpoint di controllo usato da HAProxy per verificare che l'istanza sia attiva."""
    conn = db_pool.getconn()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT 1;")
        return {"status": "healthy", "instance": INSTANCE_ID}
    except Exception as exc:
        raise HTTPException(status_code=503, detail=f"Database unreachable: {exc}")
    finally:
        db_pool.putconn(conn)


@app.post("/cdr", status_code=201)
def ingest_cdr(cdr: CDRPayload):
    """Riceve un Charging Data Record 5G e lo registra su PostgreSQL."""
    conn = db_pool.getconn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                INSERT INTO cdrs (
                    subscriber_id, service_type, slice_sst,
                    duration_sec, data_volume_mb, sms_status, served_by
                )
                VALUES (%s, %s, %s, %s, %s, %s, %s)
                RETURNING id;
                """,
                (
                    cdr.subscriber_id,
                    cdr.service_type,
                    cdr.slice_sst,
                    cdr.duration_sec,
                    cdr.data_volume_mb,
                    cdr.sms_status,
                    INSTANCE_ID,
                ),
            )
            cdr_id = cur.fetchone()[0]
            conn.commit()
        return {
            "status": "recorded",
            "cdr_id": cdr_id,
            "served_by": INSTANCE_ID,
        }
    except Exception as exc:
        conn.rollback()
        raise HTTPException(status_code=500, detail=str(exc))
    finally:
        db_pool.putconn(conn)


@app.get("/stats")
def get_stats():
    """Restituisce le statistiche aggregate dei CDR e la distribuzione tra le istanze CHF."""
    conn = db_pool.getconn()
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    COUNT(*) AS total_cdrs,
                    COALESCE(SUM(duration_sec), 0) AS total_voice_sec,
                    COALESCE(ROUND(SUM(data_volume_mb)::numeric, 2), 0) AS total_data_mb
                FROM cdrs;
                """
            )
            total_cdrs, total_voice_sec, total_data_mb = cur.fetchone()

            cur.execute(
                "SELECT service_type, COUNT(*) FROM cdrs GROUP BY service_type;"
            )
            by_service = dict(cur.fetchall())

            cur.execute(
                "SELECT served_by, COUNT(*) FROM cdrs GROUP BY served_by;"
            )
            by_instance = dict(cur.fetchall())

        return {
            "responded_by": INSTANCE_ID,
            "total_cdrs": total_cdrs,
            "total_voice_duration_sec": total_voice_sec,
            "total_data_volume_mb": float(total_data_mb),
            "breakdown_by_service": by_service,
            "breakdown_by_instance": by_instance,
        }
    finally:
        db_pool.putconn(conn)
