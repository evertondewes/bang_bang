#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT_BIN="$(command -v godot4 || command -v godot || true)"

if [[ -z "$GODOT_BIN" ]]; then
  echo "Erro: godot4 / godot nao encontrado no PATH." >&2
  exit 1
fi

# Garante roteamento de audio coerente (evita HDMI desconectado e Sunshine dessincronizado).
# Pode sobrescrever por execucao com: BANGBANG_AUDIO=moonlight|projetor|fone ./iniciar_jogo.sh
if [[ -x "$SCRIPT_DIR/audio_modo.sh" ]]; then
  "$SCRIPT_DIR/audio_modo.sh" "${BANGBANG_AUDIO:-sync}" || true
fi

AUDIO_ARGS=(--audio-driver PulseAudio)
SCREEN_ARGS=()
HAS_SCREEN_ARG=0
IS_HEADLESS=0
for arg in "$@"; do
  if [[ "$arg" == "--audio-driver" || "$arg" == "--headless" ]]; then
    AUDIO_ARGS=()
  fi
  if [[ "$arg" == "--headless" ]]; then
    IS_HEADLESS=1
  fi
  if [[ "$arg" == "--screen" || "$arg" == --screen=* ]]; then
    HAS_SCREEN_ARG=1
  fi
done

# Evita duas instancias abertas ao mesmo tempo (tela congelada / porta UDP 49555 ocupada / audio misturado).
if [[ "$IS_HEADLESS" -eq 0 ]]; then
  GODOT_MATCH="godot.*--path[[:space:]]+$SCRIPT_DIR/core_engine"
  TRACKER_MATCH="python.*$SCRIPT_DIR/tracker/laser_tracker.py"
  if pgrep -f "$GODOT_MATCH" >/dev/null 2>&1 || pgrep -f "$TRACKER_MATCH" >/dev/null 2>&1; then
    echo "Fechando instancia anterior da BangBang Engine..."
    pkill -TERM -f "$GODOT_MATCH" 2>/dev/null || true
    pkill -TERM -f "$TRACKER_MATCH" 2>/dev/null || true
    sleep 0.5
    pkill -KILL -f "$GODOT_MATCH" 2>/dev/null || true
    pkill -KILL -f "$TRACKER_MATCH" 2>/dev/null || true
  fi
fi

# Se houver monitor externo conectado (ex.: projetor HDMI) e o usuario nao fixou tela,
# ja passa --screen 1 direto ao Godot para abrir na tela certa desde o frame 1 (Wayland/X11).
# Sobrescreva com BANGBANG_SCREEN=<n> ou --screen <n> em setups espelhados/3+ monitores.
if [[ "$IS_HEADLESS" -eq 0 && "$HAS_SCREEN_ARG" -eq 0 && -z "${BANGBANG_SCREEN:-}" ]]; then
  EXT_CONN=$(grep -l '^connected$' /sys/class/drm/card*-HDMI-*/status /sys/class/drm/card*-DP-*/status 2>/dev/null | wc -l || true)
  if [[ "${EXT_CONN:-0}" -ge 1 ]]; then
    SCREEN_ARGS=(--screen 1)
  fi
fi

echo "Iniciando BangBang Engine (Linux)..."
echo "(Rastreador de laser inicia e finaliza automaticamente junto com o jogo)"
exec "$GODOT_BIN" "${AUDIO_ARGS[@]}" "${SCREEN_ARGS[@]}" --path "$SCRIPT_DIR/core_engine" "$@"
