#!/usr/bin/env bash
set -euo pipefail

# Alterna e sincroniza o roteamento de audio PipeWire entre:
#   - moonlight (padrao de testes): sink-sunshine-stereo -> Moonlight (projetor HDMI1 mudo)
#   - projetor  (jogar na sala):    HDMI1 (projetor)
#   - fone      (local):            Headphones / Speaker
#   - sync      (automatico):       mantem o modo escolhido e garante que o Sunshine
#                                   capture o mesmo sink padrao (nunca preso em HDMI2)
#   - status:                       exibe o estado atual do grafo PipeWire

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="${1:-status}"

for cmd in pw-dump wpctl pw-link python3; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    if [[ "$MODE" == "sync" ]]; then
      exit 0
    fi
    echo "[Audio] Erro: comando '$cmd' nao encontrado." >&2
    exit 1
  fi
done

exec python3 - "$MODE" "$SCRIPT_DIR" <<'PY'
import json
import os
import re
import subprocess
import sys

mode = sys.argv[1].strip().lower()
script_dir = sys.argv[2]


def run(cmd, check=True):
    return subprocess.run(cmd, capture_output=True, text=True, check=check)


def dump_pw():
    res = run(["pw-dump"])
    return json.loads(res.stdout)


def parse_state(data):
    sinks = {}
    streams = {}
    links = []
    default_sink_name = None

    for obj in data:
        otype = obj.get("type", "")
        oid = obj.get("id")
        if otype == "PipeWire:Interface:Metadata":
            props = obj.get("props", {})
            if props.get("metadata.name") == "default":
                for entry in obj.get("metadata", []):
                    if entry.get("subject") == 0 and entry.get("key") == "default.audio.sink":
                        val = entry.get("value")
                        if isinstance(val, dict):
                            default_sink_name = val.get("name")
                        elif isinstance(val, str):
                            try:
                                default_sink_name = json.loads(val).get("name")
                            except Exception:
                                default_sink_name = val
        elif otype == "PipeWire:Interface:Node":
            info = obj.get("info", {})
            props = info.get("props", {})
            mc = props.get("media.class", "")
            node_rec = {
                "id": oid,
                "serial": props.get("object.serial"),
                "name": props.get("node.name", ""),
                "desc": props.get("node.description", "") or props.get("node.name", ""),
                "class": mc,
                "state": info.get("state", ""),
                "app": props.get("application.name", ""),
                "props": props,
            }
            if mc == "Audio/Sink":
                sinks[node_rec["name"]] = node_rec
            elif mc.startswith("Stream/"):
                streams[oid] = node_rec
        elif otype == "PipeWire:Interface:Link":
            info = obj.get("info", {})
            links.append({
                "id": oid,
                "state": info.get("state", ""),
                "out_node": info.get("output-node-id"),
                "in_node": info.get("input-node-id"),
                "out_port": info.get("output-port-id"),
                "in_port": info.get("input-port-id"),
            })

    return sinks, streams, links, default_sink_name


def find_sink(sinks, kind):
    if kind == "moonlight":
        return sinks.get("sink-sunshine-stereo")
    if kind == "projetor":
        for name, s in sinks.items():
            if "HiFi__HDMI1__sink" in name:
                return s
        for name, s in sinks.items():
            if "HDMI1" in name:
                return s
        return None
    if kind == "fone":
        for needle in ("HiFi__Headphones__sink", "Headphones", "HiFi__Speaker__sink", "Speaker"):
            for name, s in sinks.items():
                if needle in name:
                    return s
        return None
    return None


def find_sunshine_captures(streams):
    out = []
    for s in streams.values():
        if s["class"] == "Stream/Input/Audio" and (
            s["name"] == "sunshine" or s["app"].lower() == "sunshine"
        ):
            out.append(s)
    return out


def get_game_audio_needles():
    needles = []
    env_match = os.environ.get("BANGBANG_AUDIO_MATCH", "").strip()
    if env_match:
        needles.extend([part.strip().lower() for part in env_match.split(",") if part.strip()])
    project_file = os.path.join(script_dir, "core_engine", "project.godot")
    if os.path.isfile(project_file):
        try:
            with open(project_file, "r", encoding="utf-8", errors="ignore") as f:
                m = re.search(r'^config/name\s*=\s*"([^"]+)"', f.read(), re.MULTILINE)
                if m:
                    proj_name = m.group(1).strip().lower()
                    if proj_name and proj_name not in needles:
                        needles.append(proj_name)
        except OSError:
            pass
    if "bangbang" not in needles:
        needles.append("bangbang")
    return needles


