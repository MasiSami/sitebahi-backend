import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import dotenv from 'dotenv';
import { prisma } from './lib/db';

dotenv.config();

const app = express();
const PORT = process.env.PORT || 3000;

// Security middleware
app.use(helmet());
app.use(cors({ origin: process.env.CORS_ORIGIN || '*', credentials: true }));
app.use(express.json({ limit: '10kb' }));

// Rate limiting
const limiter = rateLimit({ windowMs: 15 * 60 * 1000, max: 100 });
app.use('/api/', limiter);

// Routes
import authRoutes from './routes/auth.routes';
import paymentRoutes from './routes/payment.routes';
import adminRoutes from './routes/admin.routes';
import eventsRoutes from './routes/events.routes';
import resetmailRoutes from './routes/resetmail.routes';
import payRoutes from './routes/pay.routes';
import whatsappRoutes from './routes/whatsapp.routes';
import telegramRoutes from './routes/telegram.routes';

app.use('/api/auth', authRoutes);
app.use('/api/payments', paymentRoutes);
app.use('/api/admin', adminRoutes);
app.use('/api/events', eventsRoutes);
app.use('/api/resetmail', resetmailRoutes);
app.use('/api/pay', payRoutes);
app.use('/api/whatsapp', whatsappRoutes);
app.use('/api/telegram', telegramRoutes);

// Health check
app.get('/health', async (req, res) => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    res.json({ ok: true, status: 'healthy', db: 'connected' });
  } catch (err) {
    res.status(500).json({ ok: false, status: 'unhealthy', db: 'disconnected' });
  }
});

// Error handler
app.use((err: any, req: express.Request, res: express.Response, next: express.NextFunction) => {
  console.error(err.stack);
  res.status(500).json({ ok: false, error: 'Internal server error' });
});

// Start server
async function start() {
  try {
    await prisma.$connect();
    console.log('✓ Database connected');
    app.listen(PORT, () => {
      console.log(`✓ SITEBAHI Backend running on http://localhost:${PORT}`);
      console.log(`✓ Admin Dashboard: http://localhost:${PORT}/admin`);
      console.log(`✓ API Docs: http://localhost:${PORT}/api/docs`);
    });
  } catch (err) {
    console.error('Failed to start:', err);
    process.exit(1);
  }
}

start();