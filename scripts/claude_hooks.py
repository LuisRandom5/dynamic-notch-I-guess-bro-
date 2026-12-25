#!/usr/bin/env python3
"""
Conecta Claude Code con Dynamic Notch en TODOS tus proyectos (la bolita de Claude, los permisos en la isla y los avisos
en la tele).

  python3 scripts/claude_hooks.py install     los agrega a ~/.claude/settings.json
  python3 scripts/claude_hooks.py uninstall   los quita

Respeta lo que ya tengas ahí y guarda una copia (settings.json.antes-de-dynamic-notch).
"""
import json
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SETTINGS = os.path.expanduser("~/.claude/settings.json")
MARKS = ("claude_notch_hook.py", "claude_permission_hook.py")


def command(script):
    # Si esta carpeta se mueve o se borra, no hace nada: python3 con un archivo que no existe termina con 2, y para
    # Claude Code eso significa "bloquea la herramienta"
    path = os.path.join(HERE, script)
    return f'[ ! -f "{path}" ] || python3 "{path}"'


def wanted():
    status = {"type": "command", "command": command("claude_notch_hook.py"), "timeout": 3, "async": True}
    ask = {"type": "command", "command": command("claude_permission_hook.py"), "timeout": 60}
    hooks = {event: [{"hooks": [status]}] for event in ("UserPromptSubmit", "Notification", "Stop", "StopFailure", "SessionEnd")}
    hooks.update({event: [{"matcher": "*", "hooks": [status]}] for event in ("PreToolUse", "PostToolUse")})
    hooks["PermissionRequest"] = [{"matcher": "*", "hooks": [ask]}]
    return hooks


def without_ours(hooks):
    result = {}
    for event, groups in hooks.items():
        kept = []
        for group in groups:
            others = [h for h in group.get("hooks", []) if not any(m in h.get("command", "") for m in MARKS)]
            if others:
                kept.append({**group, "hooks": others})
        if kept:
            result[event] = kept
    return result


def apply(settings, install):
    hooks = without_ours(settings.get("hooks", {}))
    if install:
        for event, groups in wanted().items():
            hooks[event] = hooks.get(event, []) + groups
    result = {k: v for k, v in settings.items() if k != "hooks"}
    if hooks:
        result["hooks"] = hooks
    return result


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else ""
    if action not in ("install", "uninstall"):
        sys.exit(__doc__)
    settings = {}
    if os.path.exists(SETTINGS):
        with open(SETTINGS) as fh:
            settings = json.load(fh)  # Si está roto se detiene aquí, sin tocarlo
        backup = SETTINGS + ".antes-de-dynamic-notch"
        if not os.path.exists(backup):
            shutil.copy2(SETTINGS, backup)
    os.makedirs(os.path.dirname(SETTINGS), exist_ok=True)
    temporary = SETTINGS + ".tmp"
    with open(temporary, "w") as fh:
        json.dump(apply(settings, action == "install"), fh, indent=2, ensure_ascii=False)
        fh.write("\n")
    os.replace(temporary, SETTINGS)
    print("Listo:", "Claude Code avisa a Dynamic Notch en todos tus proyectos" if action == "install" else "quitado")


if __name__ == "__main__":
    main()
