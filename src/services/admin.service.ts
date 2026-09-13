import { prisma } from '../lib/db';

export async function getDashboardStats() {
  const [totalUsers, totalSites, activeSubscriptions, totalRevenue] = await Promise.all([
    prisma.user.count(),
    prisma.site.count({ where: { deletedAt: null } }),
    prisma.subscription.count({ where: { isActive: true } }),
    prisma.payment.aggregate({ where: { status: 'PAID' }, _sum: { amountPaise: true } }),
  ]);

  const recentUsers = await prisma.user.findMany({
    take: 10,
    orderBy: { createdAt: 'desc' },
    select: { id: true, email: true, name: true, createdAt: true },
  });

  const recentPayments = await prisma.payment.findMany({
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

export async function getAllSites(page = 1, limit = 50) {
  const skip = (page - 1) * limit;
  const [sites, total] = await Promise.all([
    prisma.site.findMany({
      skip,
      take: limit,
      orderBy: { createdAt: 'desc' },
      include: { user: { select: { id: true, email: true, name: true } } },
    }),
    prisma.site.count({ where: { deletedAt: null } }),
  ]);
  return { sites, total, page, totalPages: Math.ceil(total / limit) };
}

export async function getAllPayments(page = 1, limit = 50) {
  const skip = (page - 1) * limit;
  const [payments, total] = await Promise.all([
    prisma.payment.findMany({
      skip,
      take: limit,
      orderBy: { createdAt: 'desc' },
      include: { user: { select: { id: true, email: true, name: true } } },
    }),
    prisma.payment.count(),
  ]);
  return { payments, total, page, totalPages: Math.ceil(total / limit) };
}

export async function getAllAuditLogs(page = 1, limit = 50) {
  const skip = (page - 1) * limit;
  const [logs, total] = await Promise.all([
    prisma.auditLog.findMany({
      skip,
      take: limit,
      orderBy: { createdAt: 'desc' },
      include: { user: { select: { id: true, email: true, name: true } } },
    }),
    prisma.auditLog.count(),
  ]);
  return { logs, total, page, totalPages: Math.ceil(total / limit) };
}

export async function getCouponStats() {
  const [totalCoupons, totalRedemptions, expiredCoupons] = await Promise.all([
    prisma.coupon.count(),
    prisma.couponRedemption.count(),
    prisma.coupon.count({ where: { expiresAt: { lt: new Date() } } }),
  ]);
  return { totalCoupons, totalRedemptions, expiredCoupons };
}