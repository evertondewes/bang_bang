#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "Abrindo o laser_tracker.py isolado (sem o jogo). CTRL+C encerra."
exec python3 "$SCRIPT_DIR/tracker/laser_tracker.py" "$@"
