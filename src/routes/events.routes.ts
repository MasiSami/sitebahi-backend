import express from 'express';
import { prisma } from '../lib/db';
import { verifyJwt } from '../lib/jwt';

const router = express.Router();

// Event upload endpoint (replaces Google Sheets)
// The app POSTs events here with HMAC signature in query params
router.post('/', async (req, res) => {
  try {
    const body = req.body;
    const sig = req.query.sig as string;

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
    const event = body as any;
    const kind = event.event;
    const account = event.account;
    const at = event.at;
    const id = event.id;

    // Store in database
    await prisma.auditLog.create({
      data: {
        action: kind,
        entity: 'cloud_event',
        entityId: id,
        detail: JSON.stringify(event),
        userId: account,
      },
    });

    res.json({ ok: true });
  } catch (err: any) {
    console.error('Event upload error:', err);
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Events list (for Master Admin)
router.get('/', async (req, res) => {
  try {
    const key = req.query.key as string;
    const limit = parseInt(req.query.limit as string) || 500;

    if (!key || key !== process.env.OWNER_KEY) {
      return res.status(403).json({ ok: false, error: 'refused' });
    }

    const logs = await prisma.auditLog.findMany({
      orderBy: { createdAt: 'desc' },
      take: limit,
    });

    const events = logs.map((log: any) => ({
      id: log.entityId || log.id,
      event: log.action,
      account: log.userId || '',
      at: log.createdAt.getTime(),
      ...JSON.parse(log.detail || '{}'),
    }));

    res.json(events);
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

export default router;