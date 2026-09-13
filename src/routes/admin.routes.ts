import express from 'express';
import { getDashboardStats, getAllSites, getAllPayments, getAllAuditLogs, getCouponStats } from '../services/admin.service';
import { approvePayment, rejectPayment, keepPending } from '../services/payment.service';
import { authenticate } from '../middleware/auth.middleware';
import { prisma } from '../lib/db';

const router = express.Router();

// All routes require authentication
router.use(authenticate);

// Helper to check admin
async function ensureAdmin(req: any, res: any, next: any) {
  const user = await prisma.user.findUnique({ where: { id: req.user.userId } });
  if (!user?.isAdmin) return res.status(403).json({ ok: false, error: 'Admin access required' });
  next();
}

router.use(ensureAdmin);

// Dashboard stats
router.get('/stats', async (req, res) => {
  try {
    const stats = await getDashboardStats();
    res.json({ ok: true, ...stats });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Users list
router.get('/users', async (req, res) => {
  try {
    const page = parseInt(req.query.page as string) || 1;
    const limit = parseInt(req.query.limit as string) || 50;
    const result = await getAllUsers(page, limit);
    res.json({ ok: true, ...result });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

async function getAllUsers(page: number, limit: number) {
  const { prisma } = require('../lib/db');
  const skip = (page - 1) * limit;
  const [users, total] = await Promise.all([
    prisma.user.findMany({ skip, take: limit, orderBy: { createdAt: 'desc' } }),
    prisma.user.count(),
  ]);
  return { users, total, page, totalPages: Math.ceil(total / limit) };
}

// Sites list
router.get('/sites', async (req, res) => {
  try {
    const page = parseInt(req.query.page as string) || 1;
    const limit = parseInt(req.query.limit as string) || 50;
    const result = await getAllSites(page, limit);
    res.json({ ok: true, ...result });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Payments list
router.get('/payments', async (req, res) => {
  try {
    const page = parseInt(req.query.page as string) || 1;
    const limit = parseInt(req.query.limit as string) || 50;
    const result = await getAllPayments(page, limit);
    res.json({ ok: true, ...result });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Audit logs
router.get('/audit-logs', async (req, res) => {
  try {
    const page = parseInt(req.query.page as string) || 1;
    const limit = parseInt(req.query.limit as string) || 50;
    const result = await getAllAuditLogs(page, limit);
    res.json({ ok: true, ...result });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Coupon stats
router.get('/coupons/stats', async (req, res) => {
  try {
    const stats = await getCouponStats();
    res.json({ ok: true, ...stats });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

export default router;