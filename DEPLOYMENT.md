# SITEBAHI Backend Deployment Guide

## Quick Start

### 1. Create GitHub Repository
```bash
cd D:\SITEBAHI-SERVER
git init
git add .
git commit -m "SITEBAHI backend"
git remote add origin https://github.com/YOUR_USERNAME/sitebahi-backend.git
git push -u origin main
```

### 2. Deploy to Render (Free Tier)
1. Go to https://dashboard.render.com
2. Click "New +" → "Web Service"
3. Select your GitHub repo: `sitebahi-backend`
4. Configuration:
   - **Name:** sitebahi-backend
   - **Region:** Oregon
   - **Instance Type:** Free
   - **Build Command:** `npm install && npx prisma generate && npx prisma migrate deploy`
   - **Start Command:** `npm start`
5. Add Environment Variables:
   ```
   DATABASE_URL=postgresql://neondb_owner:npg_XXX@ep-xxx.region.aws.neon.tech/neondb?sslmode=require
   JWT_SECRET=your-random-secret-key-change-this
   RESEND_API_KEY=re_your_resend_key
   WHATSAPP_ACCESS_TOKEN=EAAB...
   WHATSAPP_PHONE_NUMBER_ID=123456789
   ACTIVATION_SECRET=035044f9a40796300bb6d2ddcd1d13682bba241689bb4511d97b7cd787d68d0d
   CORS_ORIGIN=*
   ```
6. Click "Deploy Web Service"
7. Wait for green checkmark
8. Copy your URL: `https://sitebahi-backend.onrender.com`

### 3. Update Flutter App
Add to `D:\SITEBAHI\secrets.properties`:
```properties
backend_url=https://sitebahi-backend.onrender.com
```

### 4. Rebuild APK
```bash
cd D:\SITEBAHI
scripts\build_android_lowmem.bat
```

## API Endpoints

### Payment
- `POST /api/payments/orders` - Create order
- `POST /api/payments/orders/:id/confirm` - Submit "I COMPLETED"
- `GET /api/payments/orders/:id/status` - Check status
- `POST /api/payments/admin/payments/:id/approve` - Admin approve
- `POST /api/payments/admin/payments/:id/reject` - Admin reject
- `GET /api/payments/admin/payments/pending` - List pending

### Auth
- `POST /api/auth/otp` - Send OTP
- `POST /api/auth/otp/verify` - Verify OTP
- `POST /api/auth/signup` - Sign up
- `POST /api/auth/login` - Login
- `GET /api/auth/me` - Get current user

### Admin
- `GET /api/admin/stats` - Dashboard stats
- `GET /api/admin/users` - List users
- `GET /api/admin/sites` - List sites
- `GET /api/admin/payments` - List payments
- `GET /api/admin/audit-logs` - Audit logs

## Health Check
```bash
curl https://sitebahi-backend.onrender.com/health
```
Expected: `{"ok":true,"status":"healthy","db":"connected"}`
