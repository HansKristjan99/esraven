import json
from datetime import datetime, timezone
from sqlalchemy.dialects.postgresql import insert
from app.models.invoice import Invoice, InvoiceStatus
from app.models.event_log import EventLog
from sqlalchemy.ext.asyncio import AsyncSession

EVENT_HANDLERS = {}

def handles(event_name: str):
    def decorator(fn):
        EVENT_HANDLERS[event_name] = fn
        return fn
    return decorator

async def process_event_log(session: AsyncSession, decoded_event: dict, raw_log: dict):
    tx_hash = raw_log.get("transactionHash", "0x")
    if isinstance(tx_hash, bytes):
        tx_hash = tx_hash.hex()

    stmt = insert(EventLog).values(
        tx_hash=tx_hash,
        log_index=raw_log.get("logIndex", 0),
        block_number=raw_log.get("blockNumber", 0),
        event_name=decoded_event.get("event", "Unknown"),
        raw_data=json.dumps({str(k): str(v) for k, v in decoded_event.get("args", {}).items()}),
    ).on_conflict_do_nothing(constraint="uq_event_logs_tx_log")

    result = await session.execute(stmt)
    if result.rowcount == 0:
        return

    handler = EVENT_HANDLERS.get(decoded_event.get("event"))
    if handler:
        await handler(session, decoded_event.get("args", {}), raw_log)
    await session.commit()

@handles("InvoiceCreated")
async def _on_invoice_created(session: AsyncSession, args: dict, raw_log: dict):
    stmt = insert(Invoice).values(
        invoice_id=args.get("invoiceId", "0x"),
        payer=(args.get("payer", "0x") or "0x0000000000000000000000000000000000000000").lower(),
        payee=(args.get("payee", "0x") or "0x0000000000000000000000000000000000000000").lower(),
        token=(args.get("token", "0x") or "0x0000000000000000000000000000000000000000").lower(),
        amount=str(args.get("amount", 0)),
        status=InvoiceStatus.CREATED,
        created_at=datetime.now(timezone.utc),
        updated_at=datetime.now(timezone.utc),
        block_number=raw_log.get("blockNumber", 0),
        tx_hash=raw_log.get("transactionHash", "0x").hex() if isinstance(raw_log.get("transactionHash"), bytes) else raw_log.get("transactionHash", "0x"),
    ).on_conflict_do_nothing(index_elements=["invoice_id"])
    await session.execute(stmt)

@handles("FundsLocked")
async def _on_funds_locked(session: AsyncSession, args: dict, raw_log: dict):
    await session.execute(
        Invoice.__table__.update()
        .where(Invoice.invoice_id == args.get("invoiceId", "0x"))
        .values(status=InvoiceStatus.FUNDED, updated_at=datetime.now(timezone.utc))
    )

@handles("DeliveryConfirmed")
async def _on_delivery_confirmed(session: AsyncSession, args: dict, raw_log: dict):
    await session.execute(
        Invoice.__table__.update()
        .where(Invoice.invoice_id == args.get("invoiceId", "0x"))
        .values(status=InvoiceStatus.DELIVERED, updated_at=datetime.now(timezone.utc))
    )

@handles("DisputeRaised")
async def _on_dispute_raised(session: AsyncSession, args: dict, raw_log: dict):
    await session.execute(
        Invoice.__table__.update()
        .where(Invoice.invoice_id == args.get("invoiceId", "0x"))
        .values(status=InvoiceStatus.DISPUTED, updated_at=datetime.now(timezone.utc))
    )

@handles("FundsReleased")
async def _on_funds_released(session: AsyncSession, args: dict, raw_log: dict):
    await session.execute(
        Invoice.__table__.update()
        .where(Invoice.invoice_id == args.get("invoiceId", "0x"))
        .values(status=InvoiceStatus.SETTLED, updated_at=datetime.now(timezone.utc))
    )

@handles("DisputeResolved")
async def _on_dispute_resolved(session: AsyncSession, args: dict, raw_log: dict):
    await session.execute(
        Invoice.__table__.update()
        .where(Invoice.invoice_id == args.get("invoiceId", "0x"))
        .values(status=InvoiceStatus.SETTLED, updated_at=datetime.now(timezone.utc))
    )

@handles("InvoiceCancelled")
async def _on_invoice_cancelled(session: AsyncSession, args: dict, raw_log: dict):
    await session.execute(
        Invoice.__table__.update()
        .where(Invoice.invoice_id == args.get("invoiceId", "0x"))
        .values(status=InvoiceStatus.CANCELLED, updated_at=datetime.now(timezone.utc))
    )
