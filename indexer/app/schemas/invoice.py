from pydantic import BaseModel, ConfigDict
from datetime import datetime
from app.models.invoice import InvoiceStatus

class InvoiceResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    invoice_id: str
    payer: str
    payee: str
    token: str
    amount: str
    status: InvoiceStatus
    created_at: datetime
    updated_at: datetime
    block_number: int
    tx_hash: str

class PaginatedInvoices(BaseModel):
    total: int
    page: int
    size: int
    items: list[InvoiceResponse]
