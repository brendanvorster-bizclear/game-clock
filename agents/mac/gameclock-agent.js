// Game Clock lock agent for macOS. launchd runs it as root every 30 seconds:
//   osascript -l JavaScript gameclock-agent.js <kid> <skipUser,skipUser>
// When the boy is locked (by a parent, or by reaching his limit with auto lock on)
// it logs out whoever is at the screen, unless that account is on the skip list,
// after a 60 second warning period.
ObjC.import("stdlib");
const app = Application.currentApplication();
app.includeStandardAdditions = true;
const sh = c => app.doShellScript(c);
const DB = "https://game-clock-e0a8c-default-rtdb.asia-southeast1.firebasedatabase.app";
const STATE = "/var/db/gameclock-locked-since";
const DEFAULT_CAP = 150;

function get(path) {
  const txt = sh(`/usr/bin/curl -fsS --max-time 15 '${DB}/${path}.json'`);
  return JSON.parse(txt || "null");
}

function run(argv) {
  const kid = argv[0];
  const skip = (argv[1] || "").split(",").filter(Boolean).concat(["root", "loginwindow", "_mbsetupuser"]);
  if (!/^(eagle|bear|lion)$/.test(kid)) return "bad kid";
  let locked;
  try {
    const lock = get(`locks/${kid}`);
    if (lock && lock.on === true) locked = true;
    else {
      const cfg = get("cfg") || {};
      if (cfg.auto === false) locked = false;
      else {
        const day = sh("TZ=Pacific/Auckland /bin/date +%F");
        const extra = Number(cfg.extra && cfg.extra[day] && cfg.extra[day][kid]) || 0;
        const cap = ((cfg.kids && cfg.kids[kid] && cfg.kids[kid].cap) || cfg.cap || DEFAULT_CAP) + extra;
        const stop = Math.max((cfg.hardStop || 180) + extra, cap);
        const sessions = get(`days/${day}/${kid}`) || {};
        const now = Date.now();
        let ms = 0;
        for (const k in sessions) {
          const s = sessions[k];
          if (typeof s.s === "number") ms += (typeof s.e === "number" ? s.e : now) - s.s;
        }
        locked = ms / 60000 >= stop;
      }
    }
  } catch (e) {
    return "no answer, leaving as is";
  }

  if (!locked) { sh(`/bin/rm -f ${STATE}`); return "open"; }

  const since = Number(sh(`/bin/cat ${STATE} 2>/dev/null || echo 0`)) || 0;
  if (!since) { sh(`/bin/date +%s > ${STATE}`); return "lock seen"; }
  if (Date.now() / 1000 - since < 60) return "waiting";

  const user = sh("/usr/bin/stat -f%Su /dev/console");
  if (skip.includes(user)) return "skip " + user;
  const uid = sh(`/usr/bin/id -u '${user.replace(/'/g, "")}'`);
  sh(`/bin/launchctl bootout gui/${uid} || true`);
  return "logged out " + user;
}
