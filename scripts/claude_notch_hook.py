#!/usr/bin/env python3
"""
Hook de Claude Code -> Dynamic Notch.

Claude Code ejecuta este script en sus eventos de ciclo de vida (UserPromptSubmit, PreToolUse,
PostToolUse, Notification, Stop, SessionEnd) y le pasa un JSON por stdin. El script mantiene el
estado de cada sesión en /tmp y envía un resumen a Dynamic Notch (POST 127.0.0.1:48123/claude),
que lo muestra como la bolita satélite de Claude.

El progreso sale de la lista de tareas de Claude (herramienta update_plan) cuando existe:
(pasos completados + avance dentro del paso actual) / total. Sin lista, avanza de forma
asintótica con cada herramienta. Siempre es monótono dentro de un turno.

Reglas: nunca bloquear ni alterar a Claude. Sin salida por stdout, siempre exit 0, timeouts cortos.
"""
import fcntl
import json
import math
import os
import sys
import time
import urllib.request

IPC_URL = "http://127.0.0.1:48123/claude"
STATE_DIR = "/tmp/dynamic_notch_claude"
PROGRESS_CEILING = 0.97


def post(payload):
    try:
        req = urllib.request.Request(
            IPC_URL,
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        urllib.request.urlopen(req, timeout=0.3).read()
    except Exception:
        pass  # Dynamic Notch no está abierto: no pasa nada


def basename(path):
    return os.path.basename(str(path).rstrip("/")) if path else ""


def short(text, limit=72):
    text = " ".join(str(text).split())
    return text if len(text) <= limit else text[: limit - 1] + "…"


def describe_tool(name, tool_input):
    """Frase corta y humana de lo que Claude está haciendo."""
    ti = tool_input if isinstance(tool_input, dict) else {}
    fname = basename(ti.get("file_path") or ti.get("notebook_path") or ti.get("path") or "")
    if name == "Read":
        return ("doc.text", f"Leyendo {fname}" if fname else "Leyendo archivos")
    if name in ("Edit", "MultiEdit", "NotebookEdit"):
        return ("pencil", f"Editando {fname}" if fname else "Editando código")
    if name == "Write":
        return ("square.and.pencil", f"Escribiendo {fname}" if fname else "Creando archivo")
    if name == "Bash":
        desc = ti.get("description") or ""
        if desc:
            return ("terminal", short(desc))
        cmd = (ti.get("command") or "").strip().split()
        return ("terminal", f"Ejecutando {cmd[0]}" if cmd else "Ejecutando comando")
    if name in ("Grep", "Glob"):
        pattern = ti.get("pattern") or ""
        return ("magnifyingglass", f"Buscando “{short(pattern, 28)}”" if pattern else "Buscando en el código")
    if name in ("WebSearch", "WebFetch"):
        return ("globe", "Investigando en la web")
    if name in ("Agent", "Task"):
        return ("person.2", short("Delegando: " + (ti.get("description") or "subtarea")))
    if name == "Skill":
        return ("wand.and.stars", f"Usando skill {ti.get('skill', '')}".strip())
    if name == "ToolSearch":
        return ("shippingbox", "Cargando herramientas")
    if name.endswith("update_plan"):
        return ("checklist", "Actualizando el plan")
    if name.endswith("wrap_up"):
        return ("checkmark.seal", "Cerrando el turno")
    if "Browser" in name or "chrome" in name:
        return ("safari", "Usando el navegador")
    if "Simulator" in name:
        return ("iphone", "Probando en el simulador")
    if name.startswith("mcp__"):
        return ("puzzlepiece", short(name.split("__")[-1].replace("_", " ").capitalize(), 40))
    return ("sparkle", short(name, 40))


def apply_plan_update(state, tool_input):
    """Replica la semántica de update_plan: items (lista completa), advance, done, start."""
    ti = tool_input if isinstance(tool_input, dict) else {}
    steps = state.get("steps", [])
    if isinstance(ti.get("items"), list):
        steps = [
            {"title": short(it.get("content", ""), 60), "status": it.get("status", "pending")}
            for it in ti["items"]
            if isinstance(it, dict)
        ]
    if ti.get("advance"):
        idx = next((i for i, s in enumerate(steps) if s["status"] == "in_progress"), None)
        if idx is not None:
            steps[idx]["status"] = "completed"
            nxt = next((i for i in range(idx + 1, len(steps)) if steps[i]["status"] == "pending"), None)
            if nxt is not None:
                steps[nxt]["status"] = "in_progress"
    for n in ti.get("done", []) or []:
        if isinstance(n, int) and 1 <= n <= len(steps):
            steps[n - 1]["status"] = "completed"
    start = ti.get("start")
    if isinstance(start, int) and 1 <= start <= len(steps):
        for s in steps:
            if s["status"] == "in_progress":
                s["status"] = "pending"
        steps[start - 1]["status"] = "in_progress"
    current = next((i for i, s in enumerate(steps) if s["status"] == "in_progress"), None)
    if current != state.get("current_step"):
        state["within_step"] = 0.0  # Nuevo paso: el avance interno empieza de cero
    state["current_step"] = current
    state["steps"] = steps


def compute_progress(state):
    steps = state.get("steps", [])
    if steps:
        total = len(steps)
        done = sum(1 for s in steps if s["status"] == "completed")
        within = state.get("within_step", 0.0) if state.get("current_step") is not None else 0.0
        raw = (done + within) / total
    else:
        # Sin plan: curva asintótica por número de herramientas
        raw = 0.9 * (1.0 - math.exp(-state.get("tools", 0) / 18.0))
    progress = max(state.get("progress", 0.0), min(PROGRESS_CEILING, raw))
    state["progress"] = progress
    return progress


def is_automatic(prompt):
    return (prompt or "").lstrip().startswith(
        ("<task-notification", "[SYSTEM NOTIFICATION", "<system-reminder", "<side-sessions-event", "<ci-monitor-event"))


def new_turn_state(prompt, now):
    first_line = next((l for l in str(prompt).splitlines() if l.strip()), "")
    return {
        "title": short(first_line, 64) or "Nueva tarea",
        "started_at": now,
        "state": "working",
        "steps": [],
        "current_step": None,
        "within_step": 0.0,
        "progress": 0.02,
        "tools": 0,
        "files": [],
        "icon": "sparkle",
        "action": "Pensando…",
    }


def summary(session, event, state, now):
    """Lo que recibe Dynamic Notch"""
    return {
        "session": session[:8],
        "event": event,
        "state": state.get("state", "working"),
        "needs": state.get("needs", "") if state.get("state") == "waiting" else "",
        "reason": state.get("reason", "") if state.get("state") == "waiting" and state.get("needs") == "error" else "",
        "title": state.get("title", ""),
        "project": state.get("project", ""),
        "progress": state.get("progress", 0.0),
        "steps": state.get("steps", []),
        "stepIndex": state.get("current_step"),
        "action": state.get("action", ""),
        "icon": state.get("icon", "sparkle"),
        "tools": state.get("tools", 0),
        "files": state.get("files", []),
        "startedAt": state.get("started_at", now),
    }


def wait_for_user(state, needs, message):
    """needs: "permission", "question" o "error"; la tele avisa según cuál sea"""
    state["state"] = "waiting"
    state["needs"] = needs
    state["icon"] = "hand.raised"
    state["action"] = short(message)


# Tipo de error de Claude Code (evento StopFailure) -> (motivo, qué decir)
ERRORS = {
    "rate_limit": ("usage", "Se acabó el uso por ahora"),
    "billing_error": ("usage", "Se acabó el uso por ahora"),
    "authentication_failed": ("login", "Hay que volver a iniciar sesión"),
    "oauth_org_not_allowed": ("login", "Hay que volver a iniciar sesión"),
    "account_on_hold": ("login", "Hay que revisar la cuenta"),
    "server_error": ("server", "Claude no responde"),
}


def stopped_by_error(state, error):
    reason, message = ERRORS.get(error, ("other", "Algo falló y se detuvo"))
    wait_for_user(state, "error", message)
    state["reason"] = reason
    state["icon"] = "exclamationmark.triangle"


def state_path(session):
    name = "".join(c for c in session if c.isalnum() or c in "-_") or "default"
    return os.path.join(STATE_DIR, f"{name}.json")


def state_file(session):
    """Trae el título de lo que pediste: sólo lo puede leer este usuario"""
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    os.chmod(STATE_DIR, 0o700)
    fh = os.fdopen(os.open(state_path(session), os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600), "r+")
    os.fchmod(fh.fileno(), 0o600)
    return fh


def report_permission(data, waiting, message=""):
    """La usa claude_permission_hook.py: Claude está detenido esperando un permiso, o ya le contestaron"""
    session = str(data.get("session_id") or "default")
    now = time.time()
    with state_file(session) as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)
        fh.seek(0)
        try:
            state = json.loads(fh.read() or "{}")
        except Exception:
            state = {}
        if not state:
            state = new_turn_state("", now)
            state["project"] = basename(data.get("cwd", ""))
        if waiting:
            wait_for_user(state, "permission", message)
        else:
            state["state"] = "working"
            state["icon"], state["action"] = "sparkle", "Continuando…"
        fh.seek(0)
        fh.truncate()
        json.dump(state, fh)
    post(summary(session, "PermissionRequest", state, now))


