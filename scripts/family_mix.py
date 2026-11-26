"""Run mix inside family_dashboard with private checkout-local .env settings."""
import os
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
env = os.environ.copy()
settings = root / ".env"
if settings.exists():
    for line in settings.read_text().splitlines():
        if line and not line.startswith("#"):
            key, value = line.split("=", 1)
            env.setdefault(key, value)
raise SystemExit(subprocess.call(["mix", *sys.argv[1:]], cwd=root / "family_dashboard", env=env))
