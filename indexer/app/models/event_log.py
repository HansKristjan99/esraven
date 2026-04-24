from sqlalchemy import Column, String, Integer, BigInteger, Text, UniqueConstraint
from app.database import Base

class EventLog(Base):
    __tablename__ = "event_logs"

    id = Column(BigInteger, primary_key=True, autoincrement=True)
    tx_hash = Column(String(66), nullable=False)
    log_index = Column(Integer, nullable=False)
    block_number = Column(Integer, nullable=False, index=True)
    event_name = Column(String(100), nullable=False)
    raw_data = Column(Text, nullable=False)

    __table_args__ = (
        UniqueConstraint("tx_hash", "log_index", name="uq_event_logs_tx_log"),
    )

class IndexerState(Base):
    __tablename__ = "indexer_state"

    key = Column(String(50), primary_key=True)
    value = Column(String(100), nullable=False)
