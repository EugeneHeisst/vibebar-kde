#!/usr/bin/env python3
"""Claude Code + Codex "/status" for the bar, printed as one JSON object.

    aistatus.py            -> {"claude": {...}, "codex": {...}, "at": epoch}

Plan limits come from the same endpoints the CLIs use for /status (/usage):
  Claude: api.anthropic.com/api/oauth/usage   (token from ~/.claude/.credentials.json)
  Codex:  chatgpt.com/backend-api/wham/usage  (token from ~/.codex/auth.json)
Tokens are only READ. They are never refreshed here (refreshing would rotate the
refresh token under the CLIs' feet and log them out); an expired token just yields
"stale": true and the last good limits from the cache.
"""
import base64
import glob
import json
import os
import subprocess
import time
import urllib.request

HOME = os.path.expanduser("~")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", f"{HOME}/.cache"), "serpantinum", "aistatus.json")


def rjson(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return default


def http(url, headers, timeout=10):
    req = urllib.request.Request(url, headers=dict(headers, **{"User-Agent": "serpantinum-kde-bar"}))
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def version(cmd):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=8).stdout.strip()
        return out.split()[-1] if cmd[0].endswith("codex") else out.split()[0]
    except Exception:
        return ""


def running(name):
    from aisessions import agents
    return len(agents(name))


def iso_to_epoch(s):
    from datetime import datetime
    try:
        return int(datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp())
    except Exception:
        return 0


def newest(pattern):
    files = glob.glob(pattern, recursive=True)
    return max(files, key=os.path.getmtime) if files else None


def tail_lines(path, n=400):
    try:
        with open(path, "rb") as f:
            f.seek(0, 2)
            size = f.tell()
            f.seek(max(0, size - 512 * 1024))
            return f.read().decode("utf-8", "replace").splitlines()[-n:]
    except Exception:
        return []


# ------------------------------------------------------------------ claude
def cli_version(provider):
    from aisessions import provider_executable
    executable=provider_executable(provider)
    return version([executable,'--version']) if executable else ''


def claude():
    acc = (rjson(f"{HOME}/.claude.json", {}) or {}).get("oauthAccount") or {}
    cred = (rjson(f"{HOME}/.claude/.credentials.json", {}) or {}).get("claudeAiOauth") or {}
    settings = rjson(f"{HOME}/.claude/settings.json", {}) or {}
    out = {
        "installed": os.path.exists(f"{HOME}/.claude"),
        "version": cli_version("claude"),
        "email": acc.get("emailAddress", ""),
        "org": acc.get("organizationName", ""),
        "plan": cred.get("subscriptionType") or (acc.get("organizationType") or "").replace("claude_", ""),
        "model": settings.get("model") or "",
        "sessions": running("claude"),
        "limits": [],
    }
    # last model actually used (settings.model is null when on the default)
    t = newest(f"{HOME}/.claude/projects/*/*.jsonl")
    if t:
        for line in reversed(tail_lines(t)):
            try:
                m = json.loads(line).get("message") or {}
            except Exception:
                continue
            if m.get("model") and not m["model"].startswith("<"):
                out["lastModel"] = m["model"]
                break
        out["lastActive"] = int(os.path.getmtime(t))

    tok = cred.get("accessToken")
    if not tok or (cred.get("expiresAt") or 0) / 1000 < time.time():
        out["stale"] = True
        return out
    u = http("https://api.anthropic.com/api/oauth/usage",
             {"Authorization": f"Bearer {tok}", "anthropic-beta": "oauth-2025-04-20"})
    names = {"five_hour": "5-hour session", "seven_day": "Weekly · all models",
             "seven_day_opus": "Weekly · Opus", "seven_day_sonnet": "Weekly · Sonnet"}
    for k, label in names.items():
        w = u.get(k)
        if w and w.get("utilization") is not None:
            out["limits"].append({"name": label, "percent": round(w["utilization"]),
                                  "resets": iso_to_epoch(w.get("resets_at") or "")})
    ex = u.get("extra_usage") or {}
    out["extraUsage"] = bool(ex.get("is_enabled"))
    return out


