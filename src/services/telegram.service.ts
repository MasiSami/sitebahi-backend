/**
 * Telegram notification service for payment verification.
 *
 * Sends inline-button messages to the admin for approve/keep-pending/reject.
 * Callback data is HMAC-signed so the admin can verify it was not tampered with.
 *
 * Environment variables required:
 *   TELEGRAM_BOT_TOKEN   — from @BotFather
 *   TELEGRAM_ADMIN_CHAT_ID — numeric chat ID of the admin
 *   TELEGRAM_SECRET      — a secret string used only for HMAC signing (do not expose)
 */

import { Bot } from 'node-telegram-bot-api';
import crypto from 'crypto';

const botToken = process.env.TELEGRAM_BOT_TOKEN || '';
const adminChatId = process.env.TELEGRAM_ADMIN_CHAT_ID || '';
const telegramSecret = process.env.TELEGRAM_SECRET || '';

const bot: Bot | null = botToken
  ? new Bot(botToken)
  : null;

interface PaymentNotificationData {
  paymentId: string;
  orderId: string;
  userId: string;
  userEmail: string;
  userName: string;
  plan: string;
  amountPaise: number;
  timestamp: string;
}

/**
 * HMAC-SHA256 sign for callback data to prevent tampering.
 */
function signCallbackData(action: string, paymentId: string): string {
  const sig = crypto
    .createHmac('sha256', telegramSecret)
    .update(`${action}:${paymentId}`)
    .digest('hex');
  return `${action}:${paymentId}:${sig}`;
}

/**
 * Verify HMAC signature on callback data.
 */
export function verifyCallbackData(data: string): boolean {
  if (!telegramSecret) return false;
  const parts = data.split(':');
  if (parts.length !== 3) return false;
  const [action, paymentId, sig] = parts;
  if (!['approve', 'keep_pending', 'reject'].includes(action) || !paymentId || !/^[a-zA-Z0-9_-]+$/.test(paymentId)) return false;
  const expected = signCallbackData(action, paymentId).split(':').pop()!;
  const supplied = Buffer.from(sig, 'hex');
  const expectedBuffer = Buffer.from(expected, 'hex');
  return supplied.length === expectedBuffer.length && crypto.timingSafeEqual(supplied, expectedBuffer);
}

/**
 * Send payment verification notification with inline buttons to admin.
 */
export async function sendPaymentVerificationNotification(
  data: PaymentNotificationData,
): Promise<void> {
  if (!bot || !adminChatId || !telegramSecret) {
    console.log('[Telegram] Not configured, logging instead:', data.paymentId);
    return;
  }

  const amount = (data.amountPaise / 100).toFixed(2);
  const message = `🔔 SITEBAHI PAYMENT

New payment awaiting verification

User: ${data.userName}
Email: ${data.userEmail}
Plan: ${data.plan}
Amount: ₹${amount}
Order ID: ${data.orderId}
Payment ID: ${data.paymentId}
Time: ${data.timestamp}
Status: PENDING_VERIFICATION`;

  const approveData = signCallbackData('approve', data.paymentId);
  const keepPendingData = signCallbackData('keep_pending', data.paymentId);
  const rejectData = signCallbackData('reject', data.paymentId);

  const keyboard = {
    inline_keyboard: [
      [
        { text: '✅ APPROVE PAYMENT', callback_data: approveData },
        { text: '⏳ KEEP PENDING', callback_data: keepPendingData },
        { text: '❌ REJECT PAYMENT', callback_data: rejectData },
      ],
    ],
  };

  try {
    await bot.api.sendMessage({
      chat_id: Number(adminChatId),
      text: message,
      reply_markup: keyboard,
    });
    console.log(`[Telegram] Notification sent for payment ${data.paymentId}`);
  } catch (err: any) {
    console.error('[Telegram] Send failed:', err.message);
  }
}

export function isTelegramConfigured(): boolean {
  return !!(bot && adminChatId && telegramSecret);
}
