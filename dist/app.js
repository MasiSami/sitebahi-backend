"use strict";
var __importDefault = (this && this.__importDefault) || function (mod) {
    return (mod && mod.__esModule) ? mod : { "default": mod };
};
Object.defineProperty(exports, "__esModule", { value: true });
const express_1 = __importDefault(require("express"));
const cors_1 = __importDefault(require("cors"));
const helmet_1 = __importDefault(require("helmet"));
const express_rate_limit_1 = __importDefault(require("express-rate-limit"));
const dotenv_1 = __importDefault(require("dotenv"));
const db_1 = require("./lib/db");
dotenv_1.default.config();
const app = (0, express_1.default)();
const PORT = process.env.PORT || 3000;
// Security middleware
app.use((0, helmet_1.default)());
app.use((0, cors_1.default)({ origin: process.env.CORS_ORIGIN || '*', credentials: true }));
app.use(express_1.default.json({ limit: '10kb' }));
// Rate limiting
const limiter = (0, express_rate_limit_1.default)({ windowMs: 15 * 60 * 1000, max: 100 });
app.use('/api/', limiter);
// Routes
const auth_routes_1 = __importDefault(require("./routes/auth.routes"));
const payment_routes_1 = __importDefault(require("./routes/payment.routes"));
const admin_routes_1 = __importDefault(require("./routes/admin.routes"));
const events_routes_1 = __importDefault(require("./routes/events.routes"));
const resetmail_routes_1 = __importDefault(require("./routes/resetmail.routes"));
const pay_routes_1 = __importDefault(require("./routes/pay.routes"));
app.use('/api/auth', auth_routes_1.default);
app.use('/api/payments', payment_routes_1.default);
app.use('/api/admin', admin_routes_1.default);
app.use('/api/events', events_routes_1.default);
app.use('/api/resetmail', resetmail_routes_1.default);
app.use('/api/pay', pay_routes_1.default);
// Health check
app.get('/health', async (req, res) => {
    try {
        await db_1.prisma.$queryRaw `SELECT 1`;
        res.json({ ok: true, status: 'healthy', db: 'connected' });
    }
    catch (err) {
        res.status(500).json({ ok: false, status: 'unhealthy', db: 'disconnected' });
    }
});
// Error handler
app.use((err, req, res, next) => {
    console.error(err.stack);
    res.status(500).json({ ok: false, error: 'Internal server error' });
});
// Start server
async function start() {
    try {
        await db_1.prisma.$connect();
        console.log('✓ Database connected');
        app.listen(PORT, () => {
            console.log(`✓ SITEBAHI Backend running on http://localhost:${PORT}`);
            console.log(`✓ Admin Dashboard: http://localhost:${PORT}/admin`);
            console.log(`✓ API Docs: http://localhost:${PORT}/api/docs`);
        });
    }
    catch (err) {
        console.error('Failed to start:', err);
        process.exit(1);
    }
}
start();
