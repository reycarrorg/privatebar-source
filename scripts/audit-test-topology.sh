#!/bin/zsh
set -euo pipefail
ROOT="${0:A:h:h}"
/usr/bin/python3 -B "$ROOT/scripts/audit-test-topology.py" "$ROOT"
