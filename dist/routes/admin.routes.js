"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const admin_service_1 = require("../services/admin.service");
const auth_middleware_1 = require("../middleware/auth.middleware");
const router = express_1.default.Router();
// All routes require authentication
router.use(auth_middleware_1.authenticate);
// Dashboard stats
router.get('/stats', async (req, res) => {
    try {
        const stats = await (0, admin_service_1.getDashboardStats)();
        res.json({ ok: true, ...stats });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Users list
router.get('/users', async (req, res) => {
    try {
        const page = parseInt(req.query.page) || 1;
        const limit = parseInt(req.query.limit) || 50;
        const result = await getAllUsers(page, limit);
        res.json({ ok: true, ...result });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
async function getAllUsers(page, limit) {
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
        const page = parseInt(req.query.page) || 1;
        const limit = parseInt(req.query.limit) || 50;
        const result = await (0, admin_service_1.getAllSites)(page, limit);
        res.json({ ok: true, ...result });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Payments list
router.get('/payments', async (req, res) => {
    try {
        const page = parseInt(req.query.page) || 1;
        const limit = parseInt(req.query.limit) || 50;
        const result = await (0, admin_service_1.getAllPayments)(page, limit);
        res.json({ ok: true, ...result });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Audit logs
router.get('/audit-logs', async (req, res) => {
    try {
        const page = parseInt(req.query.page) || 1;
        const limit = parseInt(req.query.limit) || 50;
        const result = await (0, admin_service_1.getAllAuditLogs)(page, limit);
        res.json({ ok: true, ...result });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Coupon stats
router.get('/coupons/stats', async (req, res) => {
    try {
        const stats = await (0, admin_service_1.getCouponStats)();
        res.json({ ok: true, ...stats });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
exports.default = router;
