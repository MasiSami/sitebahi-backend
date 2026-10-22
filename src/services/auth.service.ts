import { prisma } from '../lib/db';
import { hashPassword, verifyPassword, generateSalt } from '../lib/password';
import { signJwt, JwtPayload } from '../lib/jwt';
import { Resend } from 'resend';
import crypto from 'crypto';

const resendKey = process.env.RESEND_API_KEY || '';
const resend = resendKey ? new Resend(resendKey) : null;
const OTP_EXPIRY_MINUTES = 10;
const OTP_CODE_LENGTH = 6;

type ResetResult = { ok: true } | { ok: false; error: string };
type SignupResult = { token: string; user: any } | { error: string };
type LoginResult = { token: string; user: any } | { error: string };

const validEmail = (email: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
const hashOtp = (code: string) => crypto.createHash('sha256').update(code).digest('hex');

/** Password recovery only. Never use this to authenticate or create an account. */
export async function requestPasswordReset(email: string): Promise<ResetResult> {
  if (!email || !validEmail(email)) {
    return { ok: false, error: 'Invalid email' };
  }

  const normalizedEmail = email.toLowerCase().trim();
  const user = await prisma.user.findUnique({ where: { email: normalizedEmail } });
  if (!user) return { ok: false, error: 'No account uses that email' };
  if (!resend) return { ok: false, error: 'Email delivery is not configured' };

  const code = crypto.randomInt(100000, 1000000).toString();
  const expiresAt = new Date(Date.now() + OTP_EXPIRY_MINUTES * 60 * 1000);

  try {
    const delivery = await resend.emails.send({
      from: process.env.EMAIL_FROM || 'SITEBAHI <no-reply@sitebahi.app>',
      to: [normalizedEmail],
      subject: 'SITEBAHI Password Reset Code',
      html: `
        <div style="font-family: system-ui, sans-serif; max-width: 480px; margin: 0 auto;">
          <h2 style="color: #2563eb;">SITEBAHI</h2>
          <p>Your password reset code is:</p>
          <h1 style="font-size: 42px; letter-spacing: 12px; color: #1e293b; margin: 24px 0;">${code}</h1>
          <p style="color: #64748b;">This code expires in ${OTP_EXPIRY_MINUTES} minutes.</p>
          <p style="color: #64748b; font-size: 14px;">If you didn't request this, ignore this email.</p>
        </div>
      `,
    });
    if (delivery.error) throw new Error(delivery.error.message);

    // Only a successfully-delivered request becomes valid. Replacing any
    // previous live code makes the newest email the only usable one.
    await prisma.$transaction([
      prisma.otpToken.updateMany({
        where: { email: normalizedEmail, used: false },
        data: { used: true },
      }),
      prisma.otpToken.create({
        data: { email: normalizedEmail, code: hashOtp(code), expiresAt, userId: user.id },
      }),
      prisma.auditLog.create({
        data: { userId: user.id, action: 'auth.password_reset_requested', entity: 'auth' },
      }),
    ]);
    return { ok: true };
  } catch (err: any) {
    console.error('Email send failed:', err.message);
    return { ok: false, error: 'Could not send the reset email' };
  }
}

/** Verifies a password-reset OTP exactly once and changes the stored password. */
export async function resetPasswordWithOtp(email: string, code: string, newPassword: string): Promise<ResetResult> {
  if (!validEmail(email) || !/^\d{6}$/.test(code) || newPassword.length < 8) {
    return { ok: false, error: 'Invalid reset details' };
  }
  const normalizedEmail = email.toLowerCase().trim();
  const token = await prisma.otpToken.findFirst({
    where: { email: normalizedEmail, code: hashOtp(code), used: false, expiresAt: { gt: new Date() } },
    orderBy: { createdAt: 'desc' },
  });
  if (!token) return { ok: false, error: 'Invalid or expired code' };

  const password = await hashPassword(newPassword);
  const completed = await prisma.$transaction(async (tx) => {
    const consumed = await tx.otpToken.updateMany({
      where: { id: token.id, used: false, expiresAt: { gt: new Date() } },
      data: { used: true },
    });
    if (consumed.count !== 1) return false;
    const user = await tx.user.findUnique({ where: { email: normalizedEmail } });
    if (!user) return false;
    await tx.user.update({ where: { id: user.id }, data: { password } });
    await tx.otpToken.updateMany({ where: { email: normalizedEmail, used: false }, data: { used: true } });
    await tx.auditLog.create({
      data: { userId: user.id, action: 'auth.password_reset_completed', entity: 'auth' },
    });
    return true;
  });
  return completed ? { ok: true } : { ok: false, error: 'Invalid or expired code' };
}

export async function signup(data: { email: string; password: string; name: string; phone?: string }): Promise<SignupResult> {
  const { email, password, name, phone } = data;
  if (!email || typeof email !== 'string') {
    return { error: 'Invalid credentials' };
  }
  const normalizedEmail = email.toLowerCase().trim();

  if (!normalizedEmail || password.length < 8) {
    return { error: 'Invalid credentials' };
  }

  const existing = await prisma.user.findUnique({ where: { email: normalizedEmail } });
  if (existing) return { error: 'Email already registered' };

  const hashedPassword = await hashPassword(password);
  const user = await prisma.user.create({
    data: { email: normalizedEmail, password: hashedPassword, name, phone: phone?.trim() || null },
  });

  const jwtPayload: JwtPayload = { userId: user.id, email: user.email };
  const jwtToken = signJwt(jwtPayload);

  return { token: jwtToken, user: { id: user.id, email: user.email, name: user.name } };
}

export async function login(data: { email: string; password: string }): Promise<LoginResult> {
  const { email, password } = data;
  const normalizedEmail = email.toLowerCase().trim();

  const user = await prisma.user.findUnique({ where: { email: normalizedEmail } });
  if (!user || !user.password) return { error: 'Invalid credentials' };

  const valid = await verifyPassword(password, user.password);
  if (!valid) return { error: 'Invalid credentials' };

  const jwtPayload: JwtPayload = { userId: user.id, email: user.email };
  const jwtToken = signJwt(jwtPayload);

  return { token: jwtToken, user: { id: user.id, email: user.email, name: user.name } };
}

export async function logout(userId: string): Promise<void> {
  await prisma.session.deleteMany({ where: { userId } });
}

export async function getUserById(id: string) {
  return prisma.user.findUnique({ where: { id }, select: { id: true, email: true, name: true, phone: true, createdAt: true } });
}

export async function getAllUsers(page = 1, limit = 50) {
  const skip = (page - 1) * limit;
  const [users, total] = await Promise.all([
    prisma.user.findMany({ skip, take: limit, orderBy: { createdAt: 'desc' }, select: { id: true, email: true, name: true, phone: true, createdAt: true } }),
    prisma.user.count(),
  ]);
  return { users, total, page, totalPages: Math.ceil(total / limit) };
}
