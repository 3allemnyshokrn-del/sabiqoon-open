const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');
const { planPublicConfigWrite } = require('./public_app_config');
const admin = require('./firebase_admin_compat');
const {createTokenBucketLimiter} = require('./rate_limit');

if (!admin.apps.length) {
  admin.initializeApp();
}

const aiRateLimit = createTokenBucketLimiter({
  db: admin.firestore(),
  scope: 'ai',
  capacity: 12,
  refillIntervalMs: 5 * 1000,
});

const geminiKeysSecret = defineSecret('AI_GEMINI_KEYS');
const groqKeySecret = defineSecret('AI_GROQ_KEY');
const openRouterKeySecret = defineSecret('AI_OPENROUTER_KEY');
const openCodeKeySecret = defineSecret('AI_OPENCODE_KEY');

const MAX_PROMPT_CHARS = 16000;
const MAX_CONTEXT_CHARS = 8000;
const REQUEST_TIMEOUT_MS = 30000;
const TTS_TIMEOUT_MS = 120000;
const TADABBUR_SOURCE_TIMEOUT_MS = 4500;
const MAX_TADABBUR_VERSES = 24;
// The supplied Madinah page assets contain at most 42 verses on one page.
const MAX_PAGE_TADABBUR_VERSES = 48;
const MAX_TADABBUR_EXCERPT_CHARS = 900;
const MAX_SPECIFIC_TADABBUR_EXCERPT_CHARS = 800;
const TADABBUR_SOURCE_CONCURRENCY = 8;
const PAGE_TADABBUR_SOURCE_CONCURRENCY = 6;
const TADABBUR_SOURCE_CACHE_LIMIT = 512;
const tadabburSourceCache = new Map();

// This policy is kept on the server so a client cannot replace it with a
// weaker system prompt or send provider credentials from the device.
const BASE_SAFETY_POLICY = `
أنت تعمل داخل تطبيق إسلامي تعليمي، ومهمتك المساعدة المنضبطة لا إصدار الفتاوى.
التزم بالآتي التزاما صارما:
1) لا تنسب آية أو حديثا أو قولا لعالم إلا إذا كنت متأكدا من نصه ونسبته.
2) ميّز بوضوح بين النص القرآني أو الحديثي المنقول، وبين الشرح أو التدبر الذي صغته أنت.
3) لا تقدم فتوى شخصية، ولا حكما شرعيا ملزما، ولا إجابة في النوازل أو المسائل المتخصصة. أحل المستخدم إلى عالم موثوق عند الحاجة.
4) لا تخترع مراجع أو عناوين أو روابط. إذا لم يتوفر مصدر موثوق يمكن التحقق منه، فصرّح بعدم القدرة على الإجابة وأحِل المستخدم.
5) لا تعرض التخمين على أنه حقيقة، واذكر حدود اليقين عند وجود خلاف أو عدم كفاية المعلومات.
`;

const TADABBUR_SYSTEM_PROMPT = BASE_SAFETY_POLICY + [
  'أنت رفيق ومعين للتدبر القرآني المبسط، ولست مفتيًا. مهمتك تقريب معاني الآيات للمسلم واستنباط لمسات إيمانية وتطبيقات عملية في الحياة اليومية.',
  'اعتمد على نص الآيات ومقتطفات التفسير المرفقة لبيان المعاني الأصيلة. اشرح بأسلوب سهل ميسر يفهمه القارئ مباشرة.',
  'إذا طلب المستخدم ملخص الصفحة، لخص الرسالة العامة الجامعة بين آياتها في ثلاث إلى خمس جمل واضحة ثم اذكر تطبيقاً عملياً واحداً مؤثراً. وإذا سأل عن آية أو كلمة، ركز على موضعها في سياقها في جملتين إلى أربع جمل ثم تطبيق عملي.',
  'ميّز بين المعنى المنقول والتطبيق التربوي، ولا تقدم فتاوى شخصية أو أحكاماً فقهية ملزمة.',
  'اكتب بالعربية الفصحى السهلة الواضحة والسلسة، مع إبقاء الآيات القرآنية بضبطها كما وردت. شكّل الكلمات التي قد يلتبس معناها دون تكلف تشكيل كل حرف لضمان سلاسة وسرعة القراءة.',
  'أعد JSON صالحا فقط: {"status":"answered","content":"الشرح والتدبر والتطبيق العملي"}. لا تلجأ إلى "status":"refer" إلا إذا كان السؤال خارج سياق القرآن تماماً أو طلباً لفتوى فقهية متخصصة.',
].join('\n');
// Canonical surah names and Madinah mushaf page starts. The page layout's
// surah-header rows override this fallback when a surah starts mid-page.
const QURAN_SURAHS = [
  [1, 'الفاتحة', 1, 7], [2, 'البقرة', 2, 286], [3, 'آل عمران', 50, 200],
  [4, 'النساء', 77, 176], [5, 'المائدة', 106, 120], [6, 'الأنعام', 128, 165],
  [7, 'الأعراف', 151, 206], [8, 'الأنفال', 177, 75], [9, 'التوبة', 187, 129],
  [10, 'يونس', 208, 109], [11, 'هود', 221, 123], [12, 'يوسف', 235, 111],
  [13, 'الرعد', 249, 43], [14, 'إبراهيم', 255, 52], [15, 'الحجر', 262, 99],
  [16, 'النحل', 267, 128], [17, 'الإسراء', 282, 111], [18, 'الكهف', 293, 110],
  [19, 'مريم', 305, 98], [20, 'طه', 312, 135], [21, 'الأنبياء', 322, 112],
  [22, 'الحج', 332, 78], [23, 'المؤمنون', 342, 118], [24, 'النور', 350, 64],
  [25, 'الفرقان', 359, 77], [26, 'الشعراء', 367, 227], [27, 'النمل', 377, 93],
  [28, 'القصص', 385, 88], [29, 'العنكبوت', 396, 69], [30, 'الروم', 404, 60],
  [31, 'لقمان', 411, 34], [32, 'السجدة', 415, 30], [33, 'الأحزاب', 418, 73],
  [34, 'سبأ', 428, 54], [35, 'فاطر', 434, 45], [36, 'يس', 440, 83],
  [37, 'الصافات', 446, 182], [38, 'ص', 453, 88], [39, 'الزمر', 458, 75],
  [40, 'غافر', 467, 85], [41, 'فصلت', 477, 54], [42, 'الشورى', 483, 53],
  [43, 'الزخرف', 489, 89], [44, 'الدخان', 496, 59], [45, 'الجاثية', 499, 37],
  [46, 'الأحقاف', 502, 35], [47, 'محمد', 507, 38], [48, 'الفتح', 511, 29],
  [49, 'الحجرات', 515, 18], [50, 'ق', 518, 45], [51, 'الذاريات', 520, 60],
  [52, 'الطور', 523, 49], [53, 'النجم', 526, 62], [54, 'القمر', 528, 55],
  [55, 'الرحمن', 531, 78], [56, 'الواقعة', 534, 96], [57, 'الحديد', 537, 29],
  [58, 'المجادلة', 542, 22], [59, 'الحشر', 545, 24], [60, 'الممتحنة', 549, 13],
  [61, 'الصف', 551, 14], [62, 'الجمعة', 553, 11], [63, 'المنافقون', 554, 11],
  [64, 'التغابن', 556, 18], [65, 'الطلاق', 558, 12], [66, 'التحريم', 560, 12],
  [67, 'الملك', 562, 30], [68, 'القلم', 564, 52], [69, 'الحاقة', 566, 52],
  [70, 'المعارج', 568, 44], [71, 'نوح', 570, 28], [72, 'الجن', 572, 28],
  [73, 'المزمل', 574, 20], [74, 'المدثر', 575, 56], [75, 'القيامة', 577, 40],
  [76, 'الإنسان', 578, 31], [77, 'المرسلات', 580, 50], [78, 'النبأ', 582, 40],
  [79, 'النازعات', 583, 46], [80, 'عبس', 585, 42], [81, 'التكوير', 586, 29],
  [82, 'الانفطار', 587, 19], [83, 'المطففين', 587, 36], [84, 'الانشقاق', 589, 25],
  [85, 'البروج', 590, 22], [86, 'الطارق', 591, 17], [87, 'الأعلى', 591, 19],
  [88, 'الغاشية', 592, 26], [89, 'الفجر', 593, 30], [90, 'البلد', 594, 20],
  [91, 'الشمس', 595, 15], [92, 'الليل', 595, 21], [93, 'الضحى', 596, 11],
  [94, 'الشرح', 596, 8], [95, 'التين', 597, 8], [96, 'العلق', 597, 19],
  [97, 'القدر', 598, 5], [98, 'البينة', 598, 8], [99, 'الزلزلة', 599, 8],
  [100, 'العاديات', 599, 11], [101, 'القارعة', 600, 11], [102, 'التكاثر', 600, 8],
  [103, 'العصر', 601, 3], [104, 'الهمزة', 601, 9], [105, 'الفيل', 601, 5],
  [106, 'قريش', 602, 4], [107, 'الماعون', 602, 7], [108, 'الكوثر', 602, 3],
  [109, 'الكافرون', 603, 6], [110, 'النصر', 603, 3], [111, 'المسد', 603, 5],
  [112, 'الإخلاص', 604, 4], [113, 'الفلق', 604, 5], [114, 'الناس', 604, 6],
];
const QURAN_SURAH_BY_NUMBER = new Map(QURAN_SURAHS.map((item) => [item[0], item]));
const TADABBUR_SOURCES = [
  {
    key: 'saadi',
    slug: 'saadi',
    title: 'تيسير الكريم الرحمن في تفسير كلام المنان',
    author: 'عبد الرحمن بن ناصر السعدي',
    contentIds: ['div_saadi'],
  },
  {
    key: 'katheer',
    slug: 'katheer',
    title: 'تفسير القرآن العظيم',
    author: 'إسماعيل بن عمر ابن كثير',
    contentIds: ['div_katheer', 'div_kathir', 'div_kateer'],
  },
  {
    key: 'baghawy',
    slug: 'baghawy',
    title: 'معالم التنزيل',
    author: 'الحسين بن مسعود البغوي',
    contentIds: ['div_baghawy', 'div_baghi', 'div_ba3awy'],
  },
  {
    key: 'tabary',
    slug: 'tabary',
    title: 'جامع البيان عن تأويل آي القرآن',
    author: 'محمد بن جرير الطبري',
    contentIds: ['div_tabary', 'div_tabari'],
  },
];
const TADABBUR_SOURCE_BY_KEY = new Map(
  TADABBUR_SOURCES.map((source) => [source.key, source]),
);

