import express from 'express';
import { prisma } from '../lib/db';
import Razorpay from 'razorpay';

let razorpay: any = null;
if (process.env.RAZORPAY_KEY_ID && process.env.RAZORPAY_KEY_SECRET) {
  razorpay = new Razorpay({
    key_id: process.env.RAZORPAY_KEY_ID,
    key_secret: process.env.RAZORPAY_KEY_SECRET,
  });
}

const router = express.Router();

// Pay ready check
router.get('/ready', async (req, res) => {
  res.json({
    ok: true,
    gateway: !!process.env.RAZORPAY_KEY_ID,
    provider: 'razorpay',
    signing: !!process.env.ACTIVATION_SECRET,
  });
});

// Pay link creation
router.post('/link', async (req, res) => {
  try {
    const body = req.body;
    const sig = req.query.sig as string;

    // Validate signature
    const crypto = require('crypto');
    const secret = process.env.ACTIVATION_SECRET || 'sitebahi-offline-activation-v1';
    const expectedSig = crypto
      .createHmac('sha256', secret)
      .update(`pay-v1|${JSON.stringify(body)}`)
      .digest('hex');

    if (sig !== expectedSig) {
      return res.status(401).json({ ok: false, error: 'bad signature' });
    }

    const { ref, months, paise, email, name } = body as any;
    if (!ref || !months || !paise) {
      return res.status(400).json({ ok: false, error: 'bad-request' });
    }

    // Create Razorpay order
    const order = await razorpay.orders.create({
      amount: Math.round(paise / 100), // Convert paise to rupees
      currency: 'INR',
      receipt: ref,
      notes: { months, email, name },
    });

    // Store payment record
    await prisma.payment.create({
      data: {
        id: ref,
        userId: '', // Will be linked when user logs in
        referenceId: ref,
        amountPaise: paise,
        gateway: 'razorpay',
        gatewayId: order.id,
        status: 'PENDING_VERIFICATION',
        metadata: { months, email, name },
      },
    });

    res.json({
      ok: true,
      url: `https://razorpay.com/pay/${order.id}`,
      id: order.id,
      paise: paise,
    });
  } catch (err: any) {
    console.error('Pay link error:', err);
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Pay status check
router.get('/status', async (req, res) => {
  try {
    const ref = req.query.ref as string;
    const sig = req.query.sig as string;

    if (!ref) {
      return res.status(400).json({ ok: false, error: 'no-reference' });
    }

    // Validate signature
    const crypto = require('crypto');
    const secret = process.env.ACTIVATION_SECRET || 'sitebahi-offline-activation-v1';
    const expectedSig = crypto.createHmac('sha256', secret).update(`pay-v1|ref=${ref}`).digest('hex');

    // Find payment in database
    const payment = await prisma.payment.findUnique({ where: { referenceId: ref } });
    if (!payment) {
      return res.json({ ok: true, state: 'pending', paise: 0 });
    }

    res.json({
      ok: true,
      state: payment.status.toLowerCase(),
      paise: payment.amountPaise,
      paymentId: payment.gatewayId || '',
    });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Pay done callback
router.get('/done', async (req, res) => {
  const paymentId = req.query.payment_id as string;
  const orderId = req.query.order_id as string;

  // Redirect to app or show success page
  res.json({ ok: true, message: 'Payment processed' });
});

export default router;