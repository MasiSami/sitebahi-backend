import express from 'express';
import { prisma } from '../lib/db';
import { approvePayment, rejectPayment } from '../services/payment.service';

const router = express.Router();

// Meta WhatsApp webhook verify token
const VERIFY_TOKEN = process.env.WHATSAPP_VERIFY_TOKEN || 'sitebahi-whatsapp-verify-2024';

// Admin phone number for routing replies
const ADMIN_PHONE = process.env.WHATSAPP_ADMIN_PHONE || '9327198035';

/**
 * GET /api/whatsapp/webhook - Handle Meta webhook verification
 * Called by Meta when you first set up the webhook URL
 */
router.get('/webhook', (req: express.Request, res: express.Response) => {
  const mode = req.query['hub.mode'];
  const token = req.query['hub.verify_token'];
  const challenge = req.query['hub.challenge'];

  if (mode === 'subscribe' && token === VERIFY_TOKEN) {
    console.log('WhatsApp webhook verified successfully');
    res.status(200).send(challenge as string);
  } else {
    console.warn('WhatsApp webhook verification failed', { mode, token, expected: VERIFY_TOKEN });
    res.status(403).json({ error: 'Verification failed' });
  }
});

/**
 * POST /api/whatsapp/webhook - Handle incoming WhatsApp messages
 * Meta posts message events here when admin replies
 */
router.post('/webhook', express.json(), async (req: express.Request, res: express.Response) => {
  try {
    const body = req.body;

    // Handle webhook verification (Meta sends this first)
    if (body.object === 'whatsapp_business_account') {
      if (body.entry?.[0]?.changes?.[0]?.value?.metadata?.phone_number_id) {
        console.log('WhatsApp webhook callback received');
        return res.status(200).send('OK');
      }
    }

    // Process incoming messages
    const entry = body.entry?.[0];
    const change = entry?.changes?.[0];
    if (!change?.value?.messages?.[0]) {
      return res.status(200).send('OK');
    }

    const message = change.value.messages[0];
    const senderPhone = message.from;
    const messageType = message.type;

    // Handle text messages (APPROVE/REJECT commands)
    if (messageType === 'text') {
      const text = message.text?.body?.toLowerCase().trim() || '';
      console.log(`[WhatsApp] Received from ${senderPhone}: "${text}"`);

      // Parse command: "APPROVE <paymentId>" or "REJECT <paymentId> <reason>"
      if (text.startsWith('approve')) {
        const paymentId = text.replace('approve', '').trim();
        if (paymentId) {
          await handleApprove(senderPhone, paymentId);
        }
      } else if (text.startsWith('reject')) {
        const parts = text.replace('reject', '').trim().split(' ');
        const paymentId = parts[0];
        const reason = parts.slice(1).join(' ') || 'No reason provided';
        if (paymentId) {
          await handleReject(senderPhone, paymentId, reason);
        }
      } else if (text === 'pending' || text === 'keep pending') {
        // For future: could add keep-pending logic
        console.log('[WhatsApp] Keep pending command received');
      }
    }

    res.status(200).send('OK');
  } catch (err: any) {
    console.error('[WhatsApp Webhook Error]:', err.message);
    res.status(500).json({ error: err.message });
  }
});

async function handleApprove(senderPhone: string, paymentId: string) {
  console.log(`[Approve] Processing payment: ${paymentId} from ${senderPhone}`);

  // Verify the payment exists and is pending
  const payment = await prisma.payment.findUnique({
    where: { id: paymentId },
  });

  if (!payment) {
    await sendReply(senderPhone, `Error: Payment ID "${paymentId}" not found.`);
    return;
  }

  if (payment.status !== 'PENDING_VERIFICATION') {
    await sendReply(senderPhone, `Payment ${paymentId} is already ${payment.status}. No action needed.`);
    return;
  }

  // Approve the payment
  try {
    await approvePayment(paymentId, 'whatsapp_admin');

    // Send confirmation to admin
    await sendReply(senderPhone, `✅ Payment ${paymentId} APPROVED.\nPro subscription activated for user.`);

    // Notify the user
    const user = await prisma.user.findUnique({ where: { id: payment.userId } });
    if (user) {
      await sendReply(user.phone || '', `🎉 Your SITEBAHI Pro has been activated!\nAmount: ₹${(payment.amountPaise / 100).toFixed(2)}\nThank you for your payment.`);
    }

    // Log audit
    await prisma.auditLog.create({
      data: {
        userId: 'whatsapp_admin',
        action: 'payment.approved_via_whatsapp',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ senderPhone, paymentId }),
      },
    });
  } catch (err: any) {
    console.error('[Approve Error]:', err.message);
    await sendReply(senderPhone, `❌ Failed to approve payment: ${err.message}`);
  }
}

async function handleReject(senderPhone: string, paymentId: string, reason: string) {
  console.log(`[Reject] Processing payment: ${paymentId} from ${senderPhone}, reason: ${reason}`);

  // Verify the payment exists and is pending
  const payment = await prisma.payment.findUnique({
    where: { id: paymentId },
  });

  if (!payment) {
    await sendReply(senderPhone, `Error: Payment ID "${paymentId}" not found.`);
    return;
  }

  if (payment.status !== 'PENDING_VERIFICATION') {
    await sendReply(senderPhone, `Payment ${paymentId} is already ${payment.status}. No action needed.`);
    return;
  }

  // Reject the payment
  try {
    await rejectPayment(paymentId, 'whatsapp_admin', reason);

    // Send confirmation to admin
    await sendReply(senderPhone, `❌ Payment ${paymentId} REJECTED.\nReason: ${reason}`);

    // Notify the user
    const user = await prisma.user.findUnique({ where: { id: payment.userId } });
    if (user) {
      await sendReply(user.phone || '', `Your payment of ₹${(payment.amountPaise / 100).toFixed(2)} was not verified.\nReason: ${reason}\nPlease make a new payment or contact support.`);
    }

    // Log audit
    await prisma.auditLog.create({
      data: {
        userId: 'whatsapp_admin',
        action: 'payment.rejected_via_whatsapp',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ senderPhone, paymentId, reason }),
      },
    });
  } catch (err: any) {
    console.error('[Reject Error]:', err.message);
    await sendReply(senderPhone, `❌ Failed to reject payment: ${err.message}`);
  }
}

async function sendReply(to: string, message: string) {
  const accessToken = process.env.WHATSAPP_ACCESS_TOKEN;
  const phoneNumberId = process.env.WHATSAPP_PHONE_NUMBER_ID;

  if (!accessToken || !phoneNumberId) {
    console.log('[WhatsApp] Not configured, would send reply:', message);
    return;
  }

  try {
    const response = await fetch(`https://graph.facebook.com/v18.0/${phoneNumberId}/messages`, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        messaging_product: 'whatsapp',
        to: to.replace(/[^0-9+]/g, ''), // Keep only digits and +
        type: 'text',
        text: { body: message },
      }),
    });

    if (!response.ok) {
      const error = await response.text();
      console.error('[WhatsApp Send Reply Error]:', error);
    }
  } catch (err: any) {
    console.error('[WhatsApp Send Reply Exception]:', err.message);
  }
}

export default router;
