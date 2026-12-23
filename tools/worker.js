// Game Clock checker for Cloudflare Workers. A cron trigger runs it every minute.
// It signs in to Firebase as the robot account, then for each player:
//   - stops a running clock once the day's time reaches the stop time (3:00 by default)
//   - tells the parents when a clock starts
//   - sends the 15-minutes-left, limit-reached and clock-stopped alerts through ntfy.sh, once each
// GET /status/<player> answers {"locked": true|false} for the computer lock agents.
// Secret needed in the Worker settings: ROBOT_PASSWORD (the robot@kids.youare.nz password).

const DB = "https://game-clock-e0a8c-default-rtdb.asia-southeast1.firebasedatabase.app";
const API_KEY = "AIzaSyAdfMK-RzNVyicdHgqA7EUTpGn7QRUz3P0";
const ROBOT = "robot@kids.youare.nz";
const PARENT_TOPIC = "gc-jJUeTtLm5cRpBU3Kfe7I";
const KIDS = {
  eagle: { name: "Eagle 🦅", topic: "gc-vxbmeDInWnQe9uQS" },
  bear: { name: "Bear 🐻", topic: "gc-JyWLTQlmyBDN3RCN" },
  lion: { name: "Lion 🦁", topic: "gc-y4HPjHIyBnAsd4xV" },
};
const DEFAULTS = { cap: 150, bonus: 120, stop: 180, warn: 15 };

let token = null, tokenUntil = 0;
async function idToken(env) {
  if (token && Date.now() < tokenUntil) return token;
  const r = await fetch(`https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${API_KEY}`, {
    method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ email: ROBOT, password: env.ROBOT_PASSWORD, returnSecureToken: true }),
  });
  if (!r.ok) throw new Error("robot sign-in failed: " + r.status);
  const j = await r.json();
  token = j.idToken; tokenUntil = Date.now() + 50 * 60 * 1000;
  return token;
}
async function db(env, path, method = "GET", body) {
  const r = await fetch(`${DB}/${path}.json?auth=${await idToken(env)}`, {
    method, headers: body ? { "Content-Type": "application/json" } : {}, body: body ? JSON.stringify(body) : undefined,
  });
  if (!r.ok) throw new Error(`${method} ${path}: ${r.status}`);
  return r.json();
}

const nzDay = t => new Intl.DateTimeFormat("en-CA", { timeZone: "Pacific/Auckland", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(t));
const fmt = m => { m = Math.round(m); return Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0"); };

async function state(env) {
  const now = Date.now(), day = nzDay(now);
  const [cfg, today, locks, sent] = await Promise.all([
    db(env, "cfg"), db(env, `days/${day}`), db(env, "locks"), db(env, `sent/${day}`),
  ]);
  const c = cfg || {};
  const out = {};
  for (const k of Object.keys(KIDS)) {
    const extra = Number(c.extra?.[day]?.[k]) || 0;
    const cap = (c.kids?.[k]?.cap || c.cap || DEFAULTS.cap) + extra;
    const stop = Math.max((c.hardStop || DEFAULTS.stop) + extra, cap);
    const sessions = Object.entries(today?.[k] || {});
    let ms = 0;
    for (const [, s] of sessions) if (typeof s.s === "number") ms += (typeof s.e === "number" ? s.e : now) - s.s;
    const used = Math.max(0, ms / 60000);
    const open = sessions.filter(([, s]) => typeof s.s === "number" && typeof s.e !== "number").map(([id]) => id);
    const locked = locks?.[k]?.on === true || (c.auto !== false && used >= stop);
    out[k] = { cap, stop, used, open, locked };
  }
  return { day, out, sent: sent || {} };
}

async function ntfy(topic, seq, title, body, priority, tag) {
  const q = new URLSearchParams({ title, priority, tags: tag });
  const r = await fetch(`https://ntfy.sh/${topic}/${seq}?${q}`, { method: "POST", body });
  if (!r.ok) throw new Error("ntfy " + r.status);
}

async function check(env) {
  const { day, out, sent } = await state(env);
  for (const [k, s] of Object.entries(out)) {
    const { name, topic } = KIDS[k];
    let stoppedNow = false;
    if (s.used >= s.stop) {
      for (const id of s.open) {
        await db(env, `days/${day}/${k}/${id}`, "PATCH", { e: { ".sv": "timestamp" }, by: "auto" });
        stoppedNow = true;
      }
    }
    // Tell the parents once when a clock starts.
    for (const id of s.open) {
      const key = `start-${k}-${id}`;
      if (sent[key] || stoppedNow) continue;
      await ntfy(PARENT_TOPIC, key, "Clock started", `${name} started his clock (${fmt(s.used)} played today)`, "3", "joystick");
      await db(env, `sent/${day}/${key}`, "PUT", true);
    }
    const warn = Math.max(0, s.cap - DEFAULTS.warn);
    const steps = [];
    if (s.used >= s.stop && s.stop > s.cap) {
      if (stoppedNow || s.used <= s.stop + 10)
        steps.push([s.stop, "Clock stopped", `${name}'s clock stopped at ${fmt(s.stop)}`, `Your clock stopped at ${fmt(s.stop)}.`, "5", "stop_sign"]);
    } else if (s.used >= s.cap) {
      steps.push([s.cap, "Daily limit reached", `${name} reached ${fmt(s.cap)} today`, `You reached ${fmt(s.cap)} for today. From now you lose a point a minute.`, "5", "stop_sign"]);
    } else if (s.used >= warn) {
      steps.push([warn, "Heads up", `${name} has ${DEFAULTS.warn} minutes left (${fmt(warn)} played)`, `You have ${DEFAULTS.warn} minutes left today.`, "4", "hourglass"]);
    }
    for (const [th, title, parentMsg, kidMsg, prio, tag] of steps) {
      const seq = `${k}-${day}-${Math.round(th)}`;
      if (sent[seq]) continue;
      await ntfy(PARENT_TOPIC, seq, title, parentMsg, "4", tag);
      const kidTitle = { "Heads up": "15 minutes left", "Daily limit reached": "Game time is up" }[title] || title;
      await ntfy(topic, seq, kidTitle, kidMsg, prio, tag);
      await db(env, `sent/${day}/${seq}`, "PUT", true);
    }
  }
}

export default {
  async scheduled(event, env, ctx) { ctx.waitUntil(check(env)); },
  async fetch(request, env) {
    const url = new URL(request.url);
    const m = url.pathname.match(/^\/status\/(eagle|bear|lion)$/);
    try {
      if (m) {
        const { out } = await state(env);
        return Response.json({ locked: out[m[1]].locked });
      }
      if (url.pathname === "/run") { await check(env); return new Response("checked"); }
      return new Response("Game Clock checker");
    } catch (e) {
      return new Response("error: " + e.message, { status: 500 });
    }
  },
};
