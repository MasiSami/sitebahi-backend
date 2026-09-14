import { prisma } from '../lib/db';
import { hashPassword, verifyPassword, generateSalt } from '../lib/password';
import { signJwt, JwtPayload } from '../lib/jwt';
import { Resend } from 'resend';

const resendKey = process.env.RESEND_API_KEY || '';
const resend = resendKey ? new Resend(resendKey) : null;
const OTP_EXPIRY_MINUTES = 10;
const OTP_CODE_LENGTH = 6;

type SendOtpResult = { ok: true } | { ok: false; error: string };
type VerifyOtpResult = { token: string; user: any } | { error: string };
type SignupResult = { token: string; user: any } | { error: string };
type LoginResult = { token: string; user: any } | { error: string };

export async function sendOtp(email: string): Promise<SendOtpResult> {
  if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return { ok: false, error: 'Invalid email' };
  }

  const normalizedEmail = email.toLowerCase().trim();

  // Generate 6-digit OTP
  const code = String(Math.floor(100000 + Math.random() * 900000));
  const expiresAt = new Date(Date.now() + OTP_EXPIRY_MINUTES * 60 * 1000);

  // Store OTP
  await prisma.otpToken.create({
    data: { email: normalizedEmail, code, expiresAt },
  });

  // Send email via Resend
  try {
    if (resend) {
      await resend.emails.send({
      from: process.env.EMAIL_FROM || 'SITEBAHI <no-reply@sitebahi.app>',
      to: [normalizedEmail],
      subject: 'SITEBAHI Login Code',
      html: `
        <div style="font-family: system-ui, sans-serif; max-width: 480px; margin: 0 auto;">
          <h2 style="color: #2563eb;">SITEBAHI</h2>
          <p>Your login code is:</p>
          <h1 style="font-size: 42px; letter-spacing: 12px; color: #1e293b; margin: 24px 0;">${code}</h1>
          <p style="color: #64748b;">This code expires in ${OTP_EXPIRY_MINUTES} minutes.</p>
          <p style="color: #64748b; font-size: 14px;">If you didn't request this, ignore this email.</p>
        </div>
      `,
      });
    }
    return { ok: true };
  } catch (err: any) {
    console.error('Email send failed:', err.message);
    // OTP is stored even if email fails - owner can provide manually
    return { ok: true };
  }
}

export async function verifyOtp(email: string, code: string): Promise<VerifyOtpResult> {
  const normalizedEmail = email.toLowerCase().trim();

  const token = await prisma.otpToken.findFirst({
    where: { email: normalizedEmail, code, used: false, expiresAt: { gt: new Date() } },
    include: { user: true },
  });

  if (!token) return { error: 'Invalid or expired code' };

  // Mark as used
  await prisma.otpToken.update({
    where: { id: token.id },
    data: { used: true },
  });

  // Create or get user
  let user = token.user;
  if (!user) {
    user = await prisma.user.create({
      data: { email: normalizedEmail, name: email.split('@')[0] },
    });
  }

  const jwtPayload: JwtPayload = { userId: user.id, email: user.email };
  const jwtToken = signJwt(jwtPayload);

  return { token: jwtToken, user: { id: user.id, email: user.email, name: user.name } };
}

export async function signup(data: { email: string; password: string; name: string }): Promise<SignupResult> {
  const { email, password, name } = data;
  const normalizedEmail = email.toLowerCase().trim();

  if (!normalizedEmail || password.length < 8) {
    return { error: 'Invalid credentials' };
  }

  const existing = await prisma.user.findUnique({ where: { email: normalizedEmail } });
  if (existing) return { error: 'Email already registered' };

  const hashedPassword = await hashPassword(password);
  const user = await prisma.user.create({
    data: { email: normalizedEmail, password: hashedPassword, name },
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