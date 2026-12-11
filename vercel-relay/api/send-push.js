/**
 * Free push-notification relay for Vercel (Hobby plan — no card required).
 *
 * Secrets live ONLY in Vercel Environment Variables, never in the app:
 *   FIREBASE_SERVICE_ACCOUNT  = full service-account JSON (one line)
 *   RELAY_SECRET              = shared secret the app must send in header x-relay-key
 *
 * Endpoint: POST https://<your-project>.vercel.app/api/send-push
 */

const admin = require("firebase-admin");

// ---- Init Admin SDK once per warm instance (Vercel reuses instances) ----
if (!admin.apps.length) {
  const saJson = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!saJson) throw new Error("Missing FIREBASE_SERVICE_ACCOUNT env var");
  admin.initializeApp({
    credential: admin.credential.cert(JSON.parse(saJson)),
    databaseURL:
      process.env.FIREBASE_DATABASE_URL ||
      "https://ascendant-quest-436416-q7-default-rtdb.asia-southeast1.firebasedatabase.app",
  });
}

// ---- Simple in-memory rate limit: 60 req/min per instance ----
const RATE_LIMIT_WINDOW_MS = 60 * 1000;
const RATE_LIMIT_MAX = 60;
const buckets = new Map();

const _secLogBuckets = new Map();
async function logSecurityEvent(type, severity, details, targetUid, mitigation, outcome = "blocked") {
  try {
    const now = Date.now();
    const last = _secLogBuckets.get(type) || 0;
    if (now - last < 10000) return;
    _secLogBuckets.set(type, now);
    await admin.firestore().collection("security_events").add({
      type,
      severity,
      outcome,
      mitigation: String(mitigation || "").slice(0, 480),
      reporterUid: "vercel-push-relay",
      ...(targetUid ? { targetUid } : {}),
      details: String(details || "").slice(0, 480),
      resolved: false,
      timestamp: now,
    });
  } catch (_) {}
}

function checkRateLimit(key) {
  const now = Date.now();
  const b = buckets.get(key);
  if (!b || now - b.start > RATE_LIMIT_WINDOW_MS) {
    buckets.set(key, { count: 1, start: now });
    return true;
  }
  b.count += 1;
  return b.count <= RATE_LIMIT_MAX;
}

// Constant-time-ish string compare
function safeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