def find_game_streams(streams):
    needles = get_game_audio_needles()
    out = []
    for s in streams.values():
        if s["class"] != "Stream/Output/Audio":
            continue
        hay_name = s["name"].lower()
        hay_app = s["app"].lower()
        if any(n in hay_name or n in hay_app for n in needles):
            out.append(s)
    return out


def describe_mode(sink_name):
    if not sink_name:
        return "DESCONHECIDO"
    if sink_name == "sink-sunshine-stereo":
        return "MOONLIGHT (testes — projetor HDMI1 silencioso)"
    if "HDMI1" in sink_name:
        return "PROJETOR (HDMI1)"
    if "HDMI2" in sink_name:
        return "HDMI2 (desconectado — EVITAR)"
    if "Headphones" in sink_name:
        return "FONE (Headphones)"
    if "Speaker" in sink_name:
        return "NOTEBOOK (Speaker)"
    return sink_name


def has_pw_metadata():
    return run(["which", "pw-metadata"], check=False).returncode == 0


def route_to_sink(target, quiet=False):
    tid = target["id"]
    tname = target["name"]
    tserial = target["serial"]

    run(["wpctl", "set-default", str(tid)])
    run(["wpctl", "set-mute", str(tid), "0"], check=False)

    data = dump_pw()
    sinks, streams, links, _ = parse_state(data)

    # Atualiza metadados e garante links corretos para o stream de captura do Sunshine
    sunshine_nodes = find_sunshine_captures(streams)
    relinked = False
    for sn in sunshine_nodes:
        sid = sn["id"]
        if has_pw_metadata() and tserial is not None:
            run(["pw-metadata", "-n", "default", str(sid), "target.object", str(tserial)], check=False)

        incoming = [lk for lk in links if lk["in_node"] == sid]
        stale = [lk for lk in incoming if lk["out_node"] != tid]
        for lk in stale:
            run(["pw-link", "-d", str(lk["id"])], check=False)
            relinked = True

        # Verifica novamente se ambos os canais FL/FR estao ligados ao monitor do sink alvo
        data2 = dump_pw()
        _, _, links2, _ = parse_state(data2)
        active_from_target = [lk for lk in links2 if lk["in_node"] == sid and lk["out_node"] == tid]
        if len(active_from_target) < 2:
            for ch in ("FL", "FR"):
                r = run(["pw-link", "-w", f"{tname}:monitor_{ch}", f"sunshine:input_{ch}"], check=False)
                if r.returncode == 0:
                    relinked = True

        run(["wpctl", "set-mute", str(sid), "0"], check=False)

    # Se o jogo ja estiver aberto, move o stream dele tambem
    if has_pw_metadata() and tserial is not None:
        for gn in find_game_streams(streams):
            run(["pw-metadata", "-n", "default", str(gn["id"]), "target.object", str(tserial)], check=False)

    if not quiet:
        print(f"[Audio] Modo ativo: {describe_mode(tname)}")
        print(f"[Audio] Sink padrao: {tname} (id={tid})")
        if sunshine_nodes:
            acao = "religado" if relinked else "ja sincronizado"
            print(f"[Audio] Sunshine captura: {tname}:monitor_FL/FR ({acao})")
        else:
            print("[Audio] Sunshine sem sessao Moonlight ativa no momento.")


def print_status():
    data = dump_pw()
    sinks, streams, links, default_sink_name = parse_state(data)
    id_to_name = {s["id"]: s["name"] for s in sinks.values()}
    for s in streams.values():
        id_to_name[s["id"]] = s["name"]

    print(f"Modo atual : {describe_mode(default_sink_name)}")
    print(f"Sink padrao: {default_sink_name or '(nenhum)'}")
    print("\nSinks disponiveis:")
    for name, s in sorted(sinks.items(), key=lambda kv: kv[1]["id"]):
        mark = "*" if name == default_sink_name else " "
        print(f"  {mark} [{s['id']:>3}] {s['state']:<9} {name}")

    sunshine_nodes = find_sunshine_captures(streams)
    print("\nSunshine (Moonlight):")
    if not sunshine_nodes:
        print("  (nenhum stream de captura ativo)")
    else:
        for sn in sunshine_nodes:
            inc = [lk for lk in links if lk["in_node"] == sn["id"]]
            srcs = sorted({id_to_name.get(lk["out_node"], str(lk["out_node"])) for lk in inc})
            print(f"  [{sn['id']}] state={sn['state']} <- {', '.join(srcs) if srcs else '(desconectado!)'}")
            if default_sink_name and srcs != [default_sink_name]:
                print("  AVISO: Sunshine esta capturando um sink diferente do padrao! Rode: ./audio_modo.sh sync")

    print("\nUso: ./audio_modo.sh [moonlight | projetor | fone | next | sync | status]")