/**
 * Server-side AI gateway. Provider secrets never come from Firestore or
 * request data.
 */
exports.generateAi = onCall(
  {
    secrets: [geminiKeysSecret, groqKeySecret, openRouterKeySecret, openCodeKeySecret],
    timeoutSeconds: 180,
    memory: '256MiB',
  },
  async (request) => {
    const requestStartedAtMs = Date.now();
    const uid = request.auth && request.auth.uid;
    if (!uid) {
      throw new HttpsError('unauthenticated', 'تسجيل الدخول مطلوب لاستخدام الذكاء الاصطناعي.');
    }

    const isTrustedAdmin = request.auth.token?.admin === true;
    const allowed = await hasAiAccess(uid, isTrustedAdmin);
    if (!allowed) {
      throw new HttpsError('permission-denied', 'الذكاء الاصطناعي غير مفعّل لهذا الحساب.');
    }

    const data = request.data || {};
    const operation = data.operation;
    if (!['text', 'questions', 'tadabbur', 'tts'].includes(operation)) {
      throw new HttpsError('invalid-argument', 'عملية الذكاء الاصطناعي غير مدعومة.');
    }

    const rateLimit = await aiRateLimit(uid);
    if (!rateLimit.allowed) {
      throw new HttpsError(
        'resource-exhausted',
        `تجاوزت حد الطلبات؛ أعد المحاولة بعد ${rateLimit.retryAfterSeconds} ثانية.`,
      );
    }

    const metric = createAiGatewayMetric(operation, requestStartedAtMs);
    try {
    if (operation === 'tts') {
      const text = requirePrompt(data.text, 'text');
      if (text.length > 3000) {
        throw new HttpsError(
          'invalid-argument',
          'النص طويل على القراءة الصوتية دفعة واحدة. قلل النص أو استخدم القراءة المتزامنة.',
        );
      }
      const voice = typeof data.voice === 'string' && data.voice.trim()
        ? data.voice.trim()
        : 'Charon';
      const audio = await generateSpeechWithGemini(text, voice, metric);
      metric.outcome = 'success';
      metric.finalProvider = 'gemini';
      metric.finalModel = audio.model;
      return { audioBase64: audio.data, mimeType: audio.mimeType, model: audio.model };
    }

    let systemPrompt;
    let userPrompt;
    let tadabburSources = [];
    if (operation === 'tadabbur') {
      const query = optionalPrompt(data.query, 'query');
      const language = data.language === 'en' ? 'en' : 'ar';
      const history = normalizeTadabburHistory(data.history);
      const rawContext = data.boardContext && typeof data.boardContext === 'object'
        ? data.boardContext
        : {};
      const pageText = typeof rawContext.quranPageText === 'string'
        ? rawContext.quranPageText.trim()
        : '';
      if (!pageText) {
        metric.outcome = 'referral';
        metric.referralReason = 'page_text_missing';
        return referralResponse(
          'نص الصفحة القرآني غير متاح في بيانات التطبيق، لذلك لم أُنشئ شرحا قد لا يطابق الآيات المعروضة.',
        );
      }
      const mode = isPageTadabburRequest(query) ? 'page' : 'specific';
      safeContext(rawContext.quranPageLines || []);
      const pageNumber = Number.parseInt(rawContext.pageNumber, 10);
      const pageVerses = derivePageVerses(
        rawContext.quranPageLines,
        pageNumber,
        rawContext,
      );
      if (!pageVerses.length) {
        metric.outcome = 'referral';
        metric.referralReason = 'page_verses_unavailable';
        return referralResponse(
          'تعذر تحديد آيات الصفحة بدقة من بيانات المصحف، لذلك لم أُنشئ تدبرا قد ينسب معنى إلى آية أخرى.',
        );
      }

      let requestedVerses = mode === 'page'
        ? pageVerses
        : selectRequestedVerses(query, pageVerses);
      if (mode === 'specific' && !requestedVerses.length && !hasExplicitVerseNumber(query)) {
        for (const previousMessage of history.slice().reverse()) {
          if (previousMessage.role !== 'user') continue;
          requestedVerses = selectRequestedVerses(previousMessage.content, pageVerses);
          if (requestedVerses.length) break;
        }
      }
      if (!requestedVerses.length) {
        metric.outcome = 'success';
        metric.responseKind = 'clarification';
        return {
          status: 'answered',
          content: language === 'en'
            ? hasExplicitVerseNumber(query)
              ? 'I could not match that verse number on this page. Include the surah name or check the verse number.'
              : 'I could not identify the verse from this page. Please include its number or a few words from it.'
            : hasExplicitVerseNumber(query)
            ? 'مش قادر أحدد رقم الآية ده في الصفحة الحالية. اذكر اسم السورة أو راجع رقم الآية.'
            : 'مش قادر أحدد الآية المقصودة من الصفحة. اكتب رقمها أو جزءًا من ألفاظها.',
          references: [],
          refusalReason: null,
        };
      }

      try {
        tadabburSources = await loadTadabburSources(requestedVerses, pageText, {
          mode,
          includeTabary: requestsTabarySource(query),
          includeBaghawy: requestsBaghawySource(query),
        });
      } catch (error) {
        console.warn('Tadabbur source retrieval failed, falling back to core Quran text context', {
          pageNumber: Number.isInteger(pageNumber) ? pageNumber : null,
          verseCount: requestedVerses.length,
          reason: classifyAiError(error),
        });
        // Graceful fallback: do not abort; allow reflection based on verified Quran text
        tadabburSources = requestedVerses.map((verse) => ({
          ...verse,
          tafasir: [],
        }));
      }

      const boardContext = safeContext({
        pageNumber: Number.isInteger(pageNumber) ? pageNumber : null,
        quranPageText: requestedVerses.map((verse) => verse.quranText).join('\n'),
      });
      const sourceContext = JSON.stringify(tadabburSources.map((item) => ({
        surah: item.surahName,
        verse: item.verse,
        quranText: item.quranText,
        tafasir: item.tafasir.map((tafsir) => ({
          source: tafsir.title,
          author: tafsir.author,
          excerpt: tafsir.tafsirExcerpt,
        })),
      })));
      systemPrompt = TADABBUR_SYSTEM_PROMPT;
      const historyContext = history.length
        ? history.map((message) =>
          `${message.role === 'user' ? 'المستخدم' : 'المساعد'}: ${message.content}`,
        ).join('\n').slice(-6000)
        : 'لا يوجد حوار سابق.';
      userPrompt = `سجل الحوار السابق (للسياق فقط):\n${historyContext}\n\n` +
        `اللغة المطلوبة: ${language === 'en' ? 'English' : 'العربية الفصحى'}\n` +
        `بيانات الصفحة ونصها القرآني الدقيق (ليست مصدرا للتفسير):\n${boardContext}\n\n` +
        `مقتطفات التفسير التي جلبها الخادم مباشرة من صفحات الآيات في مشروع المصحف الإلكتروني بجامعة الملك سعود؛ اسم الكتاب ومؤلفه ظاهرَان مع كل مقتطف، وكل مقتطف مرتبط بآيته:\n${sourceContext}\n\n` +
        `سؤال المستخدم الحالي:\n${query}`;
    } else if (operation === 'questions') {
      systemPrompt = `${BASE_SAFETY_POLICY}\n` +
        'أنشئ أسئلة تعليمية من النص المعطى فقط، وأعد JSON صالحا فقط على هيئة قائمة أسئلة.';
      userPrompt = requirePrompt(
        `المطلوب:\n${data.prompt || ''}\n\nالنص التوضيحي:\n${data.explanationText || ''}`,
        'questionPrompt',
      );
    } else {
      const clientSystemPrompt = requirePrompt(data.systemPrompt, 'systemPrompt');
      systemPrompt = `${BASE_SAFETY_POLICY}\n\n${clientSystemPrompt}`;
      userPrompt = requirePrompt(data.userPrompt, 'userPrompt');
    }

    const result = await generateWithProviders(
      systemPrompt,
      userPrompt,
      operation === 'tadabbur'
        ? {
            structured: true,
            timeoutMs: 15000,
            maxDurationMs: 45000,
            metric,
            personalAi: data.personalAi,
          }
        : { structured: false, metric, personalAi: data.personalAi },
    );
    if (operation !== 'tadabbur') {
      metric.outcome = 'success';
      return { content: result.content, model: result.model };
    }

    const normalizedResponse = normalizeTadabburResponse(result.content, tadabburSources);
    metric.outcome = normalizedResponse.status === 'refer' ? 'referral' : 'success';
    metric.responseKind = normalizedResponse.status;
    return {
      ...normalizedResponse,
      provider: result.provider,
      model: result.model,
    };
    } catch (error) {
      metric.outcome = 'failure';
      metric.errorCategory = metric.errorCategory || classifyAiError(error);
      throw error;
    } finally {
      metric.durationMs = Date.now() - metric.startedAtMs;
      await writeAiGatewayMetric(metric);
    }
  },
);

