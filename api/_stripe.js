// Shared Stripe helper for the GameWatch v2 API ("Stripe is the database": no DB, no auth; the paying email is the account).
// Env vars (set in Vercel -> Project -> Settings -> Environment Variables):
//   STRIPE_SECRET_KEY   sk_live_... or sk_test_...
//   STRIPE_PRICE_ID     price_... for GameWatch Pro ($4.99/mo)
'use strict';

const Stripe = require('stripe');

let _client = null;
function stripe() {
  const key = process.env.STRIPE_SECRET_KEY;
  if (!key) {
    const e = new Error('STRIPE_SECRET_KEY is not set');
    e.statusCode = 503;
    throw e;
  }
  if (!_client) _client = new Stripe(key, { apiVersion: '2024-06-20' });
  return _client;
}

function normalizeEmail(raw) {
  const email = String(raw || '').trim().toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) return null;
  return email;
}

function siteOrigin(req) {
  const proto = (req.headers['x-forwarded-proto'] || 'https').split(',')[0];
  const host = req.headers['x-forwarded-host'] || req.headers.host;
  return `${proto}://${host}`;
}

async function readJson(req) {
  if (req.body && typeof req.body === 'object') return req.body;
  if (typeof req.body === 'string' && req.body) {
    try { return JSON.parse(req.body); } catch { return {}; }
  }
  return await new Promise((resolve) => {
    let data = '';
    req.on('data', (c) => { data += c; if (data.length > 1e5) req.destroy(); });
    req.on('end', () => { try { resolve(data ? JSON.parse(data) : {}); } catch { resolve({}); } });
    req.on('error', () => resolve({}));
  });
}

// Returns { customer, subscription } for the newest active/trialing/past_due subscription of that email, or nulls.
async function findSubscription(email) {
  const s = stripe();
  const customers = await s.customers.list({ email, limit: 10 });
  let best = { customer: null, subscription: null };
  for (const customer of customers.data) {
    const subs = await s.subscriptions.list({ customer: customer.id, status: 'all', limit: 10 });
    for (const sub of subs.data) {
      if (!['active', 'trialing', 'past_due'].includes(sub.status)) continue;
      if (!best.subscription || sub.created > best.subscription.created) best = { customer, subscription: sub };
    }
    if (!best.customer) best.customer = customer; // known customer, no live subscription
  }
  return best;
}

function send(res, status, body) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(body));
}

function fail(res, err) {
  const status = err.statusCode || 500;
  console.error('[gamewatch api]', err && err.message);
  send(res, status, { error: status === 503 ? 'Billing is not configured yet' : (err.message || 'error') });
}

module.exports = { stripe, normalizeEmail, siteOrigin, readJson, findSubscription, send, fail };