def main():
    try:
        data = json.loads(sys.stdin.read() or "{}")
    except Exception:
        return
    event = data.get("hook_event_name", "")
    session = str(data.get("session_id") or "default")
    now = time.time()

    with state_file(session) as fh:
        fcntl.flock(fh, fcntl.LOCK_EX)  # Herramientas en paralelo: un escritor a la vez
        fh.seek(0)
        try:
            state = json.loads(fh.read() or "{}")
        except Exception:
            state = {}

        tool_name = data.get("tool_name", "")
        tool_input = data.get("tool_input", {})

        if event == "UserPromptSubmit" and state and is_automatic(data.get("prompt", "")):
            # Aviso del propio Claude Code (terminó algo en segundo plano): sigue siendo la misma petición
            if state.get("state") == "done":
                title = state.get("title", "")
                state = new_turn_state("", now)
                state["title"] = title
                state["project"] = basename(data.get("cwd", ""))
        elif event == "UserPromptSubmit" or not state:
            state = new_turn_state(data.get("prompt", ""), now)
            state["project"] = basename(data.get("cwd", ""))

        if event == "PreToolUse":
            state["state"] = "working"
            state["icon"], state["action"] = describe_tool(tool_name, tool_input)
            if tool_name in ("AskUserQuestion", "ExitPlanMode"):
                wait_for_user(state, "question", "Claude tiene una pregunta")
        elif event == "PostToolUse":
            if state.get("state") == "waiting":
                # El usuario ya respondió al permiso: no dejar el aviso pegado
                state["icon"], state["action"] = "sparkle", "Continuando…"
            state["state"] = "working"
            state["tools"] = state.get("tools", 0) + 1
            if tool_name.endswith("update_plan"):
                apply_plan_update(state, tool_input)
            elif state.get("current_step") is not None:
                # Cada herramienta avanza una fracción de lo que falta del paso actual (máx. 85% del paso)
                w = state.get("within_step", 0.0)
                state["within_step"] = w + (0.85 - w) * 0.18
            if tool_name in ("Edit", "MultiEdit", "Write", "NotebookEdit"):
                f = basename((tool_input or {}).get("file_path") or (tool_input or {}).get("notebook_path"))
                if f and f not in state["files"]:
                    state["files"].append(f)
        elif event == "Notification":
            kind = data.get("notification_type", "")
            if kind == "quota_auto_resume_fired":
                # Volvió a haber uso y siguió solo donde se quedó
                state["state"] = "working"
                state["icon"], state["action"] = "sparkle", "Continuando…"
                event = "UsageIsBack"
                kind = "resumed"
            elif kind == "quota_auto_resume_disabled":
                stopped_by_error(state, "rate_limit")
                kind = "resumed"
            elif kind == "quota_auto_resume_stale":
                wait_for_user(state, "question", "Ya hay uso; espera a que le digas que siga")
                kind = "resumed"
            if kind not in ("", "resumed", "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"):
                return  # "Sigues ahí" después de terminar (idle_prompt), inicio de sesión…: no está detenido
            message = data.get("message") or "Esperando tu respuesta"
            asks_permission = kind == "permission_prompt" or "permission" in message.lower()
            if not kind and not asks_permission:
                return
            if kind != "resumed":
                wait_for_user(state, "permission" if asks_permission else "question", message)
        elif event == "StopFailure":
            stopped_by_error(state, data.get("error", ""))
        elif event == "Stop":
            state["state"] = "done"
            state["progress"] = 1.0
            for s in state.get("steps", []):
                s["status"] = "completed"
            state["icon"] = "checkmark"
            state["action"] = "Listo"
        elif event == "SessionEnd":
            state["state"] = "ended"

        if event not in ("Stop", "SessionEnd"):
            compute_progress(state)

        fh.seek(0)
        fh.truncate()
        json.dump(state, fh)

    post(summary(session, event, state, now))
    if event == "SessionEnd":
        try:
            os.remove(state_path(session))
        except Exception:
            pass


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass
    sys.exit(0)
