from sqlalchemy import Column, String, Numeric, Integer, DateTime, Enum as SAEnum, Index, text
from sqlalchemy.dialects.postgresql import UUID
from app.database import Base
import enum
import uuid
from datetime import datetime, timezone

class InvoiceStatus(str, enum.Enum):
    CREATED = "CREATED"
    FUNDED = "FUNDED"
    DELIVERED = "DELIVERED"
    DISPUTED = "DISPUTED"
    SETTLED = "SETTLED"
    CANCELLED = "CANCELLED"

class Invoice(Base):
    __tablename__ = "invoices"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    invoice_id = Column(String(78), unique=True, nullable=False, index=True)  # decimal uint256, max 78 digits
    payer = Column(String(42), nullable=False, index=True)
    payee = Column(String(42), nullable=False, index=True)
    token = Column(String(42), nullable=False)
    amount = Column(Numeric(precision=78, scale=0), nullable=False)
    status = Column(SAEnum(InvoiceStatus), nullable=False, default=InvoiceStatus.CREATED)
    created_at = Column(DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc))
    updated_at = Column(DateTime(timezone=True), nullable=False, default=lambda: datetime.now(timezone.utc), onupdate=lambda: datetime.now(timezone.utc))
    block_number = Column(Integer, nullable=False)
    tx_hash = Column(String(66), nullable=False)

    __table_args__ = (
        Index("ix_invoices_payer_status", "payer", "status"),
        Index("ix_invoices_payee_status", "payee", "status"),
    )
