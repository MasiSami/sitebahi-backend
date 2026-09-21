import { prisma } from '../lib/db';
import { v4 as uuidv4 } from 'uuid';
import { sendPaymentVerificationNotification } from './telegram.service';

export interface CreateOrderInput {
  userId: string;
  planId: string;
  planName: string;
  months: number;
  amountPaise: number;
  requestId: string;
  email?: string;
  name?: string;
}

export async function createOrder(input: CreateOrderInput) {
  const { userId, planId, planName, months, amountPaise, requestId, email, name } = input;
  // The client keeps this random request id through retries. A deterministic
  // reference makes order creation safely idempotent without trusting a price.
  const referenceId = `SB_${userId}_${planId}_${requestId}`;

  const existing = await prisma.order.findUnique({ where: { referenceId } });
  if (existing) {
    if (existing.userId !== userId) throw new Error('Order reference is not available');
    return { orderId: existing.id, referenceId, amountPaise: existing.amountPaise };
  }

  let order;
  try {
    order = await prisma.order.create({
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
  } catch (error: any) {
    // A concurrent retry can win the unique-reference race. Return its order.
    if (error?.code !== 'P2002') throw error;
    const concurrent = await prisma.order.findUnique({ where: { referenceId } });
    if (!concurrent || concurrent.userId !== userId) throw error;
    return { orderId: concurrent.id, referenceId, amountPaise: concurrent.amountPaise };
  }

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

  // One payment row is allowed for one order reference, across every retry.
  const existing = await prisma.payment.findUnique({ where: { referenceId: order.referenceId } });
  if (existing) {
    return {
      success: true,
      message: existing.status === 'PENDING_VERIFICATION' ? 'Already pending verification' : 'Payment already submitted',
      paymentId: existing.id,
    };
  }

  let payment;
  try {
    payment = await prisma.payment.create({
      data: {
        id: uuidv4(),
        userId,
        referenceId: order.referenceId,
        amountPaise: order.amountPaise,
        gateway: 'direct_upi',
        status: 'PENDING_VERIFICATION',
        confirmedAt: new Date(),
        idempotencyKey: `confirm_${orderId}_${userId}`,
        orderId: order.id,
        metadata: { orderPlan: order.planName, months: (order.metadata as any)?.months },
      },
    });
  } catch (error: any) {
    if (error?.code !== 'P2002') throw error;
    const concurrent = await prisma.payment.findUnique({ where: { referenceId: order.referenceId } });
    if (!concurrent) throw error;
    return { success: true, message: 'Already submitted', paymentId: concurrent.id };
  }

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

  // Get user info for payment notification
  const user = await prisma.user.findUnique({ where: { id: userId } });

  // Send Telegram notification to admin (if configured)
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
  if (payment.status === 'PAID') return { success: true, changed: false, message: 'Already paid' };
  if (payment.status !== 'PENDING_VERIFICATION') throw new Error('Invalid payment state');

  // Atomic update
  const changed = await prisma.$transaction(async (tx: any) => {
    const changed = await tx.payment.updateMany({
      where: { id: paymentId, status: 'PENDING_VERIFICATION' },
      data: { status: 'PAID', verifiedAt: new Date(), approvedBy: adminId },
    });
    if (changed.count !== 1) return false;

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
    return true;
  });

  return { success: true, changed };
}

export async function rejectPayment(paymentId: string, adminId: string, reason?: string) {
  const payment = await prisma.payment.findUnique({ where: { id: paymentId } });
  if (!payment) throw new Error('Payment not found');
  if (payment.status === 'REJECTED') return { success: true, changed: false, message: 'Already rejected' };
  if (payment.status !== 'PENDING_VERIFICATION') throw new Error('Invalid payment state');

  const changed = await prisma.$transaction(async (tx: any) => {
    const changed = await tx.payment.updateMany({
      where: { id: paymentId, status: 'PENDING_VERIFICATION' },
      data: { status: 'REJECTED', rejectedAt: new Date(), rejectedBy: adminId, rejectionReason: reason },
    });
    if (changed.count !== 1) return false;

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
    return true;
  });

  return { success: true, changed };
}

export async function keepPending(paymentId: string) {
  // Just update updatedAt, keep PENDING_VERIFICATION
  const result = await prisma.payment.updateMany({
    where: { id: paymentId, status: 'PENDING_VERIFICATION' },
    data: { updatedAt: new Date() },
  });
  if (result.count !== 1) throw new Error('Payment is not pending');
  return { success: true, changed: true };
}

export async function getPaymentStatus(paymentId: string) {
  const payment = await prisma.payment.findUnique({
    where: { id: paymentId },
    include: { user: { select: { id: true, email: true, name: true } } },
  });
  if (!payment) return null;
  return { id: payment.id, status: payment.status, amountPaise: payment.amountPaise };
}
