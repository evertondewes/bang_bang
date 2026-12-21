#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo "Clique nos 4 cantos da projecao na imagem da camera:"
echo "  1) superior esquerdo  2) superior direito  3) inferior direito  4) inferior esquerdo"
exec python3 "$SCRIPT_DIR/tracker/calibrate.py" "$@"
