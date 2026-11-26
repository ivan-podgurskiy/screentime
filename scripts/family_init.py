"""Generate local secrets without printing them or overwriting existing settings."""
import os
from pathlib import Path
import secrets

path = Path(__file__).resolve().parents[1] / ".env"
try:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
except FileExistsError:
    raise SystemExit(".env already exists; left unchanged")
with os.fdopen(fd, "w") as file:
    file.write(f"PGPASSWORD={secrets.token_urlsafe(32)}\nSECRET_KEY_BASE={secrets.token_urlsafe(64)}\nPROFILE_BOOTSTRAP_PASSWORD={secrets.token_urlsafe(24)}\nFAMILY_SLUG=demo\n")
print("Created private .env. The first demo adult signs in as Alex using PROFILE_BOOTSTRAP_PASSWORD.")
