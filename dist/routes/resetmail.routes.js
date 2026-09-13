"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const db_1 = require("../lib/db");
const resend_1 = require("resend");
const resend = new resend_1.Resend(process.env.RESEND_API_KEY || '');
const router = express_1.default.Router();
// Rate limiting storage (in-memory, use Redis in production)
const rateLimit = new Map();
const DAILY_LIMIT = 5;
const WINDOW_MINUTES = 30;
router.post('/', async (req, res) => {
    try {
        const body = req.body;
        const sig = req.query.sig;
        // Validate signature
        const crypto = require('crypto');
        const secret = process.env.ACTIVATION_SECRET || 'sitebahi-offline-activation-v1';
        const expectedSig = crypto
            .createHmac('sha256', secret)
            .update(`resetmail-v1|${JSON.stringify(body)}`)
            .digest('hex');
        if (sig !== expectedSig) {
            return res.status(401).json({ ok: false, error: 'bad signature' });
        }
        const { email, code } = body;
        if (!email || !code) {
            return res.status(400).json({ ok: false, error: 'bad-email' });
        }
        // Check rate limit
        const now = Date.now();
        const limiter = rateLimit.get(email) || { count: 0, resetAt: now };
        if (limiter.count >= DAILY_LIMIT && now < limiter.resetAt) {
            const retryMinutes = Math.ceil((limiter.resetAt - now) / 60000);
            return res.status(429).json({ ok: false, error: 'too-many', retryMinutes });
        }
        // Send email
        try {
            await resend.emails.send({
                from: process.env.EMAIL_FROM || 'SITEBAHI <no-reply@sitebahi.app>',
                to: [email],
                subject: 'SITEBAHI Password Reset Code',
                html: `
          <div style="font-family: system-ui, sans-serif; max-width: 480px; margin: 0 auto;">
            <h2 style="color: #2563eb;">SITEBAHI Password Reset</h2>
            <p>Your verification code is:</p>
            <h1 style="font-size: 42px; letter-spacing: 12px; color: #1e293b; margin: 24px 0;">${code}</h1>
            <p style="color: #64748b;">This code expires in 10 minutes.</p>
            <p style="color: #64748b; font-size: 14px;">If you didn't request this, ignore this email.</p>
          </div>
        `,
            });
            // Update rate limit
            limiter.count += 1;
            limiter.resetAt = now + WINDOW_MINUTES * 60 * 1000;
            rateLimit.set(email, limiter);
            // Log the event
            await db_1.prisma.auditLog.create({
                data: { action: 'reset_email_sent', entity: 'auth', detail: `Email sent to ${email}` },
            });
            res.json({ ok: true });
        }
        catch (emailErr) {
            console.error('Email send failed:', emailErr.message);
            res.status(500).json({ ok: false, error: 'send-failed' });
        }
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
exports.default = router;
