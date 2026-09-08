# SITEBAHI Backend - Deployment Guide

This guide will get your backend live in 15 minutes.

## Step 1: Create PostgreSQL Database (Neon)

1. Go to https://neon.tech
2. Sign up with Google/GitHub
3. Click "New Project"
4. Name it "sitebahi"
5. Click "Create Project"
6. Copy the connection string (looks like `postgresql://..."
7. Save it — you'll need it in Step 3

## Step 2: Get Email Credentials (Resend)

1. Go to https://resend.com
2. Sign up with email
3. Verify your email address
4. Go to API Keys → Copy your key
5. Save it — you'll need it in Step 3

## Step 3: Get Razorpay Credentials

1. Go to https://dashboard.razorpay.com
2. Sign up / Login
3. Go to Settings → API Keys
4. Click "Generate Test Key"
5. Copy `Key Id` and `Key Secret`
6. Also copy `Webhook Secret` from Settings → Webhooks
7. Save all three — you'll need them in Step 3

## Step 4: Configure Environment Variables

Create a file at `D:\SITEBAHI-SERVER\.env`:

```bash
DATABASE_URL="postgresql://user:password@postgres.neon.tech/neondb"
JWT_SECRET="your-random-secret-min-32-characters"
RESEND_API_KEY="re_your_resend_key"
RAZORPAY_KEY_ID="rzp_test_your_key"
RAZORPAY_KEY_SECRET="your_secret"
RAZORPAY_WEBHOOK_SECRET="your_webhook_secret"
PORT=3000
CORS_ORIGIN="*"
ACTIVATION_SECRET="035044f9a40796300bb6d2ddcd1d13682bba241689bb4511d97b7cd787d68d0d"
OWNER_KEY="sb-owner-your-37-char-key"
```

## Step 5: Initialize Database

Run these commands:

```bash
cd D:\SITEBAHI-SERVER
npx prisma migrate dev --name init
npx prisma generate
```

## Step 6: Deploy to Render (Free Tier)

1. Go to https://render.com
2. Sign up / Login
3. Click "New +" → "Web Service"
4. Connect your GitHub repo (or upload zip)
5. Configuration:
   - Name: `sitebahi-backend`
   - Region: Oregon (closest to India)
   - Build Command: `npm run build`
   - Start Command: `npm start`
   - Instance Type: Free
6. Add Environment Variables from your .env file
7. Click "Create Web Service"
8. Wait 3-5 minutes for deployment
9. Copy your URL (looks like `https://sitebahi-backend.onrender.com`)

## Step 7: Update Flutter App

1. Open `D:\SITEBAHI\secrets.properties`
2. Add this line:
```properties
backend_url=https://your-render-url.onrender.com
```

3. Rebuild the app:
```bash
scripts\build_android_lowmem.bat
scripts\build_windows.bat
```

## Step 8: Test Everything

1. Visit your Render URL: `https://your-render-url.onrender.com/health`
   - Should show `{"ok":true,"status":"healthy","db":"connected"}`
2. Run the Flutter app
3. Sign up with an email
4. Check your inbox — you should receive an OTP email
5. Enter the OTP to log in
6. Try creating a payment
7. Check the admin dashboard

## Admin Dashboard URLs

- Development: `http://localhost:3000/admin`
- Production: `https://your-render-url.onrender.com/admin`

## Troubleshooting

**Error: "Database connection failed"**
- Check your DATABASE_URL in .env
- Make sure Neon project is running

**Error: "Email not sending"**
- Check RESEND_API_KEY
- Verify email is verified on Resend dashboard

**Error: "Razorpay payment failed"**
- Check RAZORPAY_KEY_ID and RAZORPAY_KEY_SECRET
- Make sure you're using test keys, not live keys

**Admin shows no data**
- Make sure events are being sent
- Check that the activation secret matches in both backend and Flutter app

## Support

If you get stuck:
1. Check the logs on Render (Dashboard → Your Service → Logs)
2. Run `npm run dev` locally to test
3. Visit the Health endpoint to verify database connectivity

---

That's it! Your backend is live. Now you can distribute the Flutter app with real email OTP and Razorpay payments.