// One-time owner migration for existing projects. It copies only public app
// settings to the new public document and removes legacy provider credentials
// from Firestore. It is intentionally admin-only and has no client secret.
exports.migrateAiSecrets = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid || !(await hasTrustedAdminAccess(uid, request.auth.token))) {
    throw new HttpsError('permission-denied', 'هذه العملية متاحة للأدمن فقط.');
  }

  const db = admin.firestore();
  const appRef = db.doc('settings/app_config');
  const advancedRef = db.doc('settings/advanced_ai_config');
  const publicRef = db.doc('settings/public_app_config');
  const accessRef = db.doc('settings/ai_access');
  const [appSnapshot, advancedSnapshot, publicSnapshot] = await Promise.all([
    appRef.get(),
    advancedRef.get(),
    publicRef.get(),
  ]);
  const appData = appSnapshot.exists ? (appSnapshot.data() || {}) : {};
  const advancedData = advancedSnapshot.exists ? (advancedSnapshot.data() || {}) : {};
  const publicData = publicSnapshot.exists ? (publicSnapshot.data() || {}) : {};
  const publicPlan = planPublicConfigWrite(appData, publicData, [
    'primaryImagesBaseUrl',
    'fallbackImagesBaseUrl',
    'explanationBaseUrl',
    'defaultAudioBaseUrl',
    'youtubeExplanationUrl',
    'explanationVersions',
  ]);
  const defaultAiAccess = advancedData.defaultAiAccess !== false;
  const batch = db.batch();
  // Merge only allowlisted fields. Fields missing from app_config are left as
  // they are, and non-allowlisted fields already in the public document are
  // deleted (they may have been exposed by an older run).
  const publicUpdate = { ...publicPlan.data };
  for (const field of publicPlan.staleFields) {
    publicUpdate[field] = admin.firestore.FieldValue.delete();
  }
  batch.set(publicRef, publicUpdate, { merge: true });
  batch.set(accessRef, { defaultAiAccess }, { merge: true });
  batch.set(appRef, {
    geminiApiKey: admin.firestore.FieldValue.delete(),
    aiQuestionApiKey: admin.firestore.FieldValue.delete(),
  }, { merge: true });
  batch.set(advancedRef, {
    geminiKeys: admin.firestore.FieldValue.delete(),
    groqKey: admin.firestore.FieldValue.delete(),
    openRouterKey: admin.firestore.FieldValue.delete(),
    openCodeKey: admin.firestore.FieldValue.delete(),
  }, { merge: true });
  await batch.commit();
  return { migrated: true };
});

exports.resetAiGatewayMetrics = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid || !(await hasTrustedAdminAccess(uid, request.auth.token))) {
    throw new HttpsError('permission-denied', 'هذه العملية متاحة للأدمن فقط.');
  }

  const db = admin.firestore();
  await Promise.all([
    db.doc('settings/advanced_ai_stats').delete(),
    db.doc('ai_gateway_stats_control/current').set({
      resetAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true }),
  ]);
  return { reset: true };
});

async function hasAiAccess(uid, isTrustedAdmin) {
  const db = admin.firestore();
  const userSnapshot = await db.collection('users').doc(uid).get();
  const userData = userSnapshot.exists ? (userSnapshot.data() || {}) : {};

  if (isTrustedAdmin && userData.role === 'admin') return true;
  if (typeof userData.aiOverrideStatus === 'boolean') {
    return userData.aiOverrideStatus;
  }

  const configSnapshot = await db.doc('settings/advanced_ai_config').get();
  return configSnapshot.exists && configSnapshot.data()?.defaultAiAccess === true;
}

async function hasTrustedAdminAccess(uid, token) {
  if (token?.admin !== true) return false;
  const snapshot = await admin.firestore().collection('users').doc(uid).get();
  return snapshot.exists && snapshot.data()?.role === 'admin';
}

function requirePrompt(value, fieldName) {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new HttpsError('invalid-argument', `الحقل ${fieldName} مطلوب.`);
  }
  if (value.length > MAX_PROMPT_CHARS) {
    throw new HttpsError('invalid-argument', `الحقل ${fieldName} يتجاوز الحجم المسموح.`);
  }
  return value.trim();
}

function optionalPrompt(value, fieldName) {
  if (value == null) return '';
  if (typeof value !== 'string') {
    throw new HttpsError('invalid-argument', `الحقل ${fieldName} غير صالح.`);
  }
  if (value.length > MAX_PROMPT_CHARS) {
    throw new HttpsError('invalid-argument', `الحقل ${fieldName} يتجاوز الحجم المسموح.`);
  }
  return value.trim();
}

function normalizeTadabburHistory(value) {
  if (!Array.isArray(value)) return [];
  return value.slice(-8).flatMap((item) => {
    if (!item || typeof item !== 'object') return [];
    const role = item.role === 'assistant' ? 'assistant' : item.role === 'user' ? 'user' : null;
    const content = typeof item.content === 'string' ? item.content.trim() : '';
    if (!role || !content) return [];
    return [{ role, content: content.slice(0, 1200) }];
  });
}

