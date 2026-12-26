const crypto = require('node:crypto');
const admin = require('./firebase_admin_compat');
const {
  FieldPath,
  FieldValue,
  Timestamp,
} = require('firebase-admin/firestore');
const { HttpsError, onCall } = require('firebase-functions/v2/https');

const COLLECTION = 'client_incidents';
const MAX_SUMMARY_CHARS = 320;
const MAX_STACK_CHARS = 8_000;
const MAX_STACK_LINES = 16;
const RETENTION_DAYS = 30;
const RATE_WINDOW_MS = 60_000;
const MAX_REPORTS_PER_WINDOW = 20;
const MAX_RATE_LIMIT_KEYS = 5_000;

const ALLOWED_PLATFORMS = new Set(['web', 'android', 'ios']);
const ALLOWED_SEVERITIES = new Set(['fatal', 'error', 'nonfatal']);
const ALLOWED_FEATURES = new Set([
  'bootstrap',
  'auth',
  'mushaf',
  'recitation',
  'competition',
  'study_plan',
  'ai',
  'notifications',
  'settings',
  'sharing',
  'unknown',
]);
const ALLOWED_FIELDS = new Set([
  'schemaVersion',
  'platform',
  'release',
  'featureCode',
  'severity',
  'errorType',
  'summary',
  'stack',
]);

function createWindowRateLimiter({
  now = Date.now,
  windowMs = RATE_WINDOW_MS,
  maxReports = MAX_REPORTS_PER_WINDOW,
  maxKeys = MAX_RATE_LIMIT_KEYS,
} = {}) {
  const windows = new Map();

  return function allow(key) {
    if (typeof key !== 'string' || key.length === 0) return true;
    const currentTime = now();
    let entry = windows.get(key);

    if (!entry || currentTime - entry.startedAt >= windowMs) {
      entry = { startedAt: currentTime, count: 0 };
      windows.set(key, entry);
    }

    if (entry.count >= maxReports) return false;
    entry.count += 1;

    if (windows.size > maxKeys) {
      for (const [candidate, candidateEntry] of windows) {
        if (currentTime - candidateEntry.startedAt >= windowMs) {
          windows.delete(candidate);
        }
        if (windows.size <= maxKeys) break;
      }
      if (windows.size > maxKeys) {
        const oldestKey = windows.keys().next().value;
        if (oldestKey !== undefined && oldestKey !== key) windows.delete(oldestKey);
      }
    }

    return true;
  };
}

const allowReport = createWindowRateLimiter();

function createHttpsError(code, message) {
  return new HttpsError(code, message);
}

function sanitizeText(value, maxChars, { singleLine = false } = {}) {
  if (typeof value !== 'string') return '';
  let safe = value
    .replace(/\r\n?/g, '\n')
    .replace(/\bBearer\s+[^\s,;]+/gi, '[redacted-token]')
    .replace(/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, '[redacted-token]')
    .replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, '[redacted-email]')
    .replace(/https?:\/\/[^\s)\]}>,]+/gi, (url) => {
      const lineAndColumn = url.match(/:\d+(?::\d+)?$/)?.[0] || '';
      const source = lineAndColumn ? url.slice(0, -lineAndColumn.length) : url;
      const basename = source.split(/[?#]/, 1)[0].split('/').pop() || '';
      const safeAsset = basename === 'main.dart.js' || basename === 'flutter.js' || /^[a-f0-9]{8,}\.js$/i.test(basename)
        ? basename
        : 'web-source';
      return `[${safeAsset}]${lineAndColumn}`;
    })
    .replace(/\b[A-F0-9]{32,}\b/gi, '[redacted-id]')
    .replace(/\b[A-Za-z0-9_./+=-]{48,}\b/g, '[redacted-token]')
    .replace(/([A-Z]:\\Users\\)[^\\\r\n)]+/gi, '$1[redacted]')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, ' ');

  if (singleLine) safe = safe.replace(/\s+/g, ' ');
  return safe.trim().slice(0, maxChars);
}

