"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const payment_service_1 = require("../services/payment.service");
const auth_middleware_1 = require("../middleware/auth.middleware");
const router = express_1.default.Router();
// Create Razorpay order
router.post('/orders', auth_middleware_1.authenticate, async (req, res) => {
    try {
        const { referenceId, amountPaise, months, coupon, email, name } = req.body;
        const result = await (0, payment_service_1.createRazorpayOrder)({
            userId: req.user.userId,
            referenceId,
            amountPaise,
            months,
            coupon,
            email,
            name,
        });
        res.json({ ok: true, ...result });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Verify payment (client calls after payment)
router.post('/verify', auth_middleware_1.authenticate, async (req, res) => {
    try {
        const { paymentId, razorpayOrderId, razorpaySignature } = req.body;
        const isValid = await (0, payment_service_1.verifyPaymentSignature)(razorpayOrderId, razorpaySignature);
        if (!isValid)
            return res.status(400).json({ ok: false, error: 'Invalid signature' });
        await (0, payment_service_1.handlePaymentSuccess)(paymentId, razorpayOrderId);
        res.json({ ok: true });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Webhook endpoint (called by Razorpay)
router.post('/webhook', express_1.default.raw({ type: 'application/json' }), async (req, res) => {
    try {
        const signature = req.headers['x-razorpay-signature'];
        await (0, payment_service_1.handlePaymentWebhook)(JSON.parse(req.body), signature);
        res.json({ ok: true });
    }
    catch (err) {
        res.status(400).json({ ok: false, error: err.message });
    }
});
// Get payment status
router.get('/:id/status', auth_middleware_1.authenticate, async (req, res) => {
    try {
        const status = await (0, payment_service_1.getPaymentStatus)(req.params.id, req.user.userId);
        if (!status)
            return res.status(404).json({ ok: false, error: 'Payment not found' });
        res.json({ ok: true, ...status });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
exports.default = router;
