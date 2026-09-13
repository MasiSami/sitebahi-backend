import express from 'express';
import { authenticate, optionalAuth } from '../middleware/auth.middleware';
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

// Create order (before payment)
router.post('/orders', authenticate, async (req, res) => {
  try {
    const userId = req.user!.userId;
    const { planId, planName, months, amountPaise } = req.body;

    if (!planId || !planName || !amountPaise) {
      return res.status(400).json({ ok: false, error: 'Missing required fields' });
    }

    // Verify price matches configured plan
    const plan = await prisma.subscription.findFirst({
      where: { tier: 'PRO' },
    });
    // For now, just use provided amount but validate it's positive
    if (amountPaise <= 0) {
      return res.status(400).json({ ok: false, error: 'Invalid amount' });
    }

    const result = await createOrder({
      userId,
      planId,
      planName,
      months: months || 1,
      amountPaise,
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
    const payment = await prisma.payment.findFirst({
      where: { userId, referenceId: req.params.id },
    });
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