function sanitizeStack(value) {
  const raw = sanitizeText(value, MAX_STACK_CHARS);
  if (!raw) return '';

  return raw
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => /^(?:at\s+|#\d+\s+|package:|dart:|https?:\/\/)/i.test(line))
    .slice(0, MAX_STACK_LINES)
    .join('\n')
    .slice(0, MAX_STACK_CHARS);
}

function sanitizeSummary(value) {
  if (typeof value !== 'string') return 'message omitted for privacy';
  const normalized = value.toLowerCase();
  const safeCategories = [
    [/permission[-_ ]denied/, 'permission-denied'],
    [/unauthenticated|authentication required/, 'unauthenticated'],
    [/invalid[-_ ]argument|invalid request/, 'invalid-argument'],
    [/resource[-_ ]exhausted|quota|rate limit/, 'resource-exhausted'],
    [/deadline[-_ ]exceeded|timed? ?out|timeout/, 'timeout'],
    [/unavailable|network|socket|connection|channel error|offline/, 'network-or-service-unavailable'],
    [/failed[-_ ]precondition/, 'failed-precondition'],
    [/not[-_ ]found/, 'not-found'],
    [/already[-_ ]exists/, 'already-exists'],
    [/invalid api key|api-key-not-valid/, 'firebase-configuration-error'],
    [/cancelled|canceled/, 'cancelled'],
  ];
  const match = safeCategories.find(([pattern]) => pattern.test(normalized));
  return match ? match[1] : 'message omitted for privacy';
}

function validatePayload(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw createHttpsError('invalid-argument', 'بيانات التشخيص غير صالحة.');
  }

  for (const key of Object.keys(data)) {
    if (!ALLOWED_FIELDS.has(key)) {
      throw createHttpsError('invalid-argument', 'حقول التشخيص غير مدعومة.');
    }
  }

  if (data.schemaVersion !== 1) {
    throw createHttpsError('invalid-argument', 'إصدار بيانات التشخيص غير مدعوم.');
  }
  if (!ALLOWED_PLATFORMS.has(data.platform)) {
    throw createHttpsError('invalid-argument', 'منصة التطبيق غير صالحة.');
  }
  if (!ALLOWED_SEVERITIES.has(data.severity)) {
    throw createHttpsError('invalid-argument', 'درجة الخطأ غير صالحة.');
  }
  if (!ALLOWED_FEATURES.has(data.featureCode)) {
    throw createHttpsError('invalid-argument', 'رمز الميزة غير مدعوم.');
  }
  if (typeof data.release !== 'string' || !/^[A-Za-z0-9+._-]{1,80}$/.test(data.release)) {
    throw createHttpsError('invalid-argument', 'رقم إصدار التطبيق غير صالح.');
  }
  if (typeof data.errorType !== 'string' || !/^[A-Za-z][A-Za-z0-9_.$]{0,79}$/.test(data.errorType)) {
    throw createHttpsError('invalid-argument', 'نوع الخطأ غير صالح.');
  }
  if (typeof data.summary !== 'string' || data.summary.length > MAX_SUMMARY_CHARS * 4) {
    throw createHttpsError('invalid-argument', 'ملخص الخطأ يتجاوز الحجم المسموح.');
  }
  if (typeof data.stack !== 'string' || data.stack.length > MAX_STACK_CHARS) {
    throw createHttpsError('invalid-argument', 'تفاصيل الخطأ تتجاوز الحجم المسموح.');
  }

  return {
    schemaVersion: 1,
    platform: data.platform,
    release: data.release,
    featureCode: data.featureCode,
    severity: data.severity,
    errorType: data.errorType,
    sanitizedSummary: sanitizeSummary(data.summary),
    safeStack: sanitizeStack(data.stack),
  };
}

function getRateLimitKey(request) {
  const rawRequest = request.rawRequest;
  const appCheckToken = typeof rawRequest?.get === 'function'
    ? rawRequest.get('X-Firebase-AppCheck')
    : rawRequest?.headers?.['x-firebase-appcheck'];
  if (typeof appCheckToken === 'string' && appCheckToken.length > 0) {
    // Hash only in memory; the raw attestation token is never stored or logged.
    return `app-check:${crypto.createHash('sha256').update(appCheckToken).digest('hex')}`;
  }

  const ip = rawRequest?.ip;
  if (typeof ip === 'string' && ip.length > 0) {
    // The IP is used only as an in-memory limiter key and is never persisted or logged.
    return `ip:${crypto.createHash('sha256').update(ip).digest('hex')}`;
  }
  return null;
}

