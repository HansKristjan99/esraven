from fastapi import APIRouter, Depends, Query, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, func
from app.database import get_session
from app.models.invoice import Invoice, InvoiceStatus
from app.schemas.invoice import InvoiceResponse, PaginatedInvoices

router = APIRouter(tags=["invoices"])

@router.get("/invoices", response_model=PaginatedInvoices)
async def list_invoices(
    payer: str | None = Query(None),
    payee: str | None = Query(None),
    status: InvoiceStatus | None = Query(None),
    page: int = Query(1, ge=1),
    size: int = Query(20, le=100),
    session: AsyncSession = Depends(get_session),
):
    q = select(Invoice)
    if payer:
        q = q.where(Invoice.payer == payer.lower())
    if payee:
        q = q.where(Invoice.payee == payee.lower())
    if status:
        q = q.where(Invoice.status == status)

    total = await session.scalar(select(func.count()).select_from(q.subquery()))
    items = await session.scalars(
        q.order_by(Invoice.created_at.desc())
         .offset((page - 1) * size)
         .limit(size)
    )
    return {"total": total or 0, "page": page, "size": size, "items": list(items)}

@router.get("/invoices/{invoice_id}", response_model=InvoiceResponse)
async def get_invoice(invoice_id: str, session: AsyncSession = Depends(get_session)):
    invoice = await session.scalar(
        select(Invoice).where(Invoice.invoice_id == invoice_id)
    )
    if not invoice:
        raise HTTPException(status_code=404, detail="Invoice not found")
    return invoice
