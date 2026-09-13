"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.sendOtp = sendOtp;
exports.verifyOtp = verifyOtp;
exports.signup = signup;
exports.login = login;
exports.logout = logout;
exports.getUserById = getUserById;
exports.getAllUsers = getAllUsers;
const db_1 = require("../lib/db");
const password_1 = require("../lib/password");
const jwt_1 = require("../lib/jwt");
const resend_1 = require("resend");
const resend = new resend_1.Resend(process.env.RESEND_API_KEY || '');
const OTP_EXPIRY_MINUTES = 10;
const OTP_CODE_LENGTH = 6;
async function sendOtp(email) {
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return { ok: false, error: 'Invalid email' };
    }
    const normalizedEmail = email.toLowerCase().trim();
    // Generate 6-digit OTP
    const code = String(Math.floor(100000 + Math.random() * 900000));
    const expiresAt = new Date(Date.now() + OTP_EXPIRY_MINUTES * 60 * 1000);
    // Store OTP
    await db_1.prisma.otpToken.create({
        data: { email: normalizedEmail, code, expiresAt },
    });
    // Send email via Resend
    try {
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
        return { ok: true };
    }
    catch (err) {
        console.error('Email send failed:', err.message);
        // OTP is stored even if email fails - owner can provide manually
        return { ok: true };
    }
}
async function verifyOtp(email, code) {
    const normalizedEmail = email.toLowerCase().trim();
    const token = await db_1.prisma.otpToken.findFirst({
        where: { email: normalizedEmail, code, used: false, expiresAt: { gt: new Date() } },
        include: { user: true },
    });
    if (!token)
        return { error: 'Invalid or expired code' };
    // Mark as used
    await db_1.prisma.otpToken.update({
        where: { id: token.id },
        data: { used: true },
    });
    // Create or get user
    let user = token.user;
    if (!user) {
        user = await db_1.prisma.user.create({
            data: { email: normalizedEmail, name: email.split('@')[0] },
        });
    }
    const jwtPayload = { userId: user.id, email: user.email };
    const jwtToken = (0, jwt_1.signJwt)(jwtPayload);
    return { token: jwtToken, user: { id: user.id, email: user.email, name: user.name } };
}
async function signup(data) {
    const { email, password, name } = data;
    const normalizedEmail = email.toLowerCase().trim();
    if (!normalizedEmail || password.length < 8) {
        return { error: 'Invalid credentials' };
    }
    const existing = await db_1.prisma.user.findUnique({ where: { email: normalizedEmail } });
    if (existing)
        return { error: 'Email already registered' };
    const hashedPassword = await (0, password_1.hashPassword)(password);
    const user = await db_1.prisma.user.create({
        data: { email: normalizedEmail, password: hashedPassword, name },
    });
    const jwtPayload = { userId: user.id, email: user.email };
    const jwtToken = (0, jwt_1.signJwt)(jwtPayload);
    return { token: jwtToken, user: { id: user.id, email: user.email, name: user.name } };
}
async function login(data) {
    const { email, password } = data;
    const normalizedEmail = email.toLowerCase().trim();
    const user = await db_1.prisma.user.findUnique({ where: { email: normalizedEmail } });
    if (!user || !user.password)
        return { error: 'Invalid credentials' };
    const valid = await (0, password_1.verifyPassword)(password, user.password);
    if (!valid)
        return { error: 'Invalid credentials' };
    const jwtPayload = { userId: user.id, email: user.email };
    const jwtToken = (0, jwt_1.signJwt)(jwtPayload);
    return { token: jwtToken, user: { id: user.id, email: user.email, name: user.name } };
}
async function logout(userId) {
    await db_1.prisma.session.deleteMany({ where: { userId } });
}
async function getUserById(id) {
    return db_1.prisma.user.findUnique({ where: { id }, select: { id: true, email: true, name: true, phone: true, createdAt: true } });
}
async function getAllUsers(page = 1, limit = 50) {
    const skip = (page - 1) * limit;
    const [users, total] = await Promise.all([
        db_1.prisma.user.findMany({ skip, take: limit, orderBy: { createdAt: 'desc' }, select: { id: true, email: true, name: true, phone: true, createdAt: true } }),
        db_1.prisma.user.count(),
    ]);
    return { users, total, page, totalPages: Math.ceil(total / limit) };
}
