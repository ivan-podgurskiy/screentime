"""Operator-only enrollment/recovery of a local family profile (including adults).

Usage: python3 scripts/family_profile.py FAMILY NAME child|parent
The password is prompted without echo, or read with --password-stdin. It never
appears in command arguments or URLs. Requires the running Docker Compose stack.
"""
import argparse
import getpass
import json
from pathlib import Path
import subprocess
import sys
from uuid import uuid4

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("family")
parser.add_argument("name")
parser.add_argument("role", choices=["child", "parent"])
parser.add_argument("--password-stdin", action="store_true")
args = parser.parse_args()
password = sys.stdin.readline().rstrip("\n") if args.password_stdin else getpass.getpass("New personal password (12+ characters): ")
if len(password) < 12 or len(password.encode()) > 1024:
    raise SystemExit("Use at least 12 characters and at most 1024 bytes.")
root = Path(__file__).resolve().parents[1]
private_path = f"/tmp/profile-enrollment-{uuid4().hex}.json"
payload = json.dumps({"family": args.family, "name": args.name, "role": args.role, "password": password})
base = ["docker", "compose", "exec", "-T", "dashboard"]
try:
    subprocess.run(base + ["sh", "-c", 'umask 077; cat > "$1"', "profile-enrollment", private_path],
                   cwd=root, input=payload, text=True, capture_output=True, check=True)
    code = f'p = Jason.decode!(File.read!("{private_path}")); case Family.Accounts.enroll_profile(p["family"], p["name"], p["role"], p["password"]) do {{:ok, member}} -> IO.puts("Enrolled profile ID #{{member.id}}; existing sessions revoked."); {{:error, reason}} -> raise "Enrollment failed: #{{reason}}" end'
    result = subprocess.run(base + ["bin/family_dashboard", "rpc", code], cwd=root, text=True, capture_output=True)
    if result.returncode:
        raise SystemExit("Enrollment failed. Check the family, role and running stack; existing roles cannot be changed here.")
    print(result.stdout.strip())
finally:
    subprocess.run(base + ["rm", "-f", "--", private_path], cwd=root, capture_output=True)
