/**
 * WhatsApp notification service for payment verification.
 *
 * NOTE: This uses the official WhatsApp Business API via Meta.
 * Requires:
 *   - WhatsApp Business Account (Meta Business Manager)
 *   - Meta App ID + Secret
 *   - Phone Number ID
 *   - Access Token (temporary or permanent)
 *   - Admin's phone number (to receive notifications)
 *
 * If credentials are not configured, notifications are logged only
 * and the admin must check the dashboard manually.
 */

const metaAccessToken = process.env.WHATSAPP_ACCESS_TOKEN || '';
const phoneNumberId = process.env.WHATSAPP_PHONE_NUMBER_ID || '';
const adminPhone = process.env.WHATSAPP_ADMIN_PHONE || '9327198035'; // Master Admin's number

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

async function sendWhatsAppMessage(to: string, message: string): Promise<boolean> {
  if (!metaAccessToken || !phoneNumberId) {
    console.log('[WhatsApp] Not configured, logging instead:', message);
    return false;
  }

  try {
    const response = await fetch(`https://graph.facebook.com/v18.0/${phoneNumberId}/messages`, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${metaAccessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        messaging_product: 'whatsapp',
        to: to,
        type: 'text',
        text: { body: message },
      }),
    });

    if (!response.ok) {
      const error = await response.text();
      console.error('[WhatsApp] Send failed:', error);
      return false;
    }

    return true;
  } catch (err: any) {
    console.error('[WhatsApp] Error:', err.message);
    return false;
  }
}

export async function sendPaymentVerificationNotification(data: PaymentNotificationData): Promise<void> {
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
Status: PENDING_VERIFICATION

Reply with APPROVE or REJECT to verify.`;

  // Send to admin
  await sendWhatsAppMessage(adminPhone, message);

  // Also log
  console.log('[Payment Notification]', message);
}

export async function sendPaymentApprovedNotification(
  userEmail: string,
  userName: string,
  plan: string,
  amountPaise: number
): Promise<void> {
  const amount = (amountPaise / 100).toFixed(2);
  const message = `✅ SITEBAHI Pro Activated

Hi ${userName},

Your payment has been verified and your SITEBAHI Pro subscription is now active!

Plan: ${plan}
Amount: ₹${amount}

Enjoy all Pro features!`;

  await sendWhatsAppMessage(userEmail.replace('@', '').slice(-10) + '@whatsapp', message);
}

export function isWhatsAppConfigured(): boolean {
  return !!(metaAccessToken && phoneNumberId);
}
