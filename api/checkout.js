// POST /api/checkout  { email }  ->  { url }   Stripe Checkout for GameWatch Pro (subscription, 7-day trial).
'use strict';
const { stripe, normalizeEmail, siteOrigin, readJson, findSubscription, send, fail } = require('./_stripe');

module.exports = async (req, res) => {
  if (req.method !== 'POST') return send(res, 405, { error: 'POST only' });
  try {
    const body = await readJson(req);
    const email = normalizeEmail(body.email);
    if (!email) return send(res, 400, { error: 'Enter a valid email' });
    const price = process.env.STRIPE_PRICE_ID;
    if (!price) return send(res, 503, { error: 'Billing is not configured yet' });

    const { customer, subscription } = await findSubscription(email);
    if (subscription) return send(res, 200, { alreadyPro: true, url: siteOrigin(req) + '/app.html?pro=1' });

    const origin = siteOrigin(req);
    const session = await stripe().checkout.sessions.create({
      mode: 'subscription',
      line_items: [{ price, quantity: 1 }],
      ...(customer ? { customer: customer.id } : { customer_email: email }),
      subscription_data: { trial_period_days: 7, metadata: { app: 'gamewatch', email } },
      allow_promotion_codes: true,
      success_url: origin + '/app.html?checkout=success&email=' + encodeURIComponent(email),
      cancel_url: origin + '/app.html?checkout=cancel',
      metadata: { app: 'gamewatch', email },
    });
    return send(res, 200, { url: session.url });
  } catch (err) {
    return fail(res, err);
  }
};
