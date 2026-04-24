from pydantic_settings import BaseSettings, SettingsConfigDict
from functools import lru_cache

class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8")

    DATABASE_URL: str = "postgresql+asyncpg://invoices:invoices@localhost:5432/invoices"
    RPC_URL: str = "http://localhost:8545"
    WS_RPC_URL: str | None = None
    CONTRACT_ADDRESS: str = "0x0000000000000000000000000000000000000000"
    DEPLOY_BLOCK: int = 0
    POLL_INTERVAL_SECONDS: int = 2
    LOG_CHUNK_SIZE: int = 2000
    CHAIN_ID: int = 31337

@lru_cache
def get_settings() -> Settings:
    return Settings()
