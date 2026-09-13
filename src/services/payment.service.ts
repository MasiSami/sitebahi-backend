import { prisma } from '../lib/db';
import { v4 as uuidv4 } from 'uuid';
import { sendPaymentVerificationNotification, sendPaymentApprovedNotification } from './whatsapp.service';

export interface CreateOrderInput {
  userId: string;
  planId: string;
  planName: string;
  months: number;
  amountPaise: number;
  email?: string;
  name?: string;
}

export async function createOrder(input: CreateOrderInput) {
  const { userId, planId, planName, months, amountPaise, email, name } = input;
  const referenceId = `SB_${userId}_${planId}_${Date.now()}`;

  const order = await prisma.order.create({
    data: {
      id: uuidv4(),
      userId,
      planId,
      planName,
      amountPaise,
      currency: 'INR',
      referenceId,
      status: 'PENDING',
      metadata: { months, email, name },
    },
  });

  return { orderId: order.id, referenceId, amountPaise: order.amountPaise };
}

export async function submitPaymentConfirmation(orderId: string, userId: string) {
  // Check if order exists and belongs to user
  const order = await prisma.order.findFirst({
    where: { id: orderId, userId },
  });
  if (!order) {
    throw new Error('Order not found or unauthorized');
  }

  // Check if already pending verification
  const existing = await prisma.payment.findFirst({
    where: { referenceId: order.referenceId, status: 'PENDING_VERIFICATION' },
  });
  if (existing) {
    return { success: true, message: 'Already pending verification', paymentId: existing.id };
  }

  // Create payment attempt
  const payment = await prisma.payment.create({
    data: {
      id: uuidv4(),
      userId,
      referenceId: order.referenceId,
      amountPaise: order.amountPaise,
      gateway: 'direct_upi',
      status: 'PENDING_VERIFICATION',
      confirmedAt: new Date(),
      idempotencyKey: `confirm_${orderId}_${userId}`,
      metadata: { orderPlan: order.planName, months: order.metadata?.months },
    },
  });

  // Update order status
  await prisma.order.update({
    where: { id: orderId },
    data: { status: 'PAYMENT_RECEIVED' },
  });

  // Log audit
  await prisma.auditLog.create({
    data: {
      userId,
      action: 'payment.confirmed',
      entity: 'payments',
      entityId: payment.id,
      detail: JSON.stringify({ orderId, amountPaise: order.amountPaise }),
    },
  });

  // Get user info for WhatsApp notification
  const user = await prisma.user.findUnique({ where: { id: userId } });

  // Send WhatsApp notification to admin (if configured)
  await sendPaymentVerificationNotification({
    paymentId: payment.id,
    orderId,
    userId,
    userEmail: user?.email || '',
    userName: user?.name || '',
    plan: order.planName,
    amountPaise: order.amountPaise,
    timestamp: new Date().toISOString(),
  });

  return { success: true, paymentId: payment.id };
}

export async function approvePayment(paymentId: string, adminId: string) {
  const payment = await prisma.payment.findUnique({ where: { id: paymentId } });
  if (!payment) throw new Error('Payment not found');
  if (payment.status === 'PAID') return { success: true, message: 'Already paid' };
  if (payment.status !== 'PENDING_VERIFICATION') throw new Error('Invalid payment state');

  // Atomic update
  await prisma.$transaction(async (tx: any) => {
    await tx.payment.update({
      where: { id: paymentId },
      data: { status: 'PAID', verifiedAt: new Date(), approvedBy: adminId },
    });

    // Update order
    await tx.order.updateMany({
      where: { referenceId: payment.referenceId },
      data: { status: 'PAID' },
    });

    // Activate subscription
    const months = (payment.metadata as any)?.months as number || 1;
    await tx.subscription.upsert({
      where: { userId: payment.userId },
      create: {
        userId: payment.userId,
        tier: 'PRO',
        startDate: new Date(),
        endDate: new Date(Date.now() + months * 30 * 24 * 60 * 60 * 1000),
        paymentId,
        isActive: true,
      },
      update: {
        tier: 'PRO',
        startDate: new Date(),
        endDate: new Date(Date.now() + months * 30 * 24 * 60 * 60 * 1000),
        paymentId,
        isActive: true,
        updatedAt: new Date(),
      },
    });

    // Log audit
    await tx.auditLog.create({
      data: {
        userId: adminId,
        action: 'payment.approved',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ paymentId, userId: payment.userId }),
      },
    });
  });

  return { success: true };
}

export async function rejectPayment(paymentId: string, adminId: string, reason?: string) {
  const payment = await prisma.payment.findUnique({ where: { id: paymentId } });
  if (!payment) throw new Error('Payment not found');
  if (payment.status !== 'PENDING_VERIFICATION') throw new Error('Invalid payment state');

  await prisma.$transaction(async (tx: any) => {
    await tx.payment.update({
      where: { id: paymentId },
      data: { status: 'REJECTED', rejectedAt: new Date(), rejectedBy: adminId, rejectionReason: reason },
    });

    await tx.order.updateMany({
      where: { referenceId: payment.referenceId, status: 'PAYMENT_RECEIVED' },
      data: { status: 'PENDING' },
    });

    await tx.auditLog.create({
      data: {
        userId: adminId,
        action: 'payment.rejected',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ reason }),
      },
    });
  });

  return { success: true };
}

export async function keepPending(paymentId: string) {
  // Just update updatedAt, keep PENDING_VERIFICATION
  await prisma.payment.update({
    where: { id: paymentId },
    data: { updatedAt: new Date() },
  });
  return { success: true };
}

export async function getPaymentStatus(paymentId: string) {
  const payment = await prisma.payment.findUnique({
    where: { id: paymentId },
    include: { user: { select: { id: true, email: true, name: true } } },
  });
  if (!payment) return null;
  return { id: payment.id, status: payment.status, amountPaise: payment.amountPaise };
}