function createClientIncidentHandler({
  db,
  logger = console,
  now = Date.now,
  allow = allowReport,
  timestampFromMillis = Timestamp.fromMillis,
  serverTimestamp = () => FieldValue.serverTimestamp(),
  createId = () => db.collection(COLLECTION).doc().id,
  httpsError = createHttpsError,
}) {
  return async function handleClientIncident(request) {
    if (!request?.app?.appId) {
      throw httpsError('permission-denied', 'تعذر التحقق من مصدر بلاغ التشخيص.');
    }

    const payload = validatePayload(request.data);
    const rateLimitKey = getRateLimitKey(request);
    if (!rateLimitKey) {
      throw httpsError(
        'resource-exhausted',
        'تعذر تحديد معدل إرسال تقارير التشخيص.',
      );
    }
    if (!allow(rateLimitKey)) {
      throw httpsError('resource-exhausted', 'تجاوز التطبيق حد إرسال تقارير التشخيص.');
    }

    const fingerprint = crypto
      .createHash('sha256')
      .update(`${payload.featureCode}\n${payload.errorType}\n${payload.safeStack}`)
      .digest('hex')
      .slice(0, 32);
    const incidentId = createId();
    const occurredAt = now();
    const expiration = occurredAt + RETENTION_DAYS * 24 * 60 * 60 * 1000;

    const record = {
      schemaVersion: payload.schemaVersion,
      fingerprint,
      platform: payload.platform,
      release: payload.release,
      featureCode: payload.featureCode,
      severity: payload.severity,
      errorType: payload.errorType,
      sanitizedSummary: payload.sanitizedSummary,
      safeStack: payload.safeStack,
      createdAt: serverTimestamp(),
      expiresAt: timestampFromMillis(expiration),
    };

    try {
      await db.collection(COLLECTION).doc(incidentId).create(record);
    } catch (error) {
      logger.error('client_incident_write_failed', {
        incidentId,
        fingerprint,
        featureCode: payload.featureCode,
        platform: payload.platform,
        errorType: payload.errorType,
      });
      throw httpsError('unavailable', 'تعذر حفظ بلاغ التشخيص.');
    }

    const logMethod = payload.severity === 'fatal'
      ? logger.error
      : payload.severity === 'error'
      ? logger.warn
      : logger.info;
    (logMethod || logger.error).call(logger, 'client_incident_reported', {
      incidentId,
      fingerprint,
      platform: payload.platform,
      release: payload.release,
      featureCode: payload.featureCode,
      severity: payload.severity,
      errorType: payload.errorType,
    });

    return { incidentId, fingerprint };
  };
}

function validateListRequest(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw createHttpsError('invalid-argument', 'بيانات الاستعلام غير صالحة.');
  }
  const allowedKeys = new Set(['limit', 'cursor']);
  if (Object.keys(data).some((key) => !allowedKeys.has(key))) {
    throw createHttpsError('invalid-argument', 'حقول الاستعلام غير مدعومة.');
  }

  const limit = data.limit === undefined ? 50 : data.limit;
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) {
    throw createHttpsError('invalid-argument', 'عدد النتائج يجب أن يكون بين 1 و100.');
  }

  let cursor = null;
  if (data.cursor !== undefined && data.cursor !== null) {
    const value = data.cursor;
    if (
      typeof value !== 'object' ||
      Array.isArray(value) ||
      Object.keys(value).length !== 2 ||
      typeof value.createdAt !== 'string' ||
      typeof value.id !== 'string' ||
      !/^[A-Za-z0-9_-]{1,150}$/.test(value.id)
    ) {
      throw createHttpsError('invalid-argument', 'مؤشر صفحة التشخيص غير صالح.');
    }
    const timestampParts = parseIsoTimestamp(value.createdAt);
    if (!timestampParts) {
      throw createHttpsError('invalid-argument', 'تاريخ مؤشر الصفحة غير صالح.');
    }
    cursor = { ...timestampParts, id: value.id };
  }

  return { limit, cursor };
}

function normalizeIncidentForAdmin(snapshot) {
  const data = snapshot.data() || {};
  const createdAt = data.createdAt;
  if (!createdAt || typeof createdAt.toDate !== 'function') return null;

  const platform = ALLOWED_PLATFORMS.has(data.platform) ? data.platform : 'web';
  const severity = ALLOWED_SEVERITIES.has(data.severity) ? data.severity : 'error';
  const featureCode = ALLOWED_FEATURES.has(data.featureCode) ? data.featureCode : 'unknown';
  const errorType = typeof data.errorType === 'string' && /^[A-Za-z][A-Za-z0-9_.$]{0,79}$/.test(data.errorType)
    ? data.errorType
    : 'UnknownError';
  const fingerprint = typeof data.fingerprint === 'string' && /^[a-f0-9]{32}$/.test(data.fingerprint)
    ? data.fingerprint
    : 'unknown';

  return {
    fingerprint,
    platform,
    release: typeof data.release === 'string'
      ? sanitizeText(data.release, 80, { singleLine: true })
      : 'unknown',
    featureCode,
    severity,
    errorType,
    sanitizedSummary: sanitizeText(data.sanitizedSummary, MAX_SUMMARY_CHARS, { singleLine: true }),
    safeStack: sanitizeStack(data.safeStack),
    createdAt: timestampToIso(createdAt),
  };
}

function timestampToIso(timestamp) {
  if (!Number.isInteger(timestamp.seconds) || !Number.isInteger(timestamp.nanoseconds)) {
    return timestamp.toDate().toISOString();
  }
  const wholeSeconds = new Date(timestamp.seconds * 1000).toISOString().slice(0, 19);
  const fractional = String(timestamp.nanoseconds).padStart(9, '0').replace(/0+$/, '');
  return `${wholeSeconds}${fractional ? `.${fractional}` : ''}Z`;
}

