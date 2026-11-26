#!/bin/sh
set -eu
/app/bin/family_dashboard eval 'Family.Release.migrate()'
exec /app/bin/family_dashboard start