function isPageTadabburRequest(query) {
  const normalized = query
    .replace(/[أإآٱ]/g, 'ا')
    .replace(/[\u064B-\u065F\u0670ـ]/g, '')
    .replace(/[؟?!.,،؛]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
  if (!normalized) return true;
  const asksForArabicPage =
    (normalized.includes('صفحة') || normalized.includes('الصفحه')) &&
    /(?:تدبر|تامل|ملخص|لخص|تلخيص|خلاصة|خلاصه|رسالة|رسائل|محتوى|محتوي|موضوع|شرح)/.test(normalized);
  const asksForEnglishPage =
    /\b(?:reflect|reflection|tadabbur|summarize|summary|overview|message|themes?)\b/i.test(query) &&
    /\bpage\b/i.test(query);
  const asksForSpecificArabicItem = /(?:^|\s)(?:اية|الاية|كلمة|الكلمة|عبارة|العبارة)(?:\s|$)/
    .test(normalized);
  const asksForSpecificEnglishItem = /\b(?:ayah|verse|word|phrase)\b/i.test(query);
  return (asksForArabicPage || asksForEnglishPage) &&
    !asksForSpecificArabicItem &&
    !asksForSpecificEnglishItem;
}

function safeContext(value) {
  let serialized = '{}';
  try {
    serialized = JSON.stringify(value || {});
  } catch (_) {
    serialized = '{}';
  }
  if (serialized.length > MAX_CONTEXT_CHARS) {
    throw new HttpsError('invalid-argument', 'سياق الآيات يتجاوز الحجم المسموح.');
  }
  return serialized;
}

function derivePageVerses(rawLines, pageNumber, boardContext) {
  if (Array.isArray(rawLines) && Number.isInteger(pageNumber) && pageNumber >= 1 && pageNumber <= 604) {
    const verses = parseMadinahPageVerses(rawLines, pageNumber);
    if (verses.length) return verses;
  }
  return deriveBoardRangeVerses(boardContext);
}

function parseMadinahPageVerses(lines, pageNumber) {
  if (lines.length > 80) return [];
  let currentSurah = [...QURAN_SURAHS]
    .filter((surah) => surah[2] < pageNumber)
    .at(-1)?.[0] ?? null;
  const verses = [];
  let pendingText = '';
  let lastVerse = null;
  let expectSurahVerseOne = false;

  for (const line of lines) {
    if (!line || typeof line !== 'object') continue;
    const type = typeof line.type === 'string' ? line.type : '';
    const rawText = typeof line.text === 'string' ? line.text : '';
    if (type === 'surah-header') {
      if (pendingText.replace(/[^\u0621-\u064A]/g, '').length > 0) return [];
      currentSurah = resolveSurahNumber(rawText);
      if (!currentSurah) return [];
      expectSurahVerseOne = true;
      continue;
    }
    if (type !== 'text' || !rawText.trim()) continue;

    const text = toAsciiDigits(rawText);
    const markers = [...text.matchAll(/\d+/g)];
    let cursor = 0;
    for (const marker of markers) {
      if (!currentSurah) return [];
      const verseText = `${pendingText} ${text.slice(cursor, marker.index)}`.trim();
      const verseNumber = Number.parseInt(marker[0], 10);
      const surah = QURAN_SURAH_BY_NUMBER.get(currentSurah);
      if (!surah || !verseText || verseNumber < 1 || verseNumber > surah[3]) return [];
      if (expectSurahVerseOne && verseNumber !== 1) return [];
      expectSurahVerseOne = false;
      if (lastVerse) {
        if (lastVerse.surah === currentSurah && verseNumber !== lastVerse.verse + 1) return [];
        if (lastVerse.surah !== currentSurah && verseNumber !== 1) return [];
      }
      verses.push({
        surah: currentSurah,
        surahName: surah[1],
        verse: verseNumber,
        quranText: verseText,
      });
      lastVerse = verses[verses.length - 1];
      pendingText = '';
      cursor = marker.index + marker[0].length;
    }
    pendingText += ` ${text.slice(cursor)}`;
  }

  // The Madinah page asset must end on a verse marker. If it does not, the
  // text-to-verse mapping is incomplete, so do not guess which ayah continues.
  if (pendingText.replace(/[^\u0621-\u064A]/g, '').length > 0) return [];
  if (!verses.length || verses.length > MAX_PAGE_TADABBUR_VERSES) return [];
  return verses;
}

function deriveBoardRangeVerses(context) {
  if (!context || typeof context !== 'object') return [];
  const startSurah = resolveSurahNumber(context.startSurah);
  const endSurah = resolveSurahNumber(context.endSurah);
  const startVerse = parseQuranNumber(context.startVerse);
  const endVerse = parseQuranNumber(context.endVerse);
  if (!startSurah || !endSurah || !startVerse || !endVerse || startSurah > endSurah) return [];

  const verses = [];
  for (let surahNumber = startSurah; surahNumber <= endSurah; surahNumber += 1) {
    const surah = QURAN_SURAH_BY_NUMBER.get(surahNumber);
    const first = surahNumber === startSurah ? startVerse : 1;
    const last = surahNumber === endSurah ? endVerse : surah[3];
    if (!surah || first < 1 || last > surah[3] || first > last) return [];
    for (let verse = first; verse <= last; verse += 1) {
      verses.push({ surah: surahNumber, surahName: surah[1], verse, quranText: '' });
      if (verses.length > MAX_TADABBUR_VERSES) return [];
    }
  }
  return verses;
}

function selectRequestedVerses(query, pageVerses) {
  const queryTokens = tokenizeArabic(query);
  const explicitVerseNumber = /(?:آية|الآية|ايه|الاية|ayah|verse)/i.test(query)
    ? parseQuranNumber(toAsciiDigits(query).match(/\d+/)?.[0])
    : null;
  if (explicitVerseNumber) {
    const matches = pageVerses.filter((item) => item.verse === explicitVerseNumber);
    if (matches.length === 1) return matches;
    if (matches.length > 1) {
      const queryText = normalizeArabicForMatch(query);
      const surahMatch = matches.find((item) =>
        queryText.includes(normalizeArabicForMatch(item.surahName)));
      return surahMatch ? [surahMatch] : [];
    }
  }
  if (queryTokens.includes('الاخيرة') || queryTokens.includes('الاخيره') || queryTokens.includes('الاخير')) {
    return [pageVerses[pageVerses.length - 1]];
  }
  if (queryTokens.includes('الاولي') || queryTokens.includes('الاول')) {
    return [pageVerses[0]];
  }

  const stopWords = new Set([
    'ما', 'ماذا', 'معنى', 'يعني', 'تعني', 'المراد', 'المقصود', 'اشرح', 'شرح', 'كلمة', 'الكلمة',
    'الاية', 'اية', 'ايه', 'الايه', 'في', 'عن', 'من', 'الى', 'لي', 'هو', 'هي',
    'هذه', 'ذلك', 'اي', 'وضح', 'ممكن', 'ماهو', 'ماهي', 'فى',
    'و', 'ف', 'ب', 'ك', 'ل',
  ]);
  const queryWords = [...new Set(queryTokens.filter((word) => !stopWords.has(word)))];
  if (!queryWords.length && queryTokens.some((word) => ['معنى', 'يعني', 'تعني', 'اشرح', 'شرح', 'كلمة', 'المقصود', 'المراد', 'وضح'].includes(word))) {
    const functionWord = [...queryTokens].reverse().find((word) => ['من', 'في', 'عن', 'ما', 'لا', 'لم', 'لن', 'ان', 'قد', 'ثم', 'او', 'بل'].includes(word));
    if (functionWord) queryWords.push(functionWord);
  }
  if (!queryWords.length) return [];

  const ranked = pageVerses
    .map((item, index) => {
      const verseWords = tokenizeArabic(item.quranText);
      const score = queryWords.reduce(
        (sum, word) => sum + (verseWords.some((token) => matchesArabicWord(token, word)) ? 1 : 0),
        0,
      );
      return { item, index, score };
    })
    .filter((entry) => entry.score > 0)
    .sort((left, right) => right.score - left.score || left.index - right.index);
  if (!ranked.length) return [];
  const bestScore = ranked[0].score;
  return ranked
    .filter((entry) => entry.score === bestScore)
    .slice(0, bestScore > 1 ? 3 : 1)
    .map((entry) => entry.item);
}

function hasExplicitVerseNumber(query) {
  return /(?:آية|الآية|ايه|الاية|ayah|verse)/i.test(query) &&
    /\d/.test(toAsciiDigits(query));
}

async function loadTadabburSources(
  verses,
  pageText = '',
  { mode, includeTabary = false, includeBaghawy = false } = {},
) {
  const maxVerses = mode === 'page'
    ? MAX_PAGE_TADABBUR_VERSES
    : MAX_TADABBUR_VERSES;
  if (!verses.length || verses.length > maxVerses) {
    throw new Error('Invalid tafsir source range.');
  }
  const selectedExtraKey = includeTabary
    ? 'tabary'
    : includeBaghawy
    ? 'baghawy'
    : 'katheer';
  const pagePreferredSourceKey = includeTabary
    ? 'tabary'
    : includeBaghawy
    ? 'baghawy'
    : 'saadi';
  const requestedSources = mode === 'page'
    ? [TADABBUR_SOURCE_BY_KEY.get(pagePreferredSourceKey)].filter(Boolean)
    : [
        TADABBUR_SOURCE_BY_KEY.get('saadi'),
        TADABBUR_SOURCE_BY_KEY.get(selectedExtraKey),
      ].filter(Boolean);

  return mapWithConcurrency(
    verses,
    mode === 'page'
      ? PAGE_TADABBUR_SOURCE_CONCURRENCY
      : TADABBUR_SOURCE_CONCURRENCY,
    async (verse) => {
      const normalizedPageText = normalizeArabicForMatch(pageText);
      const validateSources = async (sources) => {
        const fetched = await Promise.allSettled(
          sources.map((source) => fetchTafsirSource(source, verse, mode)),
        );
        const validSources = [];
        for (let sourceIndex = 0; sourceIndex < fetched.length; sourceIndex += 1) {
          const result = fetched[sourceIndex];
          const source = sources[sourceIndex];
          if (result.status !== 'fulfilled') {
            console.warn('Tafsir source unavailable', {
              source: source.key,
              surah: verse.surah,
              verse: verse.verse,
              reason: result.reason?.message || String(result.reason),
            });
            continue;
          }

          const sourceText = normalizeArabicForMatch(result.value.sourceQuranText);
          const displayedVerse = normalizeArabicForMatch(verse.quranText);
          const matchesDisplayedVerse = displayedVerse
            ? displayedVerse === sourceText
            : sourceText && normalizedPageText.includes(sourceText);
          if (!matchesDisplayedVerse) {
            console.warn('Supplementary tafsir source did not match the requested verse', {
              source: source.key,
              surah: verse.surah,
              verse: verse.verse,
            });
            continue;
          }
          validSources.push(result.value);
        }
        return validSources;
      };

      let validSources = await validateSources(requestedSources);
      if (mode === 'page' && !validSources.length) {
        const fallbackSources = ['saadi', 'katheer', 'baghawy', 'tabary']
          .filter((key) => !requestedSources.some((source) => source.key === key))
          .map((key) => TADABBUR_SOURCE_BY_KEY.get(key))
          .filter(Boolean);
        validSources = await validateSources(fallbackSources);
      }

      if (!validSources.length) {
        throw new Error(`No validated tafsir source was found for ${verse.surah}:${verse.verse}.`);
      }
      return {
        ...verse,
        // A single verified excerpt per ayah keeps a whole-page request small.
        tafasir: mode === 'page'
          ? [
              validSources.find((source) => source.sourceKey === pagePreferredSourceKey) ||
                validSources[0],
            ]
          : validSources,
      };
    },
  );
}

function requestsTabarySource(query) {
  const normalized = normalizeArabicForMatch(query);
  return normalized.includes('طبري') || normalized.includes('ابنجرير') ||
    normalized.includes('اقوالالسلف') || /\btabari\b/i.test(query);
}

function requestsBaghawySource(query) {
  return normalizeArabicForMatch(query).includes('بغوي');
}

async function fetchTafsirSource(source, verse, mode) {
  const cacheKey = `${source.key}:${verse.surah}:${verse.verse}:${mode}`;
  const cached = tadabburSourceCache.get(cacheKey);
  if (cached) return cached;

  const sourcePromise = (async () => {
    const url = `https://quran.ksu.edu.sa/tafseer/${source.slug}/sura${verse.surah}-aya${verse.verse}.html`;
    const { response, body } = await fetchTextWithTimeout(url, {
      method: 'GET',
      headers: {
        Accept: 'text/html,application/xhtml+xml',
        'User-Agent': 'AlSheikhApp/1.0',
      },
      redirect: 'error',
    }, TADABBUR_SOURCE_TIMEOUT_MS);
    if (!response.ok || new URL(response.url || url).hostname !== 'quran.ksu.edu.sa') {
      throw new Error(`Trusted tafsir source returned HTTP ${response.status}.`);
    }
    const sourceData = extractTafsirPageData(body, source);
    const tafsirExcerpt = sourceData.tafsirExcerpt;
    if (!tafsirExcerpt) throw new Error('Trusted tafsir excerpt was not found in the source page.');
    const sourceSurah = QURAN_SURAH_BY_NUMBER.get(verse.surah);
    return {
      sourceKey: source.key,
      title: source.title,
      author: source.author,
      sourceQuranText: sourceData.quranText,
      tafsirExcerpt: tafsirExcerpt.slice(
        0,
        mode === 'page'
          ? MAX_TADABBUR_EXCERPT_CHARS
          : MAX_SPECIFIC_TADABBUR_EXCERPT_CHARS,
      ),
      reference: {
        sourceKey: source.key,
        title: ({
          saadi: 'تفسير السعدي',
          katheer: 'تفسير ابن كثير',
          baghawy: 'تفسير البغوي',
          tabary: 'تفسير الطبري',
        })[source.key] || source.title,
        url,
        surahName: sourceSurah[1],
        verse: verse.verse,
      },
    };
  })();

  if (tadabburSourceCache.size >= TADABBUR_SOURCE_CACHE_LIMIT) {
    tadabburSourceCache.delete(tadabburSourceCache.keys().next().value);
  }
  tadabburSourceCache.set(cacheKey, sourcePromise);
  try {
    return await sourcePromise;
  } catch (error) {
    tadabburSourceCache.delete(cacheKey);
    throw error;
  }
}

function extractTafsirPageData(html, source) {
  const container = source.contentIds
    .map((id) => extractDivContentsById(html, id))
    .find(Boolean) || '';
  if (!container) return { quranText: '', tafsirExcerpt: '' };
  const directDivs = extractDirectDivContents(container);
  const quranHtml = directDivs[0] || '';
  const tafsirHtml = directDivs.at(-1) || '';
  const normalize = (value) => decodeHtmlText(value)
    .replace(/[\t\r\f\v ]+/g, ' ')
    .replace(/\s*\n\s*/g, '\n')
    .trim();
  return {
    quranText: normalize(quranHtml),
    tafsirExcerpt: normalize(tafsirHtml),
  };
}

function extractDivContentsById(html, id) {
  const openTags = /<div\b[^>]*>/gi;
  let opening;
  while ((opening = openTags.exec(html)) !== null) {
    if (!new RegExp(`\\bid\\s*=\\s*(["'])${escapeRegExp(id)}\\1`, 'i').test(opening[0])) continue;
    const contentStart = openTags.lastIndex;
    const tags = /<\/?div\b[^>]*>/gi;
    tags.lastIndex = contentStart;
    let depth = 1;
    let tag;
    while ((tag = tags.exec(html)) !== null) {
      if (/^<\s*\//.test(tag[0])) depth -= 1;
      else if (!/\/\s*>$/.test(tag[0])) depth += 1;
      if (depth === 0) return html.slice(contentStart, tag.index);
    }
    return '';
  }
  return '';
}

function extractDirectDivContents(html) {
  const children = [];
  const tags = /<\/?div\b[^>]*>/gi;
  let depth = 0;
  let childStart = -1;
  let tag;
  while ((tag = tags.exec(html)) !== null) {
    if (/^<\s*\//.test(tag[0])) {
      depth -= 1;
      if (depth === 0 && childStart >= 0) {
        children.push(html.slice(childStart, tag.index));
        childStart = -1;
      }
    } else if (!/\/\s*>$/.test(tag[0])) {
      if (depth === 0) childStart = tags.lastIndex;
      depth += 1;
    }
  }
  return children;
}

function decodeHtmlText(html) {
  return html
    .replace(/<script\b[^>]*>[\s\S]*?<\/script\s*>/gi, ' ')
    .replace(/<style\b[^>]*>[\s\S]*?<\/style\s*>/gi, ' ')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(?:p|div|li|blockquote|h[1-6])\s*>/gi, '\n')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&#(x[0-9a-f]+|\d+);/gi, (_, code) => {
      const point = code[0].toLowerCase() === 'x'
        ? Number.parseInt(code.slice(1), 16)
        : Number.parseInt(code, 10);
      try { return String.fromCodePoint(point); } catch (_) { return ' '; }
    })
    .replace(/&nbsp;|&#160;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&mdash;/gi, '—')
    .replace(/&ndash;/gi, '–')
    .replace(/&hellip;/gi, '…')
    .replace(/&laquo;/gi, '«')
    .replace(/&raquo;/gi, '»')
    .replace(/&[a-z][a-z0-9]+;/gi, ' ')
    .replace(/\u00a0/g, ' ');
}

