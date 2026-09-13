# SITEBAHI — Complete Step-by-Step Deployment Guide

Ye guide follow karo step by step. Har step mein exact link, screenshots ka description, aur kya karna hai sab kuch hai.

---

## STEP 1: Neon PostgreSQL Database (FREE)

### 1.1 Browser kholo
- Chrome / Edge kholo
- Address bar mein ye paste karo: `https://neon.tech`

### 1.2 Sign Up karo
- "Sign Up" button dabao
- **"Continue with Google"** click karo
- Apna Gmail select karo (samimasi5088@gmail.com)
- Login ho jao

### 1.3 Project banao
- Dashboard open hoga
- **"New Project"** button dabao (top right mein)
- Project Name likho: `sitebahi`
- Region: `Oregon` (US West) select karo
- Password: default rehne do (auto-generate hoga)
- **"Create Project"** button dabao
- 2-3 minute wait karo (database ban raha hai)

### 1.4 Connection String copy karo
- Left menu mein **"Connection"** click karo
- **"Connect"** button pe click karo
- **"Node.js"** tab select karo
- Upar ek box dikhega jisme likha hoga:
  ```
  postgresql://neondb:PASSWORD@ep-xxx.region.aws.neon.tech/neondb?sslmode=require
  ```
- **"Copy"** button dabao
- Isko save kar lo Notepad mein

**✅ Step 1 Complete** — Ab tumhare paas database connection string hai.

---

## STEP 2: Resend Email Service (FREE)

### 2.1 Browser kholo
- Naya tab kholo
- Address bar mein paste karo: `https://resend.com`

### 2.2 Sign Up karo
- **"Sign Up"** button dabao
- **"Continue with Google"** click karo
- Apna Gmail select karo
- Login ho jao

### 2.3 Email Verify karo
- Resend tumhare email par ek verification email bhejega
- Gmail kholo → inbox check karo
- Email open karo → **"Verify Email"** button dabao
- Wapas Resend dashboard pe jao

### 2.4 API Key banao
- Left menu mein **"API Keys"** click karo
- **"Create API Key"** button dabao
- Name likho: `sitebahi-prod`
- **"Create"** button dabao
- Ek key dikhegi jo `re_` se start hoti hai:
  ```
  re_XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX
  ```
- **"Copy"** button dabao
- Isko save kar lo

**✅ Step 2 Complete** — Ab tumhare paas email send karne ki key hai.

---

## STEP 3: Razorpay Payment Gateway (FREE to start)

### 3.1 Browser kholo
- Naya tab kholo
- Address bar mein paste karo: `https://dashboard.razorpay.com`

### 3.2 Sign Up karo
- **"Sign Up"** button dabao
- **"Continue with Google"** click karo
- Apna Gmail select karo
- Login ho jao

### 3.3 Test Mode mein jao
- Login ke baad **"Switch to Test Mode"** button top right mein hoga
- Use dabake **"Test Mode"** mein jao (live money nahi jayegi)

### 3.4 API Keys banao
- Left menu mein **"Settings"** click karo
- **"API Keys"** tab pe click karo
- **"Generate Test Key"** button dabao
- Ek popup aayega:
  - **Key Id**: `rzp_test_xxxxxxxxxxxxxx` (ye copy karo)
  - **Key Secret**: `xxxxxxxxxxxxxxxxxxxxxxxx` (ye copy karo)
- Dono ko save kar lo

### 3.5 Webhook Secret nikalo
- Left menu mein wapas **"Settings"** → **"Webhooks"** click karo
- **"Create Webhook"** button dabao
- URL box mein ye likho (abhi placeholder): `https://sitebahi-backend.onrender.com/api/payments/webhook`
- **"Create"** button dabao
- Page refresh karo
- Webhook ki list mein jaake dekho
- **"Secret"** column mein ek value hogi: `whsec_xxxxxxxxxxxxxx`
- Isko copy karo

**✅ Step 3 Complete** — Ab tumhare paas payment gateway ke saare keys hain.

---

## STEP 4: Backend Deploy karo Render pe (FREE)

### 4.1 GitHub pe upload karo (aggar tumhara code GitHub pe nahi hai)

#### Option A: GitHub se deploy karo (Recommended)
1. Browser mein kholo: `https://github.com/new`
2. Repository name likho: `sitebahi-backend`
3. **"Private"** select karo
5. **"Create repository"** button dabao
6. Ab tumhare paas ek URL hoga jaise: `https://github.com/YOUR_USERNAME/sitebahi-backend`
7. Isko save karo

#### Option B: ZIP upload karo
1. Windows Explorer kholo
2. `D:\SITEBAHI-SERVER` folder pe right-click karo
3. **"Send to" → "Compressed (zipped) folder"**
4. Ek ZIP file ban jayegi
5. Render pe upload karoge

### 4.2 Render pe account banao
1. Browser mein kholo: `https://dashboard.render.com`
2. **"Sign Up"** dabao
3. **"Continue with GitHub"** click karo
4. Apna GitHub account select karo
5. Permissions approve karo
6. Login ho jao

