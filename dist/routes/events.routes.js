"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const db_1 = require("../lib/db");
const router = express_1.default.Router();
// Event upload endpoint (replaces Google Sheets)
// The app POSTs events here with HMAC signature in query params
router.post('/', async (req, res) => {
    try {
        const body = req.body;
        const sig = req.query.sig;
        // Validate signature (same as current backend)
        const crypto = require('crypto');
        const secret = process.env.ACTIVATION_SECRET || 'sitebahi-offline-activation-v1';
        const expectedSig = crypto
            .createHmac('sha256', secret)
            .update(`event-v1|${JSON.stringify(body)}`)
            .digest('hex');
        if (sig !== expectedSig) {
            return res.status(401).json({ ok: false, error: 'bad signature' });
        }
        // Parse the event
        const event = body;
        const kind = event.event;
        const account = event.account;
        const at = event.at;
        const id = event.id;
        // Store in database
        await db_1.prisma.auditLog.create({
            data: {
                action: kind,
                entity: 'cloud_event',
                entityId: id,
                detail: JSON.stringify(event),
                userId: account,
            },
        });
        res.json({ ok: true });
    }
    catch (err) {
        console.error('Event upload error:', err);
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Events list (for Master Admin)
router.get('/', async (req, res) => {
    try {
        const key = req.query.key;
        const limit = parseInt(req.query.limit) || 500;
        if (!key || key !== process.env.OWNER_KEY) {
            return res.status(403).json({ ok: false, error: 'refused' });
        }
        const logs = await db_1.prisma.auditLog.findMany({
            orderBy: { createdAt: 'desc' },
            take: limit,
        });
        const events = logs.map((log) => ({
            id: log.entityId || log.id,
            event: log.action,
            account: log.userId || '',
            at: log.createdAt.getTime(),
            ...JSON.parse(log.detail || '{}'),
        }));
        res.json(events);
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
exports.default = router;
