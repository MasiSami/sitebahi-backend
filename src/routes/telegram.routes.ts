import express from 'express';
import { prisma } from '../lib/db';
import { approvePayment, rejectPayment, keepPending } from '../services/payment.service';
import { verifyCallbackData } from '../services/telegram.service';

const router = express.Router();

/**
 * POST /api/telegram/callback
 * Handle Telegram inline button callbacks.
 * Only the authorized admin chat may use these buttons.
 */
router.post('/callback', express.json(), async (req: express.Request, res: express.Response) => {
  try {
    const body = req.body;

    // Handle webhook verification
    if (body.object === 'telegram') {
      return res.status(200).send('OK');
    }

    const callbackQuery = body.callback_query;
    if (!callbackQuery) {
      return res.status(200).send('OK');
    }

    const { id, data, message } = callbackQuery;
    const from = callbackQuery.from;
    const chatId = message?.chat?.id;

    // Security: verify the callback is from the authorized admin
    const adminChatId = process.env.TELEGRAM_ADMIN_CHAT_ID || '';
    if (!adminChatId || String(chatId) !== adminChatId) {
      console.warn('[Telegram] Unauthorized callback attempt from chat:', chatId);
      await safeAnswerCallback(callbackQuery, '❌ Unauthorized action.');
      return res.status(200).send('OK');
    }

    // Verify HMAC signature to prevent tampering
    if (!verifyCallbackData(data)) {
      console.warn('[Telegram] Tampered callback data rejected:', data);
      await safeAnswerCallback(callbackQuery, '❌ Invalid action signature.');
      return res.status(200).send('OK');
    }

    const parts = data.split(':');
    const action = parts[0];
    const paymentId = parts[1];

    console.log(`[Telegram] Admin action: ${action} on payment ${paymentId}`);

    switch (action) {
      case 'approve':
        await handleApprove(paymentId, from.id);
        break;
      case 'keep_pending':
        await handleKeepPending(paymentId, from.id);
        break;
      case 'reject':
        await handleReject(paymentId, from.id);
        break;
      default:
        await safeAnswerCallback(callbackQuery, '❌ Unknown action.');
    }

    res.status(200).send('OK');
  } catch (err: any) {
    console.error('[Telegram Callback Error]:', err.message);
    res.status(500).json({ error: err.message });
  }
});

async function handleApprove(paymentId: string, adminTelegramId: string) {
  try {
    const result = await approvePayment(paymentId, `telegram_${adminTelegramId}`);
    if (!result.changed) return;

    await prisma.auditLog.create({
      data: {
        userId: `telegram_${adminTelegramId}`,
        action: 'payment.approved_via_telegram',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ paymentId, adminTelegramId }),
      },
    });

    // Notify user
    const payment = await prisma.payment.findUnique({
      where: { id: paymentId },
      include: { user: true },
    });
    if (payment?.user) {
      await notifyUser(payment.user, `✅ Your payment of ₹${(payment.amountPaise / 100).toFixed(2)} has been approved! SITEBAHI Pro is now active.`);
    }
  } catch (err: any) {
    console.error('[Approve Error]:', err.message);
  }
}

async function handleKeepPending(paymentId: string, adminTelegramId: string) {
  try {
    await keepPending(paymentId);

    await prisma.auditLog.create({
      data: {
        userId: `telegram_${adminTelegramId}`,
        action: 'payment.kept_pending_via_telegram',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ paymentId, adminTelegramId }),
      },
    });
  } catch (err: any) {
    console.error('[Keep Pending Error]:', err.message);
  }
}

async function handleReject(paymentId: string, adminTelegramId: string) {
  try {
    const result = await rejectPayment(paymentId, `telegram_${adminTelegramId}`, 'Rejected via Telegram');
    if (!result.changed) return;

    await prisma.auditLog.create({
      data: {
        userId: `telegram_${adminTelegramId}`,
        action: 'payment.rejected_via_telegram',
        entity: 'payments',
        entityId: paymentId,
        detail: JSON.stringify({ paymentId, adminTelegramId, reason: 'Rejected via Telegram' }),
      },
    });

    // Notify user
    const payment = await prisma.payment.findUnique({
      where: { id: paymentId },
      include: { user: true },
    });
    if (payment?.user) {
      await notifyUser(payment.user, `❌ Your payment of ₹${(payment.amountPaise / 100).toFixed(2)} was rejected.`);
    }
  } catch (err: any) {
    console.error('[Reject Error]:', err.message);
  }
}

async function safeAnswerCallback(callbackQuery: any, text: string) {
  try {
    await require('node-telegram-bot-api')(process.env.TELEGRAM_BOT_TOKEN || '').answerCallbackQuery({
      callback_query_id: callbackQuery.id,
      text,
      show_alert: true,
    });
  } catch {
    // Ignore if bot not configured
  }
}

async function notifyUser(user: any, message: string) {
  // User notification via Telegram if phone is available
  // Currently no direct Telegram-to-user channel; this can be extended
  console.log(`[Telegram] Would notify user ${user.email}: ${message}`);
}

export default router;