function parseIsoTimestamp(value) {
  const match = /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,9}))?Z$/.exec(value);
  if (!match) return null;
  const milliseconds = Date.parse(`${match[1]}Z`);
  if (!Number.isFinite(milliseconds)) return null;
  const canonicalWhole = new Date(milliseconds).toISOString().slice(0, 19);
  if (canonicalWhole !== match[1]) return null;
  const fractional = (match[2] || '').padEnd(9, '0');
  return {
    seconds: Math.floor(milliseconds / 1000),
    nanoseconds: Number(fractional || 0),
  };
}

function createRecentClientIncidentsHandler({
  db,
  timestampFromParts = (seconds, nanoseconds) => new Timestamp(seconds, nanoseconds),
  now = Date.now,
  httpsError = createHttpsError,
}) {
  return async function handleRecentClientIncidents(request) {
    const uid = request?.auth?.uid;
    if (!uid) {
      throw httpsError('unauthenticated', 'تسجيل الدخول مطلوب.');
    }
    if (request.auth.token?.admin !== true) {
      throw httpsError('permission-denied', 'هذه الشاشة متاحة للأدمن فقط.');
    }

    const actorProfile = await db.collection('users').doc(uid).get();
    if (!actorProfile.exists || actorProfile.data()?.role !== 'admin') {
      throw httpsError('permission-denied', 'هذه الشاشة متاحة للأدمن فقط.');
    }

    const { limit, cursor } = validateListRequest(request.data || {});
    const cutoffMillis = now() - RETENTION_DAYS * 24 * 60 * 60 * 1000;
    const cutoffSeconds = Math.floor(cutoffMillis / 1000);
    const cutoffNanoseconds = (cutoffMillis - cutoffSeconds * 1000) * 1_000_000;
    let query = db.collection(COLLECTION)
      .where('createdAt', '>=', timestampFromParts(cutoffSeconds, cutoffNanoseconds))
      .orderBy('createdAt', 'desc')
      .orderBy(FieldPath.documentId(), 'desc')
      .limit(limit + 1);
    if (cursor) {
      query = query.startAfter(
        timestampFromParts(cursor.seconds, cursor.nanoseconds),
        cursor.id,
      );
    }

    const result = await query.get();
    const hasMore = result.docs.length > limit;
    const pageDocs = result.docs.slice(0, limit);
    const items = pageDocs.map(normalizeIncidentForAdmin).filter(Boolean);
    const last = pageDocs[pageDocs.length - 1];
    const lastCreatedAt = last?.data()?.createdAt;
    const nextCursor = hasMore && lastCreatedAt?.toDate
      ? { createdAt: timestampToIso(lastCreatedAt), id: last.id }
      : null;

    return { items, nextCursor };
  };
}

function isFunctionsEmulator(env = process.env) {
  return env.FUNCTIONS_EMULATOR === 'true';
}

function getCallableOptions(env = process.env) {
  return {
    region: 'us-central1',
    enforceAppCheck: !isFunctionsEmulator(env),
  };
}

function wrapForFunctionsEmulator(handler, env = process.env) {
  if (!isFunctionsEmulator(env)) return handler;

  return (request) => {
    if (request?.app?.appId) return handler(request);
    return handler({
      ...request,
      app: { appId: 'local-functions-emulator' },
    });
  };
}

const functionsV1 = require('firebase-functions/v1');
const handleClientIncident = (request) => createClientIncidentHandler({
  db: admin.firestore(),
  logger: functionsV1.logger,
})(request);
const handleRecentClientIncidents = (request) => createRecentClientIncidentsHandler({
  db: admin.firestore(),
  timestampFromDate: Timestamp.fromDate,
})(request);

exports.reportClientIncident = onCall(
  getCallableOptions(),
  wrapForFunctionsEmulator(handleClientIncident),
);
exports.getRecentClientIncidents = onCall(
  getCallableOptions(),
  wrapForFunctionsEmulator(handleRecentClientIncidents),
);

exports.createClientIncidentHandler = createClientIncidentHandler;
exports.createRecentClientIncidentsHandler = createRecentClientIncidentsHandler;
exports.createWindowRateLimiter = createWindowRateLimiter;
exports.sanitizeText = sanitizeText;
exports.sanitizeStack = sanitizeStack;
exports.sanitizeSummary = sanitizeSummary;
exports.validatePayload = validatePayload;
exports.validateListRequest = validateListRequest;
exports.getCallableOptions = getCallableOptions;
exports.wrapForFunctionsEmulator = wrapForFunctionsEmulator;