# ------------------------------------------------------------------- codex
def jwt_claims(tok):
    try:
        p = tok.split(".")[1]
        return json.loads(base64.urlsafe_b64decode(p + "=" * (-len(p) % 4)))
    except Exception:
        return {}


def window_name(sec):
    if not sec:
        return "Limit"
    h = round(sec / 3600)
    return "Weekly" if h >= 160 else f"{h}-hour"


def codex():
    auth = rjson(f"{HOME}/.codex/auth.json", {}) or {}
    toks = auth.get("tokens") or {}
    idc = jwt_claims(toks.get("id_token", ""))
    out = {
        "installed": os.path.exists(f"{HOME}/.codex"),
        "version": cli_version("codex"),
        "email": idc.get("email", ""),
        "plan": (idc.get("https://api.openai.com/auth") or {}).get("chatgpt_plan_type", ""),
        "authMode": auth.get("auth_mode", ""),
        "sessions": running("codex"),
        "limits": [],
    }
    # model / approvals / sandbox from the latest session's turn context
    t = newest(f"{HOME}/.codex/sessions/**/*.jsonl")
    if t:
        for line in reversed(tail_lines(t)):
            try:
                e = json.loads(line)
            except Exception:
                continue
            if e.get("type") == "turn_context":
                p = e.get("payload") or {}
                sb = p.get("sandbox_policy")
                out.update(model=p.get("model", ""), effort=p.get("effort") or "",
                           approval=p.get("approval_policy", ""),
                           sandbox=(sb.get("type") if isinstance(sb, dict) else sb) or "")
                break
        out["lastActive"] = int(os.path.getmtime(t))

    tok = toks.get("access_token")
    if not tok or (jwt_claims(tok).get("exp") or 0) < time.time():
        out["stale"] = True
        return out
    u = http("https://chatgpt.com/backend-api/wham/usage",
             {"Authorization": f"Bearer {tok}", "chatgpt-account-id": toks.get("account_id", "")})
    out["plan"] = u.get("plan_type") or out["plan"]
    rl = u.get("rate_limit") or {}
    for k in ("primary_window", "secondary_window"):
        w = rl.get(k)
        if w:
            out["limits"].append({"name": window_name(w.get("limit_window_seconds")),
                                  "percent": round(w.get("used_percent") or 0),
                                  "resets": int(w.get("reset_at") or 0)})
    out["limitReached"] = bool(rl.get("limit_reached"))
    cr = u.get("credits") or {}
    out["credits"] = cr.get("balance") if cr.get("has_credits") else ""
    return out


def opencode():
    from aisessions import provider_executable
    executable = provider_executable('opencode')
    return {
        "installed": bool(executable),
        "version": version([executable, '--version']) if executable else "",
        "sessions": running('opencode'),
        "limits": [],
    }


def main():
    cache = rjson(CACHE, {}) or {}
    res = {"at": int(time.time())}
    import barsettings
    adapters = {"codex":codex,"claude":claude,"opencode":opencode}
    for provider in barsettings.load()['aiProviders']:
        if not provider['enabled']:continue
        name = provider['key']
        fn = adapters.get(name)
        if fn is None:
            res[name] = {"installed":bool(__import__('aisessions').provider_executable(name)),"limits":[]}
            continue
        try:
            r = fn()
        except Exception as e:      # network error etc.: keep the last limits
            r = {"stale": True, "error": str(e)[:120], "limits": []}
        old = cache.get(name) or {}
        if r.get("stale") and not r.get("limits") and old.get("limits"):
            r["limits"] = old["limits"]
            r["limitsAt"] = old.get("limitsAt", 0)
            for k in ("version", "email", "plan", "model"):
                r.setdefault(k, old.get(k, ""))
        elif r.get("limits"):
            r["limitsAt"] = res["at"]
        res[name] = r
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with open(CACHE, "w") as f:
        json.dump(res, f)
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main()