### 4.3 Web Service banao
1. Dashboard pe **"New +"** button dabao
2. **"Web Service"** select karo
3. Ab ye choose karo:
   - **Option A (GitHub se):** Apni `sitebahi-backend` repo select karo
   - **Option B (ZIP se):** "Deploy from GitHub" ko skip karo, niche **"Deploy a Zip"** link pe click karo, aur apni ZIP file upload karo
4. Configuration:
   - **Name:** `sitebahi-backend`
   - **Region:** `Oregon (US West)`
   - **Instance Type:** `Free`
   - **Build Command:** `npm install && npx prisma generate && npx prisma migrate deploy`
   - **Start Command:** `npm start`
5. **"Advanced"** pe click karo
6. Environment Variables add karo (neechey diye gaye values paste karo):

```
DATABASE_URL=postgres://neondb:YOUR_PASSWORD@ep-xxx.region.aws.neon.tech/neondb?sslmode=require
JWT_SECRET=sitebahi-secret-key-change-this-in-production-2024
RESEND_API_KEY=re_your_key_here
RAZORPAY_KEY_ID=rzp_test_your_key_id
RAZORPAY_KEY_SECRET=your_secret_key
RAZORPAY_WEBHOOK_SECRET=whsec_your_webhook_secret
CORS_ORIGIN=*
ACTIVATION_SECRET=035044f9a40796300bb6d2ddcd1d13682bba241689bb4511d97b7cd787d68d0d
OWNER_KEY=sb-owner-37char-key-from-your-file
```

7. **"Create Web Service"** button dabao

### 4.4 Wait karo
- Render 3-5 minute mein deploy karega
- Jab **"Green Checkmark"** dikhe, iska matlab deploy ho gaya
- Upar ek URL dikhega jaise: `https://sitebahi-backend.onrender.com`
- Isko copy kar lo

**✅ Step 4 Complete** — Ab tumhara backend live hai.

---

## STEP 5: Flutter App Update karo

### 5.1 Secrets.properties update karo
1. File Explorer kholo
2. `D:\SITEBAHI\secrets.properties` file kholo (Notepad se)
3. Neeche wali lines add karo (apna Render URL paste karke):

```properties
backend_url=https://sitebahi-backend.onrender.com
```

4. File save karo

### 5.2 App rebuild karo
1. Terminal/PowerShell kholo
2. Ye command run karo:
```bash
cd D:\SITEBAHI
scripts\build_android_lowmem.bat
```
3. 10-15 minute wait karo
4. APK ban jayega `D:\SITEBAHI\build\android\` folder mein

### 5.3 Test karo
1. APK install karo phone pe
2. App kholo
3. Sign up karo apne email se
4. Email check karo — OTP aana chahiye
5. OTP daalke login karo
6. Payment try karo — Razorpay page khulega

**✅ Step 5 Complete** — App deploy ready hai!

---

## STEP 6: Master Admin Dashboard Access karo

### 6.1 Dashboard kholo
1. Browser kholo
2. Ye URL pe jao: `https://sitebahi-backend.onrender.com/admin`
3. Login screen aayega
4. Email + Password se login karo (woi email jo app mein use kiya)

### 6.2 Dashboard features
- **Overview:** Total users, sites, payments, revenue
- **Users:** Saare registered users ki list
- **Sites:** Saare construction sites ki list
- **Payments:** Saare payments ki status
- **Audit Log:** Saari activities ka record

---

## Quick Checklist (Sab kuch complete hua?)

- [ ] Neon Database bana → Connection string copy ki
- [ ] Resend verify ki → API key copy ki  
- [ ] Razorpay setup ki → 3 keys copy ki
- [ ] Render pe deploy ki → URL copy ki
- [ ] secrets.properties update ki → App rebuild ki
- [ ] Admin dashboard test ki

---

## Troubleshooting

### Problem: "Database connection failed"
**Solution:** Neon project check karo — koi error to nahi hai? Dashboard pe jaake **"Activity"** tab kholo.

### Problem: "OTP email nahi aa raha"
**Solution:** Resend dashboard check karo — https://resend.com/emails → koi sent email hai?

### Problem: "Razorpay payment fail ho raha hai"
**Solution:** Razorpay Settings → API Keys mein jakar test mode mein ho ya nahi check karo.

### Problem: "Admin dashboard 404 dikha raha hai"
**Solution:** Browser console (F12) kholo — koi error hai? Render logs check karo.

---

## Final Links (Bookmark kar lo)

| Service | Link |
|---------|------|
| Neon (Database) | https://console.neon.tech |
| Resend (Email) | https://resend.com |
| Razorpay (Payments) | https://dashboard.razorpay.com |
| Render (Hosting) | https://dashboard.render.com |
| Flutter App | D:\SITEBAHI |
| Backend Code | D:\SITEBAHI-SERVER |

---

**Agar koi step mein fasa toh batao, main help karunga!**
