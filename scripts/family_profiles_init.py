"""Add a fresh, operator-only initial adult password to an existing private .env."""
from pathlib import Path
import secrets

path = Path(__file__).resolve().parents[1] / ".env"
if path.stat().st_mode & 0o077:
    raise SystemExit(".env must be private: chmod 600 .env")
if any(line.startswith("PROFILE_BOOTSTRAP_PASSWORD=") for line in path.read_text().splitlines()):
    raise SystemExit("Profile bootstrap password already exists; left unchanged.")
with path.open("a") as file:
    file.write(f"PROFILE_BOOTSTRAP_PASSWORD={secrets.token_urlsafe(24)}\n")
print("Added a fresh PROFILE_BOOTSTRAP_PASSWORD to private .env. Existing settings were preserved.")
