"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const auth_service_1 = require("../services/auth.service");
const auth_middleware_1 = require("../middleware/auth.middleware");
const router = express_1.default.Router();
// Send OTP
router.post('/otp', async (req, res) => {
    try {
        const { email } = req.body;
        const result = await (0, auth_service_1.sendOtp)(email);
        if ('error' in result)
            return res.status(400).json(result);
        res.json({ ok: true });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Verify OTP
router.post('/otp/verify', async (req, res) => {
    try {
        const { email, code } = req.body;
        const result = await (0, auth_service_1.verifyOtp)(email, code);
        if ('error' in result)
            return res.status(400).json(result);
        res.json(result);
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Signup with password
router.post('/signup', async (req, res) => {
    try {
        const { email, password, name } = req.body;
        const result = await (0, auth_service_1.signup)({ email, password, name });
        if ('error' in result)
            return res.status(400).json(result);
        res.json(result);
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Login with password
router.post('/login', async (req, res) => {
    try {
        const { email, password } = req.body;
        const result = await (0, auth_service_1.login)({ email, password });
        if ('error' in result)
            return res.status(400).json(result);
        res.json(result);
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Logout
router.post('/logout', auth_middleware_1.authenticate, async (req, res) => {
    try {
        await (0, auth_service_1.logout)(req.user.userId);
        res.json({ ok: true });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
// Get current user
router.get('/me', auth_middleware_1.authenticate, async (req, res) => {
    try {
        const user = await (0, auth_service_1.getUserById)(req.user.userId);
        if (!user)
            return res.status(404).json({ ok: false, error: 'User not found' });
        res.json({ ok: true, user });
    }
    catch (err) {
        res.status(500).json({ ok: false, error: err.message });
    }
});
exports.default = router;
