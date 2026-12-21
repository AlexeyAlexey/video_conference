#!/usr/bin/env python3
"""Reviewer read-only guard (PreToolUse hook).

Denies state-changing / destructive shell commands; allows read-only
verification (ansible-playbook --syntax-check, ansible-vault view,
git diff/status/log, grep, cat, ls, ...).

Only the *command position* of each shell segment is inspected, so a
reviewer can still `grep -rn systemctl .` without tripping the guard.
Fails open on parse errors (the dangerous commands are specific).
"""
import sys
import re
import json


def emit(decision, reason):
    out = {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
            "permissionDecisionReason": reason,
        }
    }
    sys.stdout.write(json.dumps(out) + "\n")


def find_command(o):
    """Recursively locate the shell command string in the tool-input JSON."""
    if isinstance(o, dict):
        for k in ("command", "cmd", "script", "input"):
            v = o.get(k)
            if isinstance(v, str) and v.strip():
                return v
        for v in o.values():
            r = find_command(v)
            if r:
                return r
    elif isinstance(o, list):
        for v in o:
            r = find_command(v)
            if r:
                return r
    return ""


DANGEROUS = {
    "rm", "rmdir", "chmod", "chown", "chgrp", "chroot", "dd", "mkfs", "fdisk",
    "shutdown", "reboot", "halt", "poweroff", "curl", "wget", "nc", "ncat",
    "ssh", "scp", "rsync", "kill", "pkill", "killall", "nohup", "screen", "tmux",
    "apt", "apt-get", "dnf", "yum", "pacman", "zypper", "systemctl", "service",
}
GIT_WRITE = {"push", "commit", "reset", "clean", "checkout", "restore", "rebase", "gc", "am", "merge"}
VAULT_WRITE = {"encrypt", "edit", "rekey", "create"}


def main():
    raw = sys.stdin.read()
    cmd = ""
    try:
        cmd = find_command(json.loads(raw))
    except Exception:
        cmd = ""
    if not cmd:
        cmd = raw

    for seg in re.split(r";|\|\||&&|\||`", cmd):
        seg = seg.strip()
        if not seg:
            continue
        toks = seg.split()
        # Skip leading env assignments (FOO=bar) and wrappers (sudo/env/time/nohup).
        i = 0
        while i < len(toks) and (
            re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", toks[i])
            or toks[i] in ("sudo", "env", "time", "nohup")
        ):
            i += 1
        if i >= len(toks):
            continue
        c = toks[i].split("/")[-1]

        if c in DANGEROUS:
            emit("deny", "Reviewer is read-only: '%s' is a mutating/destructive command." % c)
            return
        if c == "ansible-playbook" and "--syntax-check" not in seg:
            emit("deny", "Reviewer is read-only: real ansible-playbook runs are blocked (only --syntax-check is allowed).")
            return
        if c == "ansible-vault" and i + 1 < len(toks) and toks[i + 1] in VAULT_WRITE:
            emit("deny", "Reviewer is read-only: ansible-vault write operations are blocked.")
            return
        if c == "git" and i + 1 < len(toks) and toks[i + 1] in GIT_WRITE:
            emit("deny", "Reviewer is read-only: destructive git operations are blocked.")
            return

    sys.exit(0)


if __name__ == "__main__":
    main()
