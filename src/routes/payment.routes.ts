import express from 'express';
import { authenticate } from '../middleware/auth.middleware';
import {
  createOrder,
  submitPaymentConfirmation,
  approvePayment,
  rejectPayment,
  keepPending,
  getPaymentStatus,
} from '../services/payment.service';
import { prisma } from '../lib/db';

const router = express.Router();

// Server-authoritative plan pricing. These values must match the Flutter app's
// AppConfig.proPlans exactly so the client and server can never disagree.
const PRO_PLANS: Record<number, { originalPaise: number; salePaise: number }> = {
  1: { originalPaise: 499900, salePaise: 399900 },
  3: { originalPaise: 1499700, salePaise: 1199700 },
  6: { originalPaise: 2999400, salePaise: 2399400 },
  12: { originalPaise: 5998800, salePaise: 4679100 },
};

function getPlanSalePaise(months: number): number | null {
  const plan = PRO_PLANS[months];
  if (!plan) return null;
  return plan.salePaise;
}

// Create order (before payment)
router.post('/orders', authenticate, async (req, res) => {
  try {
    const userId = req.user!.userId;
    const { planId, months, requestId } = req.body;

    if (planId !== 'pro' || !Number.isInteger(months) || !requestId || !/^[A-Za-z0-9_-]{8,80}$/.test(requestId)) {
      return res.status(400).json({ ok: false, error: 'Missing required fields' });
    }

    // The price is server-owned. Do not read any amount supplied by a client.
    const amountPaise = getPlanSalePaise(months);
    if (!amountPaise) return res.status(400).json({ ok: false, error: 'Invalid plan duration' });

    const result = await createOrder({
      userId,
      planId,
      planName: 'SITEBAHI Pro',
      months,
      amountPaise,
      requestId,
      email: req.user?.email,
      name: req.user?.name,
    });

    res.json({ ok: true, ...result });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Submit payment confirmation ("I COMPLETED THE PAYMENT")
router.post('/orders/:id/confirm', authenticate, async (req, res) => {
  try {
    const userId = req.user!.userId;
    const { id } = req.params;

    const result = await submitPaymentConfirmation(id, userId);
    res.json(result);
  } catch (err: any) {
    res.status(400).json({ ok: false, error: err.message });
  }
});

// Get payment status
router.get('/orders/:id/status', authenticate, async (req, res) => {
  try {
    const userId = req.user!.userId;
    const payment = await getPaymentStatus(req.params.id);
    if (payment && (await prisma.payment.findUnique({ where: { id: payment.id }, select: { userId: true } }))?.userId !== userId) {
      return res.status(403).json({ ok: false, error: 'Unauthorized' });
    }
    if (!payment) return res.json({ ok: true, status: 'NOT_FOUND' });
    res.json({ ok: true, status: payment.status });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// ADMIN ONLY - Approve payment
router.post('/admin/payments/:id/approve', authenticate, async (req, res) => {
  try {
    // Check if user is admin (owner)
    const user = await prisma.user.findUnique({
      where: { id: req.user!.userId },
    });

    if (!user?.isAdmin) {
      return res.status(403).json({ ok: false, error: 'Admin access required' });
    }

    const { id } = req.params;
    const result = await approvePayment(id, req.user!.userId);
    res.json(result);
  } catch (err: any) {
    res.status(400).json({ ok: false, error: err.message });
  }
});

// ADMIN ONLY - Reject payment
router.post('/admin/payments/:id/reject', authenticate, async (req, res) => {
  try {
    const user = await prisma.user.findUnique({
      where: { id: req.user!.userId },
    });
    if (!user?.isAdmin) {
      return res.status(403).json({ ok: false, error: 'Admin access required' });
    }

    const { id } = req.params;
    const { reason } = req.body;
    const result = await rejectPayment(id, req.user!.userId, reason);
    res.json(result);
  } catch (err: any) {
    res.status(400).json({ ok: false, error: err.message });
  }
});

// ADMIN ONLY - Keep pending
router.post('/admin/payments/:id/keep-pending', authenticate, async (req, res) => {
  try {
    const user = await prisma.user.findUnique({
      where: { id: req.user!.userId },
    });
    if (!user?.isAdmin) {
      return res.status(403).json({ ok: false, error: 'Admin access required' });
    }

    const { id } = req.params;
    const result = await keepPending(id);
    res.json(result);
  } catch (err: any) {
    res.status(400).json({ ok: false, error: err.message });
  }
});

// ADMIN - List pending payments
router.get('/admin/payments/pending', authenticate, async (req, res) => {
  try {
    const user = await prisma.user.findUnique({
      where: { id: req.user!.userId },
    });
    if (!user?.isAdmin) {
      return res.status(403).json({ ok: false, error: 'Admin access required' });
    }

    const payments = await prisma.payment.findMany({
      where: { status: 'PENDING_VERIFICATION' },
      include: { user: { select: { id: true, email: true, name: true } } },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });

    res.json({ ok: true, payments });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

export default router;
