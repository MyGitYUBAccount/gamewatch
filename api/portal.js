// POST /api/portal  { email }  ->  { url }   Stripe Billing Portal (manage / cancel) for that email's customer.
'use strict';
const { stripe, normalizeEmail, siteOrigin, readJson, findSubscription, send, fail } = require('./_stripe');

module.exports = async (req, res) => {
  if (req.method !== 'POST') return send(res, 405, { error: 'POST only' });
  try {
    const body = await readJson(req);
    const email = normalizeEmail(body.email);
    if (!email) return send(res, 400, { error: 'Enter a valid email' });
    const { customer } = await findSubscription(email);
    if (!customer) return send(res, 404, { error: 'No subscription found for that email' });
    const session = await stripe().billingPortal.sessions.create({
      customer: customer.id,
      return_url: siteOrigin(req) + '/app.html',
    });
    return send(res, 200, { url: session.url });
  } catch (err) {
    return fail(res, err);
  }
};
