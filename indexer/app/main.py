import asyncio
import logging
from contextlib import asynccontextmanager
from fastapi import FastAPI
from app.routers import invoices, transactions
from app.services.indexer import run_polling_loop

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(name)s - %(levelname)s - %(message)s",
)
logger = logging.getLogger(__name__)

@asynccontextmanager
async def lifespan(app: FastAPI):
    task = asyncio.create_task(run_polling_loop())
    logger.info("Indexer polling loop started")
    yield
    task.cancel()
    try:
        await task
    except asyncio.CancelledError:
        pass
    logger.info("Indexer polling loop stopped")

app = FastAPI(title="Invoice Indexer API", lifespan=lifespan)

app.include_router(invoices.router, prefix="/api/v1")
app.include_router(transactions.router, prefix="/api/v1")

@app.get("/health")
async def health():
    return {"status": "ok"}
