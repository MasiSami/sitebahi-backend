"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.getDashboardStats = getDashboardStats;
exports.getAllSites = getAllSites;
exports.getAllPayments = getAllPayments;
exports.getAllAuditLogs = getAllAuditLogs;
exports.getCouponStats = getCouponStats;
const db_1 = require("../lib/db");
async function getDashboardStats() {
    const [totalUsers, totalSites, activeSubscriptions, totalRevenue] = await Promise.all([
        db_1.prisma.user.count(),
        db_1.prisma.site.count({ where: { deletedAt: null } }),
        db_1.prisma.subscription.count({ where: { isActive: true } }),
        db_1.prisma.payment.aggregate({ where: { status: 'PAID' }, _sum: { amountPaise: true } }),
    ]);
    const recentUsers = await db_1.prisma.user.findMany({
        take: 10,
        orderBy: { createdAt: 'desc' },
        select: { id: true, email: true, name: true, createdAt: true },
    });
    const recentPayments = await db_1.prisma.payment.findMany({
        take: 10,
        orderBy: { createdAt: 'desc' },
        select: { id: true, userId: true, amountPaise: true, status: true, createdAt: true },
    });
    return {
        totalUsers,
        totalSites,
        activeSubscriptions,
        totalRevenue: totalRevenue._sum.amountPaise || 0,
        recentUsers,
        recentPayments,
    };
}
async function getAllSites(page = 1, limit = 50) {
    const skip = (page - 1) * limit;
    const [sites, total] = await Promise.all([
        db_1.prisma.site.findMany({
            skip,
            take: limit,
            orderBy: { createdAt: 'desc' },
            include: { user: { select: { id: true, email: true, name: true } } },
        }),
        db_1.prisma.site.count({ where: { deletedAt: null } }),
    ]);
    return { sites, total, page, totalPages: Math.ceil(total / limit) };
}
async function getAllPayments(page = 1, limit = 50) {
    const skip = (page - 1) * limit;
    const [payments, total] = await Promise.all([
        db_1.prisma.payment.findMany({
            skip,
            take: limit,
            orderBy: { createdAt: 'desc' },
            include: { user: { select: { id: true, email: true, name: true } } },
        }),
        db_1.prisma.payment.count(),
    ]);
    return { payments, total, page, totalPages: Math.ceil(total / limit) };
}
async function getAllAuditLogs(page = 1, limit = 50) {
    const skip = (page - 1) * limit;
    const [logs, total] = await Promise.all([
        db_1.prisma.auditLog.findMany({
            skip,
            take: limit,
            orderBy: { createdAt: 'desc' },
            include: { user: { select: { id: true, email: true, name: true } } },
        }),
        db_1.prisma.auditLog.count(),
    ]);
    return { logs, total, page, totalPages: Math.ceil(total / limit) };
}
async function getCouponStats() {
    const [totalCoupons, totalRedemptions, expiredCoupons] = await Promise.all([
        db_1.prisma.coupon.count(),
        db_1.prisma.couponRedemption.count(),
        db_1.prisma.coupon.count({ where: { expiresAt: { lt: new Date() } } }),
    ]);
    return { totalCoupons, totalRedemptions, expiredCoupons };
}
