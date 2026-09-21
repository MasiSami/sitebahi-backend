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
    const { email, password, name, phone } = req.body;
    const result = await signup({ email, password, name, phone });
    if ('error' in result) return res.status(400).json(result);
    res.json(result);
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
  }
});

// Login with password
router.post('/login', async (req, res) => {
  try {
    const { email, password } = req.body;
    const result = await login({ email, password });
    if ('error' in result) return res.status(400).json(result);
    res.json(result);
  } catch (err: any) {
    res.status(500).json({ ok: false, error: err.message });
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