def detect_mode_key(sink_name):
    if not sink_name:
        return None
    if sink_name == "sink-sunshine-stereo":
        return "moonlight"
    if "HDMI1" in sink_name:
        return "projetor"
    if "Headphones" in sink_name or "Speaker" in sink_name:
        return "fone"
    return None


CYCLE_ORDER = ("fone", "projetor", "moonlight")


if mode in ("status", "info"):
    print_status()
elif mode in ("moonlight", "teste", "sunshine"):
    sinks, _, _, _ = parse_state(dump_pw())
    target = find_sink(sinks, "moonlight")
    if not target:
        print(
            "[Audio] Erro: 'sink-sunshine-stereo' nao encontrado no PipeWire.\n"
            "        Verifique se o servico do Sunshine esta ativo: systemctl --user status sunshine",
            file=sys.stderr,
        )
        sys.exit(1)
    route_to_sink(target)
elif mode in ("projetor", "hdmi", "hdmi1", "sala"):
    sinks, _, _, _ = parse_state(dump_pw())
    target = find_sink(sinks, "projetor")
    if not target:
        print("[Audio] Erro: sink HDMI1 (projetor) nao encontrado no PipeWire.", file=sys.stderr)
        sys.exit(1)
    route_to_sink(target)
elif mode in ("fone", "headphones", "local"):
    sinks, _, _, _ = parse_state(dump_pw())
    target = find_sink(sinks, "fone")
    if not target:
        print("[Audio] Erro: sink Headphones/Speaker nao encontrado no PipeWire.", file=sys.stderr)
        sys.exit(1)
    route_to_sink(target)
elif mode in ("next", "cycle", "proximo"):
    data = dump_pw()
    sinks, _, _, default_sink_name = parse_state(data)
    cur_key = detect_mode_key(default_sink_name)
    start_idx = (CYCLE_ORDER.index(cur_key) + 1) if cur_key in CYCLE_ORDER else 0
    target = None
    for offset in range(len(CYCLE_ORDER)):
        cand_key = CYCLE_ORDER[(start_idx + offset) % len(CYCLE_ORDER)]
        cand_sink = find_sink(sinks, cand_key)
        if cand_sink:
            target = cand_sink
            break
    if not target:
        print("[Audio] Erro: nenhuma saida de audio disponivel (fone/projetor/moonlight).", file=sys.stderr)
        sys.exit(1)
    route_to_sink(target)
elif mode == "sync":
    data = dump_pw()
    sinks, streams, links, default_sink_name = parse_state(data)
    target = sinks.get(default_sink_name) if default_sink_name else None

    # Nunca deixar no HDMI2 desconectado (gera tempestade de Broken pipe no sof-hda-dsp)
    if target is None or "HDMI2" in target["name"]:
        target = find_sink(sinks, "moonlight") or find_sink(sinks, "projetor") or find_sink(sinks, "fone")

    if target is None:
        sys.exit(0)

    # Verifica se precisa corrigir default ou relink do Sunshine
    need_fix = (default_sink_name != target["name"])
    sunshine_nodes = find_sunshine_captures(streams)
    for sn in sunshine_nodes:
        inc = [lk for lk in links if lk["in_node"] == sn["id"]]
        if len(inc) < 2 or any(lk["out_node"] != target["id"] for lk in inc):
            need_fix = True

    if need_fix:
        route_to_sink(target, quiet=False)
    else:
        run(["wpctl", "set-mute", str(target["id"]), "0"], check=False)
        for sn in sunshine_nodes:
            run(["wpctl", "set-mute", str(sn["id"]), "0"], check=False)
        print(f"[Audio] OK: {describe_mode(target['name'])} (sink={target['name']})")
else:
    print(f"[Audio] Modo invalido: '{mode}'. Use: moonlight | projetor | fone | next | sync | status", file=sys.stderr)
    sys.exit(2)
PY
