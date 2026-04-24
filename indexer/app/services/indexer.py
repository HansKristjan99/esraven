import asyncio
import json
import logging
from web3 import AsyncWeb3
from web3.providers import AsyncHTTPProvider
from app.config import get_settings
from app.database import AsyncSessionLocal
from app.services.event_processor import process_event_log
from sqlalchemy import text

logger = logging.getLogger(__name__)
settings = get_settings()

EVENTS_ABI = [
    {
        "name": "InvoiceCreated",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "payer", "type": "address", "indexed": True},
            {"name": "payee", "type": "address", "indexed": True},
            {"name": "token", "type": "address", "indexed": False},
            {"name": "amount", "type": "uint256", "indexed": False},
            {"name": "metadataHash", "type": "bytes32", "indexed": False},
        ],
    },
    {
        "name": "FundsLocked",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "payer", "type": "address", "indexed": True},
            {"name": "token", "type": "address", "indexed": False},
            {"name": "amount", "type": "uint256", "indexed": False},
        ],
    },
    {
        "name": "DeliveryConfirmed",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "payee", "type": "address", "indexed": True},
            {"name": "timestamp", "type": "uint256", "indexed": False},
        ],
    },
    {
        "name": "DisputeRaised",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "payer", "type": "address", "indexed": True},
            {"name": "reason", "type": "string", "indexed": False},
        ],
    },
    {
        "name": "FundsReleased",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "payee", "type": "address", "indexed": True},
            {"name": "amountToPayee", "type": "uint256", "indexed": False},
            {"name": "arbiterFee", "type": "uint256", "indexed": False},
        ],
    },
    {
        "name": "DisputeResolved",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "arbiter", "type": "address", "indexed": True},
            {"name": "winner", "type": "address", "indexed": False},
            {"name": "payeeAmount", "type": "uint256", "indexed": False},
            {"name": "payerRefund", "type": "uint256", "indexed": False},
        ],
    },
    {
        "name": "InvoiceCancelled",
        "type": "event",
        "anonymous": False,
        "inputs": [
            {"name": "invoiceId", "type": "uint256", "indexed": True},
            {"name": "cancelledBy", "type": "address", "indexed": True},
            {"name": "refundAmount", "type": "uint256", "indexed": False},
        ],
    },
]

async def get_last_indexed_block(session) -> int:
    row = await session.execute(
        text("SELECT value FROM indexer_state WHERE key = 'last_indexed_block'")
    )
    result = row.scalar_one_or_none()
    return int(result) if result else settings.DEPLOY_BLOCK

async def set_last_indexed_block(session, block: int) -> None:
    await session.execute(
        text("""
            INSERT INTO indexer_state (key, value) VALUES ('last_indexed_block', :val)
            ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value
        """),
        {"val": str(block)},
    )
    await session.commit()

async def run_polling_loop():
    w3 = AsyncWeb3(AsyncHTTPProvider(settings.RPC_URL))
    contract = w3.eth.contract(
        address=settings.CONTRACT_ADDRESS,
        abi=EVENTS_ABI,
    )

    logger.info(f"Starting indexer polling loop for {settings.CONTRACT_ADDRESS} on {settings.RPC_URL}")

    while True:
        try:
            async with AsyncSessionLocal() as session:
                from_block = await get_last_indexed_block(session)
                to_block = await w3.eth.block_number

                if from_block >= to_block:
                    await asyncio.sleep(settings.POLL_INTERVAL_SECONDS)
                    continue

                chunk_end = min(from_block + settings.LOG_CHUNK_SIZE, to_block)

                try:
                    logs = await w3.eth.get_logs({
                        "fromBlock": from_block + 1,
                        "toBlock": chunk_end,
                        "address": settings.CONTRACT_ADDRESS,
                    })
                except Exception as e:
                    logger.error(f"Failed to fetch logs: {e}")
                    await asyncio.sleep(5)
                    continue

                for raw_log in logs:
                    for event in contract.events:
                        try:
                            decoded = event().process_log(raw_log)
                            await process_event_log(session, decoded, raw_log)
                            break
                        except Exception:
                            continue

                await set_last_indexed_block(session, chunk_end)
                logger.info(f"Indexed blocks {from_block+1}–{chunk_end} ({len(logs)} logs)")

        except Exception as e:
            logger.exception(f"Indexer error: {e}")
            await asyncio.sleep(5)

        await asyncio.sleep(settings.POLL_INTERVAL_SECONDS)
