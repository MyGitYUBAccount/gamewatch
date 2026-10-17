// GET /api/status?email=...  ->  { pro, plan, status, renews, customer }
// Stripe is the database: Pro = that email has an active/trialing/past_due subscription.
'use strict';
const { normalizeEmail, findSubscription, send, fail } = require('./_stripe');

module.exports = async (req, res) => {
  if (req.method !== 'GET') return send(res, 405, { error: 'GET only' });
  try {
    const url = new URL(req.url, 'http://x');
    const email = normalizeEmail(url.searchParams.get('email'));
    if (!email) return send(res, 400, { error: 'Enter a valid email' });
    const { customer, subscription } = await findSubscription(email);
    if (!subscription) return send(res, 200, { pro: false, plan: 'free', customer: !!customer });
    return send(res, 200, {
      pro: true,
      plan: 'pro',
      status: subscription.status,
      renews: subscription.current_period_end ? new Date(subscription.current_period_end * 1000).toISOString() : null,
      cancelAtPeriodEnd: !!subscription.cancel_at_period_end,
      customer: true,
    });
  } catch (err) {
    return fail(res, err);
  }
};
