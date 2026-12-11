/**
 * Secure Admin API endpoint for the independent Nisaba Admin Dashboard.
 * Requires a valid Firebase ID Token belonging to the verified Admin email.
 *
 * Environment Variables:
 *   FIREBASE_SERVICE_ACCOUNT = full service-account JSON (one line)
 *   ADMIN_EMAIL              = optional override (defaults to abbbaswr1@gmail.com)
 */

const admin = require("firebase-admin");

if (!admin.apps.length) {
  const saJson = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!saJson) throw new Error("Missing FIREBASE_SERVICE_ACCOUNT env var");
  admin.initializeApp({
    credential: admin.credential.cert(JSON.parse(saJson)),
  });
}

const ADMIN_EMAIL = process.env.ADMIN_EMAIL || "abbbaswr1@gmail.com";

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
      reporterUid: "vercel-admin-api",
      ...(targetUid ? { targetUid } : {}),
      details: String(details || "").slice(0, 480),
      resolved: false,
      timestamp: now,
    });
  } catch (_) {}
}

module.exports = async (req, res) => {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "POST, OPTIONS");
  res.setHeader("Access-Control-Allow-Headers", "Content-Type, Authorization");

  if (req.method === "OPTIONS") return res.status(204).end();
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  try {
    const authHeader = req.headers.authorization || "";
    const idToken = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
    if (!idToken) {
      await logSecurityEvent(
        "admin_unauth_probe",
        "high",
        `محاولة وصول غير مصادق عليها إلى /api/admin من IP: ${req.headers["x-forwarded-for"] || "غير معروف"}`,
        null,
        "تم رفض الطلب فوراً برمز HTTP 401 ومنع تنفيذ أي أمر إداري لعدم وجود رمز مصادقة Firebase Bearer Token."
      );
      return res.status(401).json({ error: "Missing Authorization Bearer token" });
    }

    let decoded;
    try {
      decoded = await admin.auth().verifyIdToken(idToken);
    } catch (_) {
      await logSecurityEvent(
        "admin_invalid_token",
        "critical",
        `محاولة اختراق برمز JWT مزوّر أو منتهي الصلاحية على /api/admin من IP: ${req.headers["x-forwarded-for"] || "غير معروف"}`,
        null,
        "تم التحقق التشفيري من التوقيع عبر Firebase Admin SDK ورفض الرمز المزوّر برمز HTTP 401."
      );
      return res.status(401).json({ error: "Invalid or expired token" });
    }

    if (decoded.email !== ADMIN_EMAIL || decoded.email_verified !== true) {
      await logSecurityEvent(
        "admin_privilege_escalation",
        "critical",
        `حساب غير مصرح له (${decoded.email || decoded.uid}) حاول تنفيذ عملية إدارية`,
        decoded.uid,
        "تم إحباط محاولة رفع الصلاحيات برمز HTTP 403 بعد التحقق من مطابقة البريد الإداري الموثّق."
      );
      return res.status(403).json({ error: "Forbidden: Admin access required" });
    }

    const { action, uid, disabled, reason, title, body, items } = req.body || {};

    if (action === "broadcast_encrypted_push") {
      if (!Array.isArray(items) || items.length === 0) {
        return res.status(200).json({ ok: true, sent: 0, failed: 0 });
      }

      const messages = [];
      for (const item of items) {
        if (!item || typeof item !== "object") continue;
        const token = String(item.token || "");
        const encryptedPush = String(item.encrypted_push || "");
        if (
          !/^[A-Za-z0-9_:\-]{100,300}$/.test(token) ||
          encryptedPush.length === 0 ||
          encryptedPush.length > 3500
        ) {
          continue;
        }
        messages.push({
          token,
          data: {
            click_action: "FLUTTER_NOTIFICATION_CLICK",
            type: "e2ee_admin_broadcast",
            encrypted_push: encryptedPush,
          },
          android: { priority: "high" },
          apns: {
            headers: { "apns-priority": "10" },
            payload: { aps: { "content-available": 1 } },
          },
        });
      }

      if (messages.length === 0) {
        return res.status(200).json({ ok: true, sent: 0, failed: 0 });
      }

      let sent = 0;
      let failed = 0;
      for (let i = 0; i < messages.length; i += 500) {
        const batch = messages.slice(i, i + 500);
        const resp = await admin.messaging().sendEach(batch);
        sent += resp.successCount;
        failed += resp.failureCount;
      }

      return res.status(200).json({ ok: true, sent, failed });
    }

    if (action === "set_user_disabled") {
      if (!uid || typeof disabled !== "boolean") {
        return res.status(400).json({ error: "uid and disabled (boolean) are required" });
      }
      if (uid === decoded.uid) {
        return res.status(400).json({ error: "Cannot disable the active admin account" });
      }

      await admin.auth().updateUser(uid, { disabled });
      await admin.firestore().collection("users").doc(uid).set(
        {
          isBanned: disabled,
          banReason: disabled ? (reason || "تم تعطيل الحساب من لوحة الإدارة") : "",
          bannedAt: disabled ? Date.now() : 0,
        },
        { merge: true }
      );

      return res.status(200).json({ ok: true, uid, disabled });
    }

    if (action === "broadcast_push") {
      if (!title || !body) {
        return res.status(400).json({ error: "title and body are required" });
      }

      const usersSnap = await admin.firestore().collection("users").get();
      const tokens = [];
      usersSnap.forEach((doc) => {
        const data = doc.data();
        if (data && typeof data.fcmToken === "string" && data.fcmToken.length > 0 && data.isBanned !== true) {
          tokens.push(data.fcmToken);
        }
      });

      if (tokens.length === 0) {
        return res.status(200).json({ ok: true, sent: 0, failed: 0 });
      }

      let sent = 0;
      let failed = 0;
      for (let i = 0; i < tokens.length; i += 500) {
        const batch = tokens.slice(i, i + 500);
        const resp = await admin.messaging().sendEachForMulticast({
          tokens: batch,
          notification: {
            title: String(title).slice(0, 120),
            body: String(body).slice(0, 500),
          },
          data: { type: "admin_broadcast" },
        });
        sent += resp.successCount;
        failed += resp.failureCount;
      }

      return res.status(200).json({ ok: true, sent, failed });
    }

    if (action === "get_auth_stats") {
      let totalUsers = 0;
      let disabledUsers = 0;
      let pageToken;
      do {
        const result = await admin.auth().listUsers(1000, pageToken);
        totalUsers += result.users.length;
        disabledUsers += result.users.filter((u) => u.disabled).length;
        pageToken = result.pageToken;
      } while (pageToken);

      return res.status(200).json({ ok: true, totalUsers, disabledUsers });
    }

    return res.status(400).json({ error: "Unknown action" });
  } catch (err) {
    console.error("Admin API error:", err.message);
    return res.status(500).json({ error: "Internal admin error" });
  }
};