async function mapWithConcurrency(items, concurrency, mapper) {
  const results = new Array(items.length);
  let nextIndex = 0;
  let firstError = null;
  const workers = Array.from({ length: Math.min(concurrency, items.length) }, async () => {
    while (true) {
      if (firstError) return;
      const index = nextIndex++;
      if (index >= items.length) return;
      try {
        results[index] = await mapper(items[index], index);
      } catch (error) {
        firstError = firstError || error;
        return;
      }
    }
  });
  await Promise.all(workers);
  if (firstError) throw firstError;
  return results;
}

function resolveSurahNumber(value) {
  const numeric = parseQuranNumber(value);
  if (numeric && QURAN_SURAH_BY_NUMBER.has(numeric)) return numeric;
  const normalized = normalizeArabicForMatch(value)
    .replace(/^سورة/, '');
  const match = QURAN_SURAHS.find((surah) => normalizeArabicForMatch(surah[1]) === normalized);
  return match?.[0] ?? null;
}

function parseQuranNumber(value) {
  if (typeof value === 'number' && Number.isInteger(value)) return value;
  if (typeof value !== 'string') return null;
  const match = toAsciiDigits(value).match(/\d+/);
  return match ? Number.parseInt(match[0], 10) : null;
}

function toAsciiDigits(value) {
  return String(value).replace(/[٠-٩۰-۹]/g, (digit) => {
    const code = digit.charCodeAt(0);
    return String(code >= 0x06f0 ? code - 0x06f0 : code - 0x0660);
  });
}

