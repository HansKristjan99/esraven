from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select
from app.database import get_session
from app.models.invoice import Invoice
from app.models.event_log import EventLog

router = APIRouter(tags=["transactions"])

@router.get("/invoices/{invoice_id}/history")
async def get_invoice_history(invoice_id: str, session: AsyncSession = Depends(get_session)):
    invoice = await session.scalar(
        select(Invoice).where(Invoice.invoice_id == invoice_id)
    )
    if not invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")

    logs = await session.scalars(
        select(EventLog)
        .where(EventLog.raw_data.contains(invoice_id))
        .order_by(EventLog.block_number.asc())
    )
    return [
        {
            "event": log.event_name,
            "block": log.block_number,
            "tx": log.tx_hash,
            "log_index": log.log_index,
            "data": log.raw_data,
        }
        for log in logs
    ]