module.exports = async (req, res) => {
  try {
    if (req.method !== "POST") {
      return res.status(405).json({ error: "method_not_allowed" });
    }

    // 1. Dual-Factor Authentication Check:
    // Legitimate app users authenticate via cryptographic Firebase Auth ID Token (Bearer).
    // Backend/Automated tools authenticate via x-relay-key matching RELAY_SECRET.
    const authHeader = req.headers["authorization"] || "";
    const match = typeof authHeader === "string" ? authHeader.match(/^Bearer\s+(.+)$/i) : null;
    const key = req.headers["x-relay-key"];

    let decoded = null;
    let isKeyAuthorized = false;

    if (process.env.RELAY_SECRET && typeof key === "string" && safeEqual(key, process.env.RELAY_SECRET)) {
      isKeyAuthorized = true;
    }

    if (match) {
      try {
        decoded = await admin.auth().verifyIdToken(match[1]);
      } catch (_) {
        await logSecurityEvent(
          "relay_invalid_token",
          "critical",
          `محاولة اختراق وسيط الإشعارات برمز JWT مزوّر من IP: ${req.headers["x-forwarded-for"] || "غير معروف"}`,
          null,
          "تم التحقق من التوقيع التشفيري ورفض الرمز المزوّر برمز HTTP 401."
        );
        return res.status(401).json({ error: "invalid_auth_token" });
      }
    }

    if (!decoded && !isKeyAuthorized) {
      await logSecurityEvent(
        "relay_missing_auth",
        "high",
        `طلب إرسال إشعار بدون مصادقة مستخدم صالحة أو مفتاح وسيط من IP: ${req.headers["x-forwarded-for"] || "غير معروف"}`,
        null,
        "تم رفض الطلب برمز HTTP 401 لعدم وجود رمز مصادقة صالح."
      );
      return res.status(401).json({ error: "unauthorized" });
    }

    // 2. Rate limit (per user UID if authenticated, or per IP/server).
    const rateLimitKey = decoded ? decoded.uid : (req.headers["x-forwarded-for"] || "server");
    if (!checkRateLimit(rateLimitKey)) {
      await logSecurityEvent(
        "relay_rate_limit",
        "high",
        `تجاوز حد الطلبات (60/دقيقة) على وسيط الإشعارات من ${rateLimitKey}`,
        decoded ? decoded.uid : null,
        "تم تفعيل التقييد التلقائي للطلبات (Rate Limiting) وحظر الطلبات الزائدة برمز HTTP 429."
      );
      return res.status(429).json({ error: "rate_limited" });
    }

    // 3. Capture real client IP & Vercel Edge GeoIP coordinates into RTDB /status/{uid}
    // for the Admin SOC 3D Live Message Relay Map (without blocking push delivery).
    if (decoded && decoded.uid) {
      try {
        const rawFwd = String(req.headers["x-forwarded-for"] || "");
        const clientIp = rawFwd.split(",")[0].trim();
        const rawLat = parseFloat(String(req.headers["x-vercel-ip-latitude"] || ""));
        const rawLon = parseFloat(String(req.headers["x-vercel-ip-longitude"] || ""));
        let rawCity = "";
        try {
          rawCity = decodeURIComponent(String(req.headers["x-vercel-ip-city"] || "")).slice(0, 64);
        } catch (_) {}
        const rawCountry = String(req.headers["x-vercel-ip-country"] || "").slice(0, 8);

        const geoPatch = {};
        if (clientIp) geoPatch.ip = clientIp;
        if (rawCountry) geoPatch.country = rawCountry;
        if (rawCountry === "IQ") {
          // Iraqi ISPs (Earthlink/Zain/Asiacell) use nationwide CGNAT pools;
          // avoid inaccurate MaxMind town guesses (e.g. Al Hillah) and let ISP resolver classify it.
          geoPatch.lat = 33.3152;
          geoPatch.lon = 44.3661;
          geoPatch.city = null;
        } else {
          if (!Number.isNaN(rawLat) && !Number.isNaN(rawLon)) {
            geoPatch.lat = rawLat;
            geoPatch.lon = rawLon;
          }
          if (rawCity) geoPatch.city = rawCity;
        }

        if (Object.keys(geoPatch).length > 0) {
          const statusRef = admin.database().ref(`status/${decoded.uid}`);
          statusRef
            .once("value")
            .then((snap) => {
              const cur = snap.val() || {};
              return statusRef.update({
                state: cur.state || "online",
                last_changed: cur.last_changed || Date.now(),
                ...geoPatch,
              });
            })
            .catch(() => {});
        }
      } catch (_) {}
    }

    // 4. Validate input.
    const body = typeof req.body === "object" && req.body ? req.body : {};
    const targetToken = String(body.targetToken || "");
    const title = String(body.title || "").slice(0, 100);
    const msgBody = String(body.body || "").slice(0, 200);

    if (!/^[A-Za-z0-9_:\-]{100,300}$/.test(targetToken)) {
      return res.status(400).json({ error: "invalid_token" });
    }

    const data = { click_action: "FLUTTER_NOTIFICATION_CLICK" };
    if (body.data && typeof body.data === "object") {
      for (const [k, v] of Object.entries(body.data)) {
        const maxLen = k === "encrypted_push" ? 3500 : 200;
        if (typeof k === "string" && k.length <= 50 && typeof v === "string" && v.length <= maxLen) {
          data[k] = v;
        }
      }
    }

    // 5. Send via Admin SDK.
    // To ensure guaranteed delivery across all Android devices even when the app is
    // killed, swiped away, or asleep, ALWAYS include the notification payload.
    const notifTitle = title || "Nisaba";
    const notifBody = msgBody || "لديك رسالة مشفرة جديدة";

    const message = {
      token: targetToken,
      notification: {
        title: notifTitle,
        body: notifBody,
      },
      data,
      android: {
        priority: "high",
        notification: {
          channel_id: "high_importance_channel",
          sound: "default",
          priority: "high",
          default_sound: true,
          default_vibrate_timings: true,
          click_action: "FLUTTER_NOTIFICATION_CLICK",
        },
      },
      apns: {
        headers: { "apns-priority": "10" },
        payload: {
          aps: {
            alert: {
              title: notifTitle,
              body: notifBody,
            },
            sound: "default",
            badge: 1,
            "content-available": 1,
          },
        },
      },
    };

    await admin.messaging().send(message);

    return res.status(200).json({ ok: true });
  } catch (e) {
    console.error("relay error:", e.code || e.message);
    return res.status(500).json({ error: "internal" });
  }
};