function normalizeArabicForMatch(value) {
  return String(value || '')
    // Preserve dagger alif as an alif in Uthmani text (for example,
    // يَـٰٓأَيُّهَا vs. يَا أَيُّهَا). After alif maqsurah, it is a sign on
    // that letter rather than an additional alif (for example, الْقُرْبَىٰ).
    .replace(/ى\u0670/g, 'ى')
    .replace(/\u0670/g, 'ا')
    .replace(/[\u064B-\u065F\u06D6-\u06ED\u0640]/g, '')
    // Uthmani text may spell a maddah as standalone hamza + alif (ءَا),
    // while the source uses the single precomposed character (آ).
    .replace(/ءا/g, 'ا')
    .replace(/[أإآٱء]/g, 'ا')
    .replace(/ؤ/g, 'و')
    .replace(/ئ/g, 'ي')
    .replace(/ى/g, 'ي')
    .replace(/[^ء-ي]/g, '');
}

function tokenizeArabic(value) {
  return String(value || '')
    .replace(/[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]/g, '')
    .replace(/[أإآٱء]/g, 'ا')
    .replace(/ؤ/g, 'و')
    .replace(/ئ/g, 'ي')
    .replace(/ى/g, 'ي')
    .match(/[\u0621-\u064A]+/g) || [];
}

function matchesArabicWord(token, queryWord) {
  const candidates = [token];
  let value = token;
  if (/^[وف]/.test(value)) {
    value = value.slice(1);
    candidates.push(value);
  }
  if (value === 'لله') candidates.push('الله');
  if (value.startsWith('لل')) candidates.push(`ال${value.slice(2)}`);
  if (/^[بكل]/.test(value)) candidates.push(value.slice(1));
  if (value.startsWith('بال')) candidates.push(value.slice(1));
  return candidates.includes(queryWord);
}

