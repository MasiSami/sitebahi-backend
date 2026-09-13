# SITEBAHI Backend

Full-stack backend for SITEBAHI — PostgreSQL, Express, Prisma, Razorpay.

## Setup

### 1. Install dependencies
```bash
npm install
```

### 2. Configure environment
```bash
cp .env.example .env
# Edit .env with your values
```

Required:
- `DATABASE_URL` — PostgreSQL connection string
- `JWT_SECRET` — Random string for JWT signing
- `RESEND_API_KEY` — Resend API key for email OTP
- `RAZORPAY_KEY_ID` — Your Razorpay test key
- `RAZORPAY_KEY_SECRET` — Your Razorpay secret

### 3. Initialize database
```bash
npx prisma migrate dev --name init
```

### 4. Run development server
```bash
npm run dev
```

## API Endpoints

### Auth
- `POST /api/auth/otp` — Send OTP
- `POST /api/auth/otp/verify` — Verify OTP
- `POST /api/auth/signup` — Sign up with password
- `POST /api/auth/login` — Login with password
- `POST /api/auth/logout` — Logout
- `GET /api/auth/me` — Get current user

### Payments
- `POST /api/payments/orders` — Create Razorpay order
- `POST /api/payments/verify` — Verify payment
- `POST /api/payments/webhook` — Razorpay webhook
- `GET /api/payments/:id/status` — Get payment status

### Admin (requires auth)
- `GET /api/admin/stats` — Dashboard stats
- `GET /api/admin/users` — List users
- `GET /api/admin/sites` — List sites
- `GET /api/admin/payments` — List payments
- `GET /api/admin/audit-logs` — Audit logs

## Admin Dashboard (Flutter Web)

### Run locally
```bash
cd admin/web
flutter run -d chrome
```

### Build for production
```bash
cd admin/web
flutter build web --release
```

## Deployment

### Deploy to Render (Free Tier)
1. Create account at https://render.com
2. Click "New +" → "Public API"
3. Connect your GitHub repo
4. Set environment variables
5. Deploy

### Database
Use **Neon** (free tier): https://neon.tech
1. Create project
2. Copy connection string
3. Set as `DATABASE_URL`

### Email
Use **Resend** (free tier): https://resend.com
1. Create account
2. Copy API key
3. Set as `RESEND_API_KEY`

### Razorpay
Use **Razorpay** dashboard: https://dashboard.razorpay.com
1. Create account
2. Get test keys from Settings → API Keys
3. Set `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET`

## Migration from Google Sheets

Current events are sent to:
```
https://script.google.com/macros/s/AKfycbxPxMGR0hYp_4KXS7O6gUBkxPUAvxZR0b1WqljMt7TSJvhKg2URaJC-2__LrMLt_O_GrA/exec
```

After deploying this backend:
1. Update `events_url` in `secrets.properties`
2. Rebuild the app with new URL
3. Events will now go to PostgreSQL instead of Google Sheets