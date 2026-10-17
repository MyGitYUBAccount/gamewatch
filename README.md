# GameWatch v2

Parental game monitor. Parents enter a child's **Roblox username**; GameWatch polls the public Roblox presence API and
notifies the parent when the child comes online, starts a game, or goes offline. Nothing is installed on the child's device.

**v2 = Stripe is the database.** No accounts, no passwords, no DB. The email a parent pays with *is* the account:
`/api/status` asks Stripe whether that email has a live subscription. Profiles and the activity log live in the parent's
own browser (localStorage).

| Plan | Profiles | Polling | Price |
|------|----------|---------|-------|
| Free | 2        | 30 s    | $0    |
| Pro  | unlimited| 10 s    | $4.99/mo, 7-day trial |

## Layout

```
index.html        landing page
app.html          dashboard (email -> plan check -> monitoring)
api/_stripe.js    shared Stripe helper (not a route)
api/checkout.js   POST {email}        -> Stripe Checkout URL (subscription, 7-day trial)
api/status.js     GET  ?email=        -> { pro, status, renews }
api/portal.js     POST {email}        -> Stripe Billing Portal URL (manage / cancel)
api/presence.js   POST {usernames|userIds} -> Roblox presence (server-side proxy; browsers cannot call Roblox directly - no CORS)
vercel.json, package.json
```

## Deploy on Vercel (one time)

1. Vercel -> **Add New Project** -> Import `MyGitYUBAccount/gamewatch` (framework preset: **Other**, no build command, output directory: leave empty).
2. **Environment Variables** (Production + Preview):
   - `STRIPE_SECRET_KEY` = your Stripe secret key (`sk_live_...`; use `sk_test_...` first to try it)
   - `STRIPE_PRICE_ID` = the Price ID of GameWatch Pro, $4.99/month (`price_...` - Stripe Dashboard -> Product catalog -> GameWatch Pro -> the price row)
3. Deploy. Then open `https://<your-project>.vercel.app/app.html`, enter an email, click PRO -> you should land on Stripe Checkout.
4. Optional: Stripe Dashboard -> Settings -> Customer portal -> enable the portal (needed for *Manage billing*).
5. Optional: add the domain `gamewatchapp.com` under Project -> Domains.

Until the two variables are set, `/api/checkout` answers 503 and the app falls back to the original Stripe Payment Link,
so the site works on day one and upgrades still get paid - they just do not unlock Pro in the app until Checkout is wired
(a Payment Link does not tie the payment to the email the app knows).

## Local check

```
npm install
npx vercel dev          # or: node -e "require('./api/presence.js')" to syntax-check
```

`api/presence.js` needs no keys. `api/checkout.js`, `status.js`, `portal.js` need the two env vars above.

## Roadmap (not promised on the site)
Fortnite / Minecraft / Apex / Valorant presence (no public presence APIs today), SMS alerts, weekly reports, bedtime alerts.
