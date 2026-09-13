"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.createRazorpayOrder = createRazorpayOrder;
exports.verifyPaymentSignature = verifyPaymentSignature;
exports.handlePaymentSuccess = handlePaymentSuccess;
exports.handlePaymentWebhook = handlePaymentWebhook;
exports.getPaymentStatus = getPaymentStatus;
const razorpay_1 = __importDefault(require("razorpay"));
const db_1 = require("../lib/db");
const uuid_1 = require("uuid");
const razorpay = new razorpay_1.default({
    key_id: process.env.RAZORPAY_KEY_ID,
    key_secret: process.env.RAZORPAY_KEY_SECRET,
});
async function createRazorpayOrder(input) {
    const { userId, referenceId, amountPaise, months, coupon, email, name } = input;
    // Calculate final price
    const basePrice = months * 399900; // ₹3,999 per month
    let finalPrice = basePrice;
    let couponApplied = false;
    if (coupon) {
        const couponRecord = await db_1.prisma.coupon.findUnique({ where: { code: coupon } });
        if (couponRecord && couponRecord.expiresAt > new Date()) {
            finalPrice = Math.max(0, basePrice - (basePrice * couponRecord.percent / 100));
            couponApplied = true;
        }
    }
    // Create Razorpay order
    const order = await razorpay.orders.create({
        amount: Math.round(finalPrice / 100), // convert paise to rupees
        currency: 'INR',
        receipt: referenceId,
        notes: { userId: userId || '', email: email || '', name: name || '', coupon: couponApplied && coupon ? coupon : '' },
    });
    // Create payment record
    const payment = await db_1.prisma.payment.create({
        data: {
            id: (0, uuid_1.v4)(),
            userId,
            referenceId,
            amountPaise: finalPrice,
            gateway: 'razorpay',
            gatewayId: order.id,
            status: 'PENDING',
            metadata: { couponApplied, months, email, name },
        },
    });
    return {
        orderId: order.id,
        amount: order.amount,
        currency: order.currency,
        receipt: order.receipt,
        paymentId: payment.id,
    };
}
async function verifyPaymentSignature(orderId, signature) {
    const crypto = require('crypto');
    const generated = crypto
        .createHmac('sha256', process.env.RAZORPAY_KEY_SECRET)
        .update(`${orderId}|${process.env.RAZORPAY_KEY_SECRET}`)
        .digest('hex');
    return generated === signature;
}
async function handlePaymentSuccess(paymentId, gatewayPaymentId) {
    await db_1.prisma.payment.update({
        where: { id: paymentId },
        data: { status: 'PAID', gatewayId: gatewayPaymentId },
    });
    // Activate Pro subscription
    const payment = await db_1.prisma.payment.findUnique({ where: { id: paymentId } });
    if (payment?.metadata) {
        const months = payment.metadata.months || 1;
        await db_1.prisma.subscription.create({
            data: {
                userId: payment.userId,
                tier: 'PRO',
                startDate: new Date(),
                endDate: new Date(Date.now() + months * 30 * 24 * 60 * 60 * 1000),
                paymentId,
            },
        });
    }
    // Log audit
    await db_1.prisma.auditLog.create({
        data: { userId: payment.userId, action: 'payment.success', entity: 'payment', entityId: paymentId },
    });
}
async function handlePaymentWebhook(body, signature) {
    // Verify signature
    const crypto = require('crypto');
    const expected = crypto
        .createHmac('sha256', process.env.RAZORPAY_WEBHOOK_SECRET)
        .update(JSON.stringify(body))
        .digest('hex');
    if (signature !== expected) {
        throw new Error('Invalid webhook signature');
    }
    const event = body.event;
    const payload = body.payload;
    if (event === 'payment.captured') {
        const paymentId = payload.payment.entity.id;
        const razorpayPaymentId = payload.payment.entity.id;
        await handlePaymentSuccess(paymentId, razorpayPaymentId);
    }
}
async function getPaymentStatus(paymentId, userId) {
    const payment = await db_1.prisma.payment.findUnique({
        where: { id: paymentId, userId },
    });
    if (!payment)
        return null;
    return { id: payment.id, status: payment.status, amountPaise: payment.amountPaise };
}
