# خادم الإشعارات المجاني على Vercel

ينقل إرسال إشعارات Push خارج التطبيق — حساب الخدمة يُخزن كسرٍ في Vercel فقط.
مجاني بالكامل (خطة Hobby — لا تطلب بطاقة دفع).

## خطوات الإعداد (مرة واحدة)

### 1. إنشاء حساب Vercel
- ادخل https://vercel.com وسجل بحساب GitHub نفسه (مجاني).

### 2. تثبيت الأداة والنشر
```bash
npm install -g vercel
cd vercel-relay
vercel login
vercel --prod
```
بعد النشر ستحصل على رابط مثل:
`https://abbaschat-relay.vercel.app`
والدالة تعمل على: `https://abbaschat-relay.vercel.app/api/send-push`

### 3. إضافة الأسرار (Environment Variables)
من لوحة Vercel: **Project → Settings → Environment Variables** أضف:

| الاسم | القيمة |
|---|---|
| `FIREBASE_SERVICE_ACCOUNT` | محتوى ملف JSON لحساب الخدمة كاملاً (من Firebase Console ← Project Settings ← Service Accounts ← Generate new private key) |
| `RELAY_SECRET` | أي نص سري طويل تختاره (مثلاً 40 حرفاً عشوائياً) |

ثم أعد النشر: `vercel --prod`

### 4. ربط التطبيق
مرّر رابط الوسيط عند تشغيل أو بناء التطبيق عبر `--dart-define`:

```bash
flutter run --dart-define=PUSH_RELAY_URL=https://YOUR-PROJECT.vercel.app/api/send-push --dart-define=PUSH_RELAY_KEY=نفس-قيمة-RELAY_SECRET
```

ملاحظة: يرسل التطبيق رمز المصادقة (`Firebase Auth ID Token`) مع كل طلب تلقائياً للتحقق من هوية المرسل على الخادم، ولا توجد أي مفاتيح حساب خدمة (Service Account) داخل التطبيق.

## بعد النشر: خطوة أمنية إلزامية
1. **أبطل مفتاح حساب الخدمة القديم** الذي كان مدمجاً سابقاً:
   Google Cloud Console ← IAM & Admin ← Service Accounts ← Keys ← حذف.

## ملاحظات
- الخطة المجانية تعطي 100GB نقل شهرياً — أكثر من كافية للإشعارات.
- أول طلب بعد فترة خمول قد يتأخر ثانية (cold start) — طبيعي.
- لا تحفظ الأسرار في الكود أو Git — فقط في Environment Variables.
