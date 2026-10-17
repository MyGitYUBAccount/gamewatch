// POST /api/presence  { usernames: ["..."] } | { userIds: [123] }  ->  { users: [{ username, userId, presence, lastLocation }] }
// Server-side proxy to the public Roblox APIs (the browser cannot call them directly: no CORS). No key needed.
'use strict';
const { readJson, send } = require('./_stripe');

const USERS = 'https://users.roblox.com/v1/usernames/users';
const PRESENCE = 'https://presence.roblox.com/v1/presence/users';

async function postJson(url, body) {
  const r = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' }, body: JSON.stringify(body) });
  if (!r.ok) {
    const e = new Error(`Roblox ${r.status} from ${url}`);
    e.statusCode = 502;
    throw e;
  }
  return r.json();
}

module.exports = async (req, res) => {
  if (req.method !== 'POST') return send(res, 405, { error: 'POST only' });
  try {
    const body = await readJson(req);
    let usernames = Array.isArray(body.usernames) ? body.usernames.map((u) => String(u).trim()).filter(Boolean).slice(0, 50) : [];
    let userIds = Array.isArray(body.userIds) ? body.userIds.map((n) => Number(n)).filter(Number.isFinite).slice(0, 50) : [];
    const byId = new Map();

    if (usernames.length) {
      const d = await postJson(USERS, { usernames, excludeBannedUsers: false });
      for (const u of d.data || []) {
        byId.set(u.id, { username: u.name, displayName: u.displayName, userId: u.id, presence: 0, lastLocation: '' });
        userIds.push(u.id);
      }
    }
    if (!userIds.length) return send(res, 200, { users: [], unresolved: usernames });

    const p = await postJson(PRESENCE, { userIds: [...new Set(userIds)] });
    for (const up of p.userPresences || []) {
      const row = byId.get(up.userId) || { username: null, userId: up.userId };
      row.presence = up.userPresenceType;             // 0 offline, 1 online, 2 in game, 3 in studio
      row.lastLocation = up.lastLocation || '';
      row.lastOnline = up.lastOnline || null;
      byId.set(up.userId, row);
    }
    const found = new Set([...byId.values()].map((r) => (r.username || '').toLowerCase()));
    const unresolved = usernames.filter((u) => !found.has(u.toLowerCase()));
    return send(res, 200, { users: [...byId.values()], unresolved, checkedAt: new Date().toISOString() });
  } catch (err) {
    const status = err.statusCode || 500;
    console.error('[gamewatch presence]', err && err.message);
    return send(res, status, { error: err.message || 'error' });
  }
};