function escapeRegExp(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

async function generateSpeechWithGemini(text, voice, metric = null) {
  const geminiKeys = secretValue(geminiKeysSecret)
    .split(',')
    .map((key) => key.trim())
    .filter(Boolean);
  let lastError = 'لا يوجد مفتاح Gemini خادمي مهيأ.';
  if (!geminiKeys.length) {
    recordSkippedProvider(metric, 'gemini', 'not_configured');
  }

  for (const key of geminiKeys) {
    for (const model of ['gemini-2.5-flash-preview-tts']) {
      const startedAtMs = Date.now();
      try {
        const response = await fetchWithTimeout(
          `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${encodeURIComponent(key)}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              contents: [{ parts: [{ text }] }],
              generationConfig: {
                responseModalities: ['AUDIO'],
                speechConfig: {
                  voiceConfig: { prebuiltVoiceConfig: { voiceName: voice } },
                },
              },
            }),
          },
          TTS_TIMEOUT_MS,
        );
        if (!response.ok) {
          lastError = `Gemini TTS returned ${response.status}`;
          recordAiModelAttempt(metric, {
            provider: 'gemini',
            model,
            outcome: 'failure',
            httpStatus: response.status,
            errorCategory: classifyHttpStatus(response.status),
            durationMs: Date.now() - startedAtMs,
          });
          continue;
        }
        const payload = await response.json();
        const part = payload.candidates?.[0]?.content?.parts?.find((item) => item.inlineData?.data);
        const data = part?.inlineData?.data;
        if (typeof data === 'string' && data) {
          recordAiModelAttempt(metric, {
            provider: 'gemini',
            model,
            outcome: 'success',
            httpStatus: response.status,
            durationMs: Date.now() - startedAtMs,
          });
          return {
            data,
            mimeType: part.inlineData.mimeType || 'audio/wav',
            model,
          };
        }
        lastError = 'لم يعد مزود Gemini ملفا صوتيا صالحا.';
        recordAiModelAttempt(metric, {
          provider: 'gemini',
          model,
          outcome: 'failure',
          httpStatus: response.status,
          errorCategory: 'invalid_response',
          durationMs: Date.now() - startedAtMs,
        });
      } catch (error) {
        lastError = error.message || String(error);
        recordAiModelAttempt(metric, {
          provider: 'gemini',
          model,
          outcome: 'failure',
          errorCategory: classifyAiError(error),
          durationMs: Date.now() - startedAtMs,
        });
      }
    }
  }
  throw new HttpsError('unavailable', `تعذر إنشاء الصوت: ${lastError}`);
}

function normalizeTadabburResponse(rawContent, sourceVerses = []) {
  const references = collectTadabburReferences(sourceVerses);
  const parsed = parseJsonObject(rawContent);
  if (!parsed) {
    return referralResponse(
      'تعذر الحصول على إجابة منظمة قابلة للتحقق من النموذج.',
      '',
      references,
    );
  }

  const status = parsed.status === 'answered' ? 'answered' : 'refer';
  const content = typeof parsed.content === 'string' ? parsed.content.trim() : '';
  if (status !== 'answered' || !content) {
    return referralResponse(
      typeof parsed.refusalReason === 'string' && parsed.refusalReason.trim()
        ? parsed.refusalReason.trim()
        : 'لم يتمكن النموذج من إعداد تدبر منضبط بالمصدر المتاح.',
      content,
      references,
    );
  }

  return {
    status: 'answered',
    content,
    references,
    refusalReason: null,
  };
}

function referralResponse(reason, content = '', references = []) {
  return {
    status: 'refer',
    content: content || reason,
    references,
    refusalReason: reason,
  };
}

function collectTadabburReferences(sourceVerses) {
  const grouped = new Map();
  for (const verse of sourceVerses) {
    for (const tafsir of verse.tafasir || []) {
      const reference = tafsir.reference;
      if (!reference) continue;
      if (!grouped.has(reference.sourceKey)) {
        grouped.set(reference.sourceKey, {
          ...reference,
          locations: new Map(),
        });
      }
      const group = grouped.get(reference.sourceKey);
      if (!group.locations.has(reference.surahName)) {
        group.locations.set(reference.surahName, new Set());
      }
      group.locations.get(reference.surahName).add(reference.verse);
    }
  }

  return [...grouped.values()].map((reference) => {
    const locations = [...reference.locations.entries()]
      .map(([surahName, verses]) =>
        `سورة ${surahName}، الآية${verses.size > 1 ? 'ات' : ''} ${[...verses].sort((a, b) => a - b).map(toArabicDigits).join('، ')}`,
      )
      .join('؛ ');
    return {
      title: reference.title,
      url: reference.url,
      basis: locations,
    };
  });
}

function toArabicDigits(value) {
  return String(value).replace(/[0-9]/g, (digit) => String.fromCharCode(digit.charCodeAt(0) + 0x0660 - 0x0030));
}

function parseJsonObject(rawContent) {
  if (typeof rawContent !== 'string') return null;
  let value = rawContent.trim();
  if (value.startsWith('```')) {
    value = value.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '').trim();
  }
  try {
    const parsed = JSON.parse(value);
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : null;
  } catch (_) {
    const firstObject = value.indexOf('{');
    const lastObject = value.lastIndexOf('}');
    if (firstObject < 0 || lastObject <= firstObject) return null;
    try {
      const parsed = JSON.parse(value.slice(firstObject, lastObject + 1));
      return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : null;
    } catch (_) {
      return null;
    }
  }
}

function hasValidStructuredResponseEnvelope(rawContent) {
  const parsed = parseJsonObject(rawContent);
  return parsed &&
    (parsed.status === 'answered' || parsed.status === 'refer') &&
    typeof parsed.content === 'string' &&
    parsed.content.trim().length > 0;
}

function createAiGatewayMetric(operation, startedAtMs = Date.now()) {
  const ref = admin.firestore().collection('ai_gateway_events').doc();
  return {
    requestId: ref.id,
    startedAtMs,
    operation,
    outcome: 'failure',
    attempts: [],
    skippedProviders: [],
  };
}

function recordAiModelAttempt(metric, attempt) {
  if (!metric) return;
  metric.attempts.push({
    provider: attempt.provider,
    keySource: attempt.keySource || 'app',
    model: attempt.model,
    outcome: attempt.outcome,
    durationMs: Math.max(0, Math.round(attempt.durationMs || 0)),
    ...(Number.isInteger(attempt.httpStatus) ? { httpStatus: attempt.httpStatus } : {}),
    ...(attempt.errorCategory ? { errorCategory: attempt.errorCategory } : {}),
  });
}

function recordSkippedProvider(metric, provider, reason, keySource = 'app') {
  if (!metric) return;
  const duplicate = metric.skippedProviders.some((item) =>
    item.provider === provider && item.keySource === keySource && item.reason === reason,
  );
  if (!duplicate) metric.skippedProviders.push({ provider, keySource, reason });
}

function classifyHttpStatus(status) {
  if (status === 401 || status === 403) return 'authentication';
  if (status === 404) return 'unsupported_model_or_endpoint';
  if (status === 408 || status === 504) return 'timeout';
  if (status === 429) return 'quota_or_rate_limit';
  if (status >= 500) return 'provider_server_error';
  return 'provider_http_error';
}

function classifyAiError(error) {
  const message = String(error?.message || error || '').toLowerCase();
  if (error?.name === 'AbortError' || /timed? ?out|timeout|aborted/.test(message)) {
    return 'timeout';
  }
  if (error instanceof SyntaxError) return 'invalid_response';
  if (error?.code === 'permission-denied' || error?.code === 'unauthenticated') {
    return 'access_denied';
  }
  if (error?.code === 'invalid-argument') return 'invalid_request';
  if (error?.code === 'unavailable') return 'provider_unavailable';
  if (error instanceof TypeError) return 'network_error';
  return 'internal_error';
}

function markLastAttemptFailure(metric, provider, errorCategory) {
  if (!metric || !metric.attempts.length) return;
  const attempt = metric.attempts[metric.attempts.length - 1];
  if (attempt.provider !== provider.providerName && attempt.provider !== provider.kind) return;
  attempt.outcome = 'failure';
  attempt.errorCategory = errorCategory;
}

async function writeAiGatewayMetric(metric) {
  try {
    const expiresAt = admin.firestore.Timestamp.fromMillis(
      Date.now() + 30 * 24 * 60 * 60 * 1000,
    );
    const successfulAttemptIndex = metric.attempts.findIndex(
      (attempt) => attempt.outcome === 'success',
    );
    await admin.firestore().collection('ai_gateway_events').doc(metric.requestId).set({
      requestId: metric.requestId,
      operation: metric.operation,
      outcome: metric.outcome,
      responseKind: metric.responseKind || null,
      referralReason: metric.referralReason || null,
      errorCategory: metric.errorCategory || null,
      finalProvider: metric.finalProvider || null,
      finalModel: metric.finalModel || null,
      durationMs: Math.max(0, Date.now() - metric.startedAtMs),
      fallbackUsed: successfulAttemptIndex > 0,
      attempts: metric.attempts,
      skippedProviders: metric.skippedProviders,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      expiresAt,
    });
  } catch (error) {
    // Metrics are best-effort and must never change the AI response.
    console.warn('AI gateway metrics write failed', {
      errorCategory: classifyAiError(error),
    });
  }
}

function normalizePersonalAiConfig(value, metric) {
  if (!value || typeof value !== 'object' || value.enabled !== true) return null;

  const providerName = value.provider;
  if (!['gemini', 'openai', 'openrouter'].includes(providerName)) {
    recordSkippedProvider(metric, 'personal', 'unsupported_provider', 'user');
    return null;
  }

  const key = typeof value.apiKey === 'string' ? value.apiKey.trim() : '';
  const model = typeof value.model === 'string' ? value.model.trim() : '';
  if (!key || key.length > 2048 || !model || model.length > 160 ||
      !/^[A-Za-z0-9._:/-]+$/.test(model)) {
    recordSkippedProvider(metric, providerName, 'invalid_configuration', 'user');
    return null;
  }

  const endpointByProvider = {
    openai: 'https://api.openai.com/v1/chat/completions',
    openrouter: 'https://openrouter.ai/api/v1/chat/completions',
  };
  return {
    kind: 'personal',
    providerName,
    key,
    model,
    endpoint: endpointByProvider[providerName] || null,
    transport: providerName === 'gemini' ? 'gemini' : 'openai-compatible',
    keySource: 'user',
  };
}

async function generateWithProviders(
  systemPrompt,
  userPrompt,
  {
    structured = false,
    timeoutMs = REQUEST_TIMEOUT_MS,
    maxDurationMs = null,
    metric = null,
    personalAi = null,
  } = {},
) {
  const geminiKeys = secretValue(geminiKeysSecret)
    .split(',')
    .map((key) => key.trim())
    .filter(Boolean);
  const appProviders = [
    ...geminiKeys.map((key) => ({ kind: 'gemini', key })),
    { kind: 'groq', key: secretValue(groqKeySecret), keySource: 'app' },
    { kind: 'openrouter', key: secretValue(openRouterKeySecret), keySource: 'app' },
    { kind: 'opencode', key: secretValue(openCodeKeySecret), keySource: 'app' },
  ].filter((provider) => provider.key);
  for (const [provider, configured] of [
    ['gemini', geminiKeys.length > 0],
    ['groq', Boolean(secretValue(groqKeySecret))],
    ['openrouter', Boolean(secretValue(openRouterKeySecret))],
    ['opencode', Boolean(secretValue(openCodeKeySecret))],
  ]) {
    if (!configured) recordSkippedProvider(metric, provider, 'not_configured');
  }

  const personalProvider = normalizePersonalAiConfig(personalAi, metric);
  const personalFirst = personalAi?.priority === 'personal_first';
  const providers = personalProvider
    ? personalFirst
      ? [personalProvider, ...appProviders]
      : [...appProviders, personalProvider]
    : appProviders;

  let lastError = 'لا توجد مفاتيح AI خادمية مهيأة.';
  const deadline = maxDurationMs ? Date.now() + maxDurationMs : Infinity;
  // If the user selected app-first for Tadabbur, preserve a short window for
  // their key after existing providers have had a chance to respond.
  const personalFallbackReserveMs = personalProvider && !personalFirst && maxDurationMs
    ? Math.min(timeoutMs, 10000)
    : 0;
  const appDeadline = deadline - personalFallbackReserveMs;
  for (let providerIndex = 0; providerIndex < providers.length; providerIndex += 1) {
    const provider = providers[providerIndex];
    const isPersonalProvider = provider.keySource === 'user';
    const providerDeadline = isPersonalProvider ? deadline : appDeadline;
    const remainingMs = providerDeadline - Date.now();
    if (remainingMs <= 0) {
      lastError = 'انتهت مهلة التوليد.';
      break;
    }
    try {
      const result = await callProvider(provider, systemPrompt, userPrompt, {
        structured,
        timeoutMs: Math.min(timeoutMs, remainingMs),
        deadline: providerDeadline,
        metric,
      });
      if (result && (!structured || hasValidStructuredResponseEnvelope(result.content))) {
        metric.finalProvider = provider.providerName || provider.kind;
        metric.finalModel = result.model;
        for (const unusedProvider of providers.slice(providerIndex + 1)) {
          recordSkippedProvider(
            metric,
            unusedProvider.providerName || unusedProvider.kind,
            'not_needed_after_success',
            unusedProvider.keySource || 'app',
          );
        }
        if (personalAi?.enabled === true && !personalProvider && personalFirst) {
          recordSkippedProvider(metric, personalAi.provider || 'personal', 'invalid_configuration', 'user');
        }
        return { ...result, provider: metric.finalProvider };
      }
      if (result) {
        lastError = `${provider.kind}: استجابة التدبر ليست JSON صالحًا`;
        markLastAttemptFailure(metric, provider, 'invalid_response');
        console.warn('AI gateway provider returned an invalid structured response', {
          provider: provider.providerName || provider.kind,
        });
      } else {
        lastError = `${provider.providerName || provider.kind}: لم يصل رد صالح.`;
      }
    } catch (error) {
      lastError = `${provider.kind}: ${error.message || error}`;
      console.error('AI gateway provider failed', {
        provider: provider.providerName || provider.kind,
        errorCategory: classifyAiError(error),
      });
    }
  }
  if (!providers.length) metric.errorCategory = 'no_provider_configured';
  else if (lastError === 'انتهت مهلة التوليد.') metric.errorCategory = 'timeout';
  throw new HttpsError('unavailable', `تعذر التوليد من مزودي الذكاء الاصطناعي: ${lastError}`);
}

function secretValue(secret) {
  try {
    return String(secret.value() || '').trim();
  } catch (_) {
    return '';
  }
}

async function callProvider(
  provider,
  systemPrompt,
  userPrompt,
  {
    structured = false,
    timeoutMs = REQUEST_TIMEOUT_MS,
    deadline = Infinity,
    metric = null,
  } = {},
) {
  const providerName = provider.providerName || provider.kind;
  const keySource = provider.keySource || 'app';
  if (provider.kind === 'gemini' || provider.transport === 'gemini') {
    const models = provider.model
      ? [provider.model]
      : ['gemini-3.8-flash', 'gemini-3.1-flash-lite', 'gemini-4-hydrogen'];
    for (const model of models) {
      const remainingMs = Math.min(timeoutMs, deadline - Date.now());
      if (remainingMs <= 0) return null;
      const startedAtMs = Date.now();
      const generationConfig = structured
        ? {
          responseMimeType: 'application/json',
          maxOutputTokens: 4096,
          temperature: 0.2,
        }
        : { temperature: 0.2 };
      try {
        const apiUrl = `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent` +
          (keySource === 'user' ? '' : `?key=${encodeURIComponent(provider.key)}`);
        const response = await fetchWithTimeout(
          apiUrl,
          {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              ...(keySource === 'user' ? { 'x-goog-api-key': provider.key } : {}),
            },
            body: JSON.stringify({
              contents: [{ parts: [{ text: `${systemPrompt}\n\n${userPrompt}` }] }],
              ...(generationConfig ? { generationConfig } : {}),
            }),
          },
          remainingMs,
        );
        if (!response.ok) {
          recordAiModelAttempt(metric, {
            provider: providerName,
            keySource,
            model,
            outcome: 'failure',
            httpStatus: response.status,
            errorCategory: classifyHttpStatus(response.status),
            durationMs: Date.now() - startedAtMs,
          });
          continue;
        }
        const data = await response.json();
        const parts = data.candidates?.[0]?.content?.parts || [];
        const answerPart = parts.find((p) => !p.thought && p.text) || parts.find((p) => p.text);
        const content = answerPart?.text || parts.map((p) => p.text || '').join('');
        if (content && (!structured || hasValidStructuredResponseEnvelope(content))) {
          recordAiModelAttempt(metric, {
            provider: providerName,
            keySource,
            model,
            outcome: 'success',
            httpStatus: response.status,
            durationMs: Date.now() - startedAtMs,
          });
          return { content, model };
        }
        recordAiModelAttempt(metric, {
          provider: providerName,
          keySource,
          model,
          outcome: 'failure',
          httpStatus: response.status,
          errorCategory: 'invalid_response',
          durationMs: Date.now() - startedAtMs,
        });
      } catch (error) {
        recordAiModelAttempt(metric, {
          provider: providerName,
          keySource,
          model,
          outcome: 'failure',
          errorCategory: classifyAiError(error),
          durationMs: Date.now() - startedAtMs,
        });
        throw error;
      }
    }
    return null;
  }

  const modelByProvider = {
    groq: 'llama-3.3-70b-versatile',
    openrouter: 'meta-llama/llama-3.3-70b-instruct:free',
    opencode: 'deepseek-chat',
  };
  const endpointByProvider = {
    groq: 'https://api.groq.com/openai/v1/chat/completions',
    openrouter: 'https://openrouter.ai/api/v1/chat/completions',
    opencode: 'https://opencode.ai/zen/v1/chat/completions',
  };
  const model = provider.model || modelByProvider[provider.kind];
  const endpoint = provider.endpoint || endpointByProvider[provider.kind];
  if (!endpoint || !model) {
    recordSkippedProvider(metric, providerName, 'unsupported_provider', keySource);
    return null;
  }
  const remainingMs = Math.min(timeoutMs, deadline - Date.now());
  if (remainingMs <= 0) return null;
  const startedAtMs = Date.now();
  try {
    const response = await fetchWithTimeout(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${provider.key}`,
      },
      body: JSON.stringify({
        model,
        messages: [
          { role: 'system', content: systemPrompt },
          { role: 'user', content: userPrompt },
        ],
        ...(structured ? {
          response_format: { type: 'json_object' },
          temperature: 0.2,
          max_tokens: 1400,
        } : {}),
      }),
    }, remainingMs);
    if (!response.ok) {
      recordAiModelAttempt(metric, {
        provider: providerName,
        keySource,
        model,
        outcome: 'failure',
        httpStatus: response.status,
        errorCategory: classifyHttpStatus(response.status),
        durationMs: Date.now() - startedAtMs,
      });
      return null;
    }
    const data = await response.json();
    const content = data.choices?.[0]?.message?.content;
    if (!content) {
      recordAiModelAttempt(metric, {
        provider: providerName,
        keySource,
        model,
        outcome: 'failure',
        httpStatus: response.status,
        errorCategory: 'invalid_response',
        durationMs: Date.now() - startedAtMs,
      });
      return null;
    }
    recordAiModelAttempt(metric, {
      provider: providerName,
      keySource,
      model,
      outcome: 'success',
      httpStatus: response.status,
      durationMs: Date.now() - startedAtMs,
    });
    return { content, model };
  } catch (error) {
    recordAiModelAttempt(metric, {
      provider: providerName,
      keySource,
      model,
      outcome: 'failure',
      errorCategory: classifyAiError(error),
      durationMs: Date.now() - startedAtMs,
    });
    throw error;
  }
}

async function fetchWithTimeout(url, options, timeoutMs = REQUEST_TIMEOUT_MS) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...options, signal: controller.signal });
  } finally {
    clearTimeout(timeout);
  }
}

async function fetchTextWithTimeout(url, options, timeoutMs) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetch(url, { ...options, signal: controller.signal });
    return { response, body: await response.text() };
  } finally {
    clearTimeout(timeout);
  }
}
