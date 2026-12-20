"""Game Clock alert checker. Runs every few minutes on GitHub Actions.

Reads today's game time from Firebase (public read) and sends the 15-minutes-left
and limit-reached alerts through ntfy.sh when a player crosses them. Each alert has a
fixed id per player, day and threshold, so it is sent once, even if a phone already sent it.
"""
import json, re, time, urllib.request, urllib.parse
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

CFG_JS = open("config.js", encoding="utf-8").read()
DB = re.search(r'databaseURL:\s*"([^"]+)"', CFG_JS).group(1)
PARENT = re.search(r'alertTopic:\s*"([^"]+)"', CFG_JS).group(1)
KID_TOPICS = dict(re.findall(r'(\w+):\s*"(gc-[^"]+)"', re.search(r'kidTopics:\s*\{([^}]*)\}', CFG_JS).group(1)))
KIDS = re.findall(r'\{\s*id:\s*"(\w+)",\s*name:\s*"([^"]+)"\s*\}', CFG_JS)
DEFAULT_CAP = int(re.search(r'defaultCap:\s*(\d+)', CFG_JS).group(1))
DEFAULT_STOP = int(re.search(r'defaultStop:\s*(\d+)', CFG_JS).group(1))
WARN = int(re.search(r'warnBefore:\s*(\d+)', CFG_JS).group(1))

def get(url):
    with urllib.request.urlopen(url, timeout=20) as r:
        return r.read().decode()

def sent_ids(topic):
    ids = set()
    for line in get(f"https://ntfy.sh/{topic}/json?poll=1&since=12h&scheduled=1").splitlines():
        if line.strip():
            m = json.loads(line)
            if m.get("sequence_id"):
                ids.add(m["sequence_id"])
    return ids

def fmt(m):
    m = int(round(m)); return f"{m // 60}:{m % 60:02d}"

def send(topic, seq, title, body, prio, tag):
    q = urllib.parse.urlencode({"title": title, "priority": prio, "tags": tag})
    req = urllib.request.Request(f"https://ntfy.sh/{topic}/{seq}?{q}", data=body.encode(), method="POST")
    urllib.request.urlopen(req, timeout=20).read()
    print("sent", topic[:6], seq, title)

now_ms = time.time() * 1000
day = datetime.now(ZoneInfo("Pacific/Auckland")).strftime("%Y-%m-%d")
cfg = json.loads(get(f"{DB}/cfg.json")) or {}
today = json.loads(get(f"{DB}/days/{day}.json")) or {}
already = {t: sent_ids(t) for t in [PARENT, *KID_TOPICS.values()]}

def auto_stop(kid, sid):
    body = json.dumps({"e": {".sv": "timestamp"}, "by": "auto"}).encode()
    req = urllib.request.Request(f"{DB}/days/{day}/{kid}/{sid}.json", data=body, method="PATCH",
                                 headers={"Content-Type": "application/json"})
    urllib.request.urlopen(req, timeout=20).read()
    print("auto-stopped", kid, sid)

for kid, name in KIDS:
    sessions = (today.get(kid) or {}).values()
    used = sum(((s["e"] if isinstance(s.get("e"), (int, float)) else now_ms) - s["s"]) for s in sessions if isinstance(s.get("s"), (int, float))) / 60000
    extra = float(((cfg.get("extra") or {}).get(day) or {}).get(kid) or 0)
    cap = (((cfg.get("kids") or {}).get(kid) or {}).get("cap") or cfg.get("cap") or DEFAULT_CAP) + extra
    stop = max((cfg.get("hardStop") or DEFAULT_STOP) + extra, cap)
    print(kid, fmt(used), "of", fmt(cap), "stop", fmt(stop))
    stopped_now = False
    if used >= stop:
        for sid, s in (today.get(kid) or {}).items():
            if isinstance(s.get("s"), (int, float)) and not isinstance(s.get("e"), (int, float)):
                try: auto_stop(kid, sid); stopped_now = True
                except Exception as ex: print("auto-stop failed", kid, ex)
    for th in (max(0, cap - WARN), cap, stop):
        th = int(round(th))
        if used < th or (th < cap and used >= cap) or (th == cap and stop > cap and used >= stop):
            continue  # not reached yet, or skip an alert that a later one has overtaken
        seq = f"{kid}-{day}-{th}"
        if th >= stop and stop > cap:
            if not stopped_now and used > stop + 10:
                continue  # stopped long ago by hand; a "stopped at" alert would mislead
            for topic, body in ((PARENT, f"{name}'s clock stopped at {fmt(stop)}"), (KID_TOPICS.get(kid), f"Your clock stopped at {fmt(stop)}.")):
                if topic and seq not in already[topic]:
                    send(topic, seq, "Clock stopped", body, "5", "stop_sign")
            continue
        at_cap = th >= cap
        if seq not in already[PARENT]:
            send(PARENT, seq, "Daily limit reached" if at_cap else "Heads up",
                 f"{name} reached {fmt(cap)} today" if at_cap else f"{name} has {WARN} minutes left ({fmt(th)} played)",
                 "4", "stop_sign" if at_cap else "hourglass")
        kt = KID_TOPICS.get(kid)
        if kt and seq not in already[kt]:
            send(kt, seq, "Game time is up" if at_cap else "15 minutes left",
                 f"You reached {fmt(cap)} for today. From now you lose a point a minute." if at_cap else f"You have {WARN} minutes left today.",
                 "5" if at_cap else "4", "stop_sign" if at_cap else "hourglass")
