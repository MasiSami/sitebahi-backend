import express from 'express';
import { requestPasswordReset, resetPasswordWithOtp, signup, login, logout, getUserById } from '../services/auth.service';
import { authenticate } from '../middleware/auth.middleware';

const router = express.Router();

// Password recovery: six-digit email OTP only. It does not sign users in.
router.post('/password-reset/request', async (req, res) => {
  try {
    const { email } = req.body;
    const result = await requestPasswordReset(email);
    if ('error' in result) return res.status(400).json(result);
    res.json({ ok: true });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

router.post('/password-reset/confirm', async (req, res) => {
  try {
    const { email, code, newPassword } = req.body;
    const result = await resetPasswordWithOtp(email, code, newPassword);
    if ('error' in result) return res.status(400).json(result);
    res.json(result);
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Signup with password
router.post('/signup', async (req, res) => {
  try {
    const body = req.body as any;
    if (!body || typeof body !== 'object') {
      return res.status(400).json({ error: 'Invalid request body' });
    }
    const { email, password, name, phone } = body;
    if (!email || typeof email !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid email' });
    }
    if (!password || typeof password !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid password' });
    }
    if (!name || typeof name !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid name' });
    }
    const result = await signup({ email, password, name, phone: phone as string | undefined });
    if ('error' in result) return res.status(400).json(result);
    res.json(result);
  } catch (err: any) {
    console.error('[signup] unexpected error:', err.message);
    res.status(500).json({ ok: false, error: 'Internal server error' });
  }
});

// Login with password
router.post('/login', async (req, res) => {
  try {
    const body = req.body as any;
    if (!body || typeof body !== 'object') {
      return res.status(400).json({ error: 'Invalid request body' });
    }
    const { email, password } = body;
    if (!email || typeof email !== 'string' || !password || typeof password !== 'string') {
      return res.status(400).json({ error: 'Missing or invalid credentials' });
    }
    const result = await login({ email, password });
    if ('error' in result) return res.status(400).json(result);
    res.json(result);
  } catch (err: any) {
    console.error('[login] unexpected error:', err.message);
    res.status(500).json({ ok: false, error: 'Internal server error' });
  }
});

// Logout
router.post('/logout', authenticate, async (req, res) => {
  try {
    await logout(req.user!.userId);
    res.json({ ok: true });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Get current user
router.get('/me', authenticate, async (req, res) => {
  try {
    const user = await getUserById(req.user!.userId);
    if (!user) return res.status(404).json({ ok: false, error: 'User not found' });
    res.json({ ok: true, user });
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

export default router;
