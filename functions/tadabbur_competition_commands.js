'use strict';

const crypto = require('node:crypto');
const functions = require('firebase-functions/v1');
const {
  MAX_QURAN_PAGE,
  buildTadabburManifestSnapshot,
} = require('./tadabbur_competition_domain');

const MAX_PARTICIPANTS = 400;
const MAX_WRITE_BATCH = 400;
const PREPARATION_LEASE_MS = 12 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

function httpsError(code, message) {
  return new functions.https.HttpsError(code, message);
}

function authenticatedUid(context) {
  const uid = context?.auth?.uid;
  if (typeof uid !== 'string' || !uid.trim()) {
    throw httpsError('unauthenticated', 'يجب تسجيل الدخول لإنشاء المنافسة');
  }
  return uid.trim();
}

function sha256(value) {
  return crypto.createHash('sha256').update(value).digest('hex');
}

function canonicalJson(value) {
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(',')}]`;
  if (value && typeof value === 'object') {
    return `{${Object.keys(value).sort().map((key) =>
      `${JSON.stringify(key)}:${canonicalJson(value[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

function normalizeInput(data, nowMillis) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw httpsError('invalid-argument', 'بيانات إنشاء المنافسة غير صالحة');
  }
  const title = typeof data.title === 'string' ? data.title.trim() : '';
  if (!title || title.length > 100) {
    throw httpsError('invalid-argument', 'عنوان المنافسة مطلوب وبحد أقصى 100 حرف');
  }
  const startPage = data.startPage;
  const endPage = data.endPage;
  if (!Number.isInteger(startPage) || !Number.isInteger(endPage) || startPage < 1 ||
      endPage > MAX_QURAN_PAGE || startPage > endPage) {
    throw httpsError('invalid-argument', 'مدى صفحات المنافسة غير صالح');
  }
  const startDateMillis = data.startDateMillis;
  const endDateMillis = data.endDateMillis;
  if (!Number.isSafeInteger(startDateMillis) || !Number.isSafeInteger(endDateMillis) ||
      startDateMillis < 0 || endDateMillis <= startDateMillis || endDateMillis <= nowMillis) {
    throw httpsError('invalid-argument', 'موعدا بداية ونهاية المنافسة غير صالحين');
  }
  if (typeof data.isGlobal !== 'boolean') {
    throw httpsError('invalid-argument', 'نطاق المنافسة غير محدد');
  }
  const rawIds = data.participantIds ?? [];
  if (!Array.isArray(rawIds) || rawIds.length > MAX_PARTICIPANTS) {
    throw httpsError('invalid-argument', `عدد المشاركين يجب ألا يتجاوز ${MAX_PARTICIPANTS}`);
  }
  let participantIds = [...new Set(rawIds.map((value) => {
    if (typeof value !== 'string') {
      throw httpsError('invalid-argument', 'معرّف أحد المشاركين غير صالح');
    }
    const id = value.trim();
    if (!id || id.length > 128 || id.includes('/')) {
      throw httpsError('invalid-argument', 'معرّف أحد المشاركين غير صالح');
    }
    return id;
  }))];
  if (participantIds.length > MAX_PARTICIPANTS - 1) {
    throw httpsError('invalid-argument', `عدد المشاركين يجب ألا يتجاوز ${MAX_PARTICIPANTS}`);
  }
  participantIds.sort();
  const requestId = typeof data.requestId === 'string' ? data.requestId.trim() : '';
  if (!/^[A-Za-z0-9_-]{16,128}$/.test(requestId)) {
    throw httpsError('invalid-argument', 'معرّف إعادة المحاولة غير صالح');
  }
  const durationDays = data.durationDays === undefined
    ? Math.max(1, Math.ceil((endDateMillis - startDateMillis) / DAY_MS))
    : data.durationDays;
  if (!Number.isInteger(durationDays) || durationDays < 1 || durationDays > 3660) {
    throw httpsError('invalid-argument', 'مدة المنافسة غير صالحة');
  }
  return {
    title,
    startPage,
    endPage,
    startDateMillis,
    endDateMillis,
    isGlobal: data.isGlobal,
    participantIds,
    requestId,
    durationDays,
  };
}

function verifyCreatorAndRoster({
  uid,
  creator,
  participantSnapshots,
  participantIds,
  adminClaim,
  isGlobal,
  hasLinkedStudents,
}) {
  if (!creator || !creator.exists) {
    throw httpsError('failed-precondition', 'ملف المنشئ غير موجود');
  }
  const creatorData = creator.data() || {};
  const isAdmin = adminClaim === true && creatorData.role === 'admin';
  // The link is authoritative on each student's assistants list (the source the
  // app shows as "طلابي"). The creator's students mirror is not consulted.
  if (!isGlobal && !hasLinkedStudents) {
    throw httpsError('permission-denied', 'إنشاء المنافسة متاح لمن لديه طلاب مرتبطون به');
  }
  for (let index = 0; index < participantIds.length; index++) {
    const studentId = participantIds[index];
    const student = participantSnapshots[index];
    const assistants = student?.exists && Array.isArray(student.data()?.assistants)
      ? student.data().assistants
      : [];
    if (!assistants.includes(uid)) {
      throw httpsError('permission-denied', 'يمكنك إضافة طلابك المرتبطين بك فقط');
    }
  }
  return { isAdmin };
}

async function readCreatorAndRoster(transaction, db, uid, input) {
  const creatorRef = db.collection('users').doc(uid);
  const studentRefs = input.participantIds.map((id) => db.collection('users').doc(id));
  const snapshots = await transaction.getAll(creatorRef, ...studentRefs);
  // Read in the same transaction, before any write: does any user list the creator as assistant?
  const linkedStudentProbe = await transaction.get(
    db.collection('users').where('assistants', 'array-contains', uid).limit(1),
  );
  return {
    creator: snapshots[0],
    participants: snapshots.slice(1),
    hasLinkedStudents: !linkedStudentProbe.empty,
  };
}

async function assertOwnerCompetitionCapacity(transaction, db, uid, currentRequestIncluded, deps) {
  const nowMillis = deps.now();
  const activeCompetitionsQuery = db.collection('competitions')
    .where('creatorId', '==', uid)
    .where('status', '==', 'active')
    .limit(3);
  const pendingPreparationsQuery = db.collection('users').doc(uid)
    .collection('tadabburCompetitionRequests')
    .where('status', '==', 'preparing')
    .where('leaseExpiresAt', '>', deps.timestampFromMillis(nowMillis))
    .limit(3);
  const activeCompetitions = await transaction.get(activeCompetitionsQuery);
  const pendingPreparations = await transaction.get(pendingPreparationsQuery);
  const projectedCount = activeCompetitions.size + pendingPreparations.size +
    (currentRequestIncluded ? 0 : 1);
  if (projectedCount > 3) {
    throw httpsError('resource-exhausted', 'لا يمكنك إنشاء أكثر من 3 منافسات نشطة');
  }
}

function buildCompetitionData({ uid, input, participants, isAdmin, timestampFromMillis, nowMillis }) {
  return {
    title: input.title,
    creatorId: uid,
    creatorRole: isAdmin ? 'admin' : 'assistant',
    type: 'tadabbur',
    verificationType: 'peer',
    designatedAssistantId: null,
    defaultVerificationRoute: null,
    startPage: input.startPage,
    endPage: input.endPage,
    startDate: timestampFromMillis(input.startDateMillis),
    endDate: timestampFromMillis(input.endDateMillis),
    participantsCount: participants.length,
    participants,
    status: 'active',
    manifestState: 'ready',
    isGlobal: input.isGlobal,
    autoExtend: false,
    durationDays: input.durationDays,
    cycleId: '', // filled with the generated competition id
    cycleNumber: 1,
    manifestCount: 0, // filled after snapshot construction
    manifestHash: '', // public hash covers page content only, never answer keys
    isRewarded: false,
    createdAt: timestampFromMillis(nowMillis),
  };
}

function sourceQueries(db, input) {
  const boards = db.collection('boards');
  return [
    boards.where('pageNumber', '>=', input.startPage).where('pageNumber', '<=', input.endPage),
    boards.where('boardId', '>=', input.startPage).where('boardId', '<=', input.endPage),
  ];
}

async function captureManifestInputs(db, input, deps) {
  const appConfigRef = db.collection('settings').doc('app_config');
  const [pageNumberQuery, boardIdQuery] = sourceQueries(db, input);
  return db.runTransaction(async (transaction) => {
    const pageNumberSnapshot = await transaction.get(pageNumberQuery);
    const boardIdSnapshot = await transaction.get(boardIdQuery);
    const appConfigSnapshot = await transaction.get(appConfigRef);
  const boardById = new Map();
    for (const snapshot of [...pageNumberSnapshot.docs, ...boardIdSnapshot.docs]) {
      if (!boardById.has(snapshot.id)) boardById.set(snapshot.id, snapshot);
    }
    const keyRefs = [...boardById.keys()].map((id) => db.collection('tadabburAnswerKeys').doc(id));
    const boardSnapshots = [...boardById.values()];
    const keySnapshots = keyRefs.length ? await transaction.getAll(...keyRefs) : [];
    const entries = [];
    for (let index = 0; index < boardSnapshots.length; index++) {
      const boardSnapshot = boardSnapshots[index];
      const keySnapshot = keySnapshots[index];
      entries.push({
        boardDocId: boardSnapshot.id,
        board: boardSnapshot.data() || {},
        answerKeys: keySnapshot.exists ? (keySnapshot.data() || {}) : {},
      });
    }
    return {
      entries,
      appConfig: appConfigSnapshot.exists ? (appConfigSnapshot.data() || {}) : {},
      sourceReadCounts: {
        pageNumberQuery: pageNumberSnapshot.size,
        boardIdQuery: boardIdSnapshot.size,
        answerKeyDocuments: keyRefs.length,
        appConfigDocument: 1,
        uniqueBoardDocuments: boardById.size,
      },
    };
  }, { maxAttempts: 3 });
}

async function deleteCollectionInBatches(collectionRef, deps) {
  let deleted = 0;
  while (true) {
    const page = await collectionRef.orderBy(deps.documentIdField).limit(MAX_WRITE_BATCH).get();
    if (page.empty) break;
    let batch = deps.db.batch();
    let count = 0;
    for (const document of page.docs) {
      batch.delete(document.ref);
      count++;
      if (count === MAX_WRITE_BATCH) {
        await batch.commit();
        deleted += count;
        batch = deps.db.batch();
        count = 0;
      }
    }
    if (count > 0) {
      await batch.commit();
      deleted += count;
    }
  }
  return deleted;
}

async function clearPreparationArtifacts(competitionRef, cycleId, deps) {
  const cycleRef = competitionRef.collection('tadabburCycles').doc(cycleId);
  const manifestRef = cycleRef.collection('manifest');
  const answerKeysRef = cycleRef.collection('answerKeys');
  const progressRef = competitionRef.collection('progress');
  const deleted = await Promise.all([
    deleteCollectionInBatches(manifestRef, deps),
    deleteCollectionInBatches(answerKeysRef, deps),
    deleteCollectionInBatches(progressRef, deps),
  ]);
  await cycleRef.delete().catch((error) => {
    if (error.code !== 5 && error.code !== 'not-found') throw error;
  });
  return deleted.reduce((sum, value) => sum + value, 0) + 1;
}

function plainObject(value) {
  return JSON.parse(JSON.stringify(value));
}

function buildManifestHash(snapshot) {
  const pages = snapshot.pages.map((page) => ({
    pageNumber: page.publicPage.pageNumber,
    contentHash: page.publicPage.contentHash,
  }));
  return sha256(canonicalJson({
    schemaVersion: snapshot.schemaVersion,
    cycleId: snapshot.cycleId,
    startPage: snapshot.startPage,
    endPage: snapshot.endPage,
    pages,
  }));
}

function buildInitialProgress(studentId, rank, cycleId, timestampFromMillis, nowMillis) {
  return {
    studentId,
    completedPages: [],
    progressPercent: 0,
    rankScore: 0,
    completedCount: 0,
    rank,
    rankTieAt: timestampFromMillis(nowMillis),
    lastUpdated: timestampFromMillis(nowMillis),
    cycleId,
  };
}

function queueOperations(db, operations) {
  return operations.reduce((batches, operation, index) => {
    const batchIndex = Math.floor(index / MAX_WRITE_BATCH);
    if (!batches[batchIndex]) batches[batchIndex] = db.batch();
    batches[batchIndex].set(operation.ref, operation.data);
    return batches;
  }, []);
}

function leaseDateMillis(value) {
  if (value && typeof value.toMillis === 'function') return value.toMillis();
  if (value instanceof Date) return value.getTime();
  return 0;
}

async function reserveRequest({ db, uid, context, input, payloadHash, deps }) {
  const requestRef = db.collection('users').doc(uid)
    .collection('tadabburCompetitionRequests').doc(sha256(input.requestId));
  const candidateCompetitionRef = db.collection('competitions').doc();
  const workerToken = crypto.randomBytes(24).toString('hex');
  const nowMillis = deps.now();
  const leaseExpiresAt = deps.timestampFromMillis(nowMillis + PREPARATION_LEASE_MS);
  const result = await db.runTransaction(async (transaction) => {
    const requestSnapshot = await transaction.get(requestRef);
    if (requestSnapshot.exists) {
      const current = requestSnapshot.data() || {};
      if (current.payloadHash !== payloadHash) {
        throw httpsError('already-exists', 'معرّف الطلب مستخدم لإنشاء منافسة ببيانات مختلفة');
      }
      if (current.status === 'completed' && typeof current.competitionId === 'string') {
        return {
          completed: true, competitionId: current.competitionId, requestRef,
          excludedCount: current.excludedCount ?? 0,
        };
      }
      if (leaseDateMillis(current.leaseExpiresAt) > nowMillis) {
        throw httpsError('resource-exhausted', 'إنشاء هذه المنافسة جارٍ بالفعل؛ أعد المحاولة بعد قليل');
      }
      if (typeof current.competitionId !== 'string' || !current.competitionId) {
        throw httpsError('failed-precondition', 'سجل إنشاء المنافسة غير مكتمل');
      }
      transaction.update(requestRef, {
        status: 'preparing',
        workerToken,
        leaseExpiresAt,
        updatedAt: deps.serverTimestamp(),
        lastErrorCode: null,
      });
      return {
        completed: false,
        competitionId: current.competitionId,
        requestRef,
        workerToken,
      };
    }

    const roster = await readCreatorAndRoster(transaction, db, uid, input);
    const { isAdmin } = verifyCreatorAndRoster({
      uid,
      creator: roster.creator,
      participantSnapshots: roster.participants,
      hasLinkedStudents: roster.hasLinkedStudents,
      participantIds: input.participantIds,
      adminClaim: context.auth.token?.admin === true,
      isGlobal: input.isGlobal,
    });
    if (!isAdmin) await assertOwnerCompetitionCapacity(transaction, db, uid, false, deps);
    if (input.isGlobal && !isAdmin) {
      throw httpsError('permission-denied', 'إنشاء المنافسة العامة متاح للمدير فقط');
    }
    if (input.isGlobal && input.participantIds.length > 0) {
      throw httpsError('invalid-argument', 'لا ترسل قائمة طلاب عند إنشاء منافسة عامة');
    }
    transaction.create(requestRef, {
      payloadHash,
      competitionId: candidateCompetitionRef.id,
      status: 'preparing',
      workerToken,
      leaseExpiresAt,
      createdAt: deps.serverTimestamp(),
      updatedAt: deps.serverTimestamp(),
    });
    return {
      completed: false,
      competitionId: candidateCompetitionRef.id,
      requestRef,
      workerToken,
      isAdmin,
    };
  }, { maxAttempts: 5 });
  return { ...result, payloadHash };
}

async function checkRetryCreator({ db, uid, context, input, deps }) {
  return db.runTransaction(async (transaction) => {
    const roster = await readCreatorAndRoster(transaction, db, uid, input);
    const { isAdmin } = verifyCreatorAndRoster({
      uid,
      creator: roster.creator,
      participantSnapshots: roster.participants,
      hasLinkedStudents: roster.hasLinkedStudents,
      participantIds: input.participantIds,
      adminClaim: context.auth.token?.admin === true,
      isGlobal: input.isGlobal,
    });
    if (input.isGlobal && !isAdmin) {
      throw httpsError('permission-denied', 'إنشاء المنافسة العامة متاح للمدير فقط');
    }
    if (input.isGlobal && input.participantIds.length > 0) {
      throw httpsError('invalid-argument', 'لا ترسل قائمة طلاب عند إنشاء منافسة عامة');
    }
    return isAdmin;
  }, { maxAttempts: 5 });
}

async function finalizeCompetition({ db, uid, context, input, reservation, isAdmin, compRef,
  cycleRef, snapshot, manifestHash, deps }) {
  return db.runTransaction(async (transaction) => {
    const requestSnapshot = await transaction.get(reservation.requestRef);
    const competitionSnapshot = await transaction.get(compRef);
    if (!requestSnapshot.exists) {
      throw httpsError('failed-precondition', 'سجل إنشاء المنافسة غير موجود');
    }
    const requestData = requestSnapshot.data() || {};
    if (requestData.workerToken !== reservation.workerToken ||
        requestData.status !== 'preparing') {
      if (competitionSnapshot.exists && competitionSnapshot.data()?.manifestState === 'ready') {
        return {
          idempotent: true, excludedCount: requestData.excludedCount ?? 0,
          participantCount: competitionSnapshot.data().participantsCount,
        };
      }
      throw httpsError('aborted', 'انتهت صلاحية محاولة إنشاء المنافسة؛ أعد المحاولة');
    }
    if (competitionSnapshot.exists) {
      const existing = competitionSnapshot.data() || {};
      if (existing.type === 'tadabbur' && existing.status === 'active' &&
          existing.manifestState === 'ready' && existing.manifestHash === manifestHash) {
        transaction.update(reservation.requestRef, {
          status: 'completed', leaseExpiresAt: null, completedAt: deps.serverTimestamp(),
        });
        return {
          idempotent: true, excludedCount: requestData.excludedCount ?? 0,
          participantCount: existing.participantsCount,
        };
      }
      throw httpsError('already-exists', 'معرّف المنافسة مستخدم بالفعل');
    }

    const roster = await readCreatorAndRoster(transaction, db, uid, input);
    const currentRoster = verifyCreatorAndRoster({
      uid,
      creator: roster.creator,
      participantSnapshots: roster.participants,
      hasLinkedStudents: roster.hasLinkedStudents,
      participantIds: input.participantIds,
      adminClaim: context.auth.token?.admin === true,
      isGlobal: input.isGlobal,
    });
    if (input.isGlobal && !currentRoster.isAdmin) {
      throw httpsError('permission-denied', 'تغيرت صلاحية إنشاء المنافسة العامة');
    }
    if (currentRoster.isAdmin !== isAdmin) {
      throw httpsError('failed-precondition', 'تغيرت علاقة المشاركين أثناء إنشاء المنافسة');
    }
    if (!currentRoster.isAdmin) {
      await assertOwnerCompetitionCapacity(transaction, db, uid, true, deps);
    }
    const cycleSnapshot = await transaction.get(cycleRef);
    if (!cycleSnapshot.exists) {
      throw httpsError('failed-precondition', 'لم يكتمل حفظ manifest المنافسة');
    }
    const cycleData = cycleSnapshot.data() || {};
    if (cycleData.status !== 'ready' || cycleData.totalEligiblePages !== snapshot.totalEligiblePages ||
        cycleData.manifestHash !== manifestHash) {
      throw httpsError('failed-precondition', 'لم يكتمل التحقق من manifest المنافسة');
    }
    const participants = [uid, ...input.participantIds];
    const excludedCount = 0;
    const nowMillis = deps.now();
    const compData = buildCompetitionData({
      uid,
      input,
      participants,
      isAdmin: currentRoster.isAdmin,
      timestampFromMillis: deps.timestampFromMillis,
      nowMillis,
    });
    compData.cycleId = reservation.competitionId;
    compData.manifestCount = snapshot.totalEligiblePages;
    compData.manifestHash = manifestHash;
    transaction.create(compRef, compData);
    // Publication, membership and progress commit together.
    for (let index = 0; index < participants.length; index++) {
      const studentId = participants[index];
      transaction.create(compRef.collection('progress').doc(studentId), buildInitialProgress(
        studentId, index + 1, reservation.competitionId, deps.timestampFromMillis, nowMillis,
      ));
    }
    transaction.update(reservation.requestRef, {
      status: 'completed',
      leaseExpiresAt: null,
      completedAt: deps.serverTimestamp(),
      updatedAt: deps.serverTimestamp(),
      manifestCount: snapshot.totalEligiblePages,
      manifestHash,
      excludedCount,
    });
    return { idempotent: false, excludedCount, participantCount: participants.length };
  }, { maxAttempts: 5 });
}

async function markRetryable(reservation, deps, error) {
  try {
    await deps.db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(reservation.requestRef);
      if (!snapshot.exists) return;
      const current = snapshot.data() || {};
      if (current.workerToken !== reservation.workerToken || current.status !== 'preparing') return;
      transaction.update(reservation.requestRef, {
        status: 'retryable',
        leaseExpiresAt: null,
        updatedAt: deps.serverTimestamp(),
        lastErrorCode: typeof error?.code === 'string' ? error.code : 'internal',
      });
    });
  } catch (_) {
    // A failed lease release leaves only an expiring private request record;
    // the competition itself is not published until finalization succeeds.
  }
}

async function handleCreateTadabburCompetition(data, context, deps) {
  const uid = authenticatedUid(context);
  const nowMillis = deps.now();
  const input = normalizeInput(data, nowMillis);
  input.participantIds = input.participantIds.filter((id) => id !== uid);
  const payloadHash = sha256(canonicalJson({
    title: input.title,
    startPage: input.startPage,
    endPage: input.endPage,
    startDateMillis: input.startDateMillis,
    endDateMillis: input.endDateMillis,
    isGlobal: input.isGlobal,
    participantIds: input.participantIds,
    durationDays: input.durationDays,
  }));
  const reservation = await reserveRequest({
    db: deps.db,
    uid,
    context,
    input,
    payloadHash,
    deps,
  });
  if (reservation.completed) {
    return {
      success: true, idempotent: true, competitionId: reservation.competitionId,
      excludedCount: reservation.excludedCount,
    };
  }

  const compRef = deps.db.collection('competitions').doc(reservation.competitionId);
  const cycleId = reservation.competitionId;
  const cycleRef = compRef.collection('tadabburCycles').doc(cycleId);
  try {
    const isAdmin = reservation.isAdmin ??
      await checkRetryCreator({ db: deps.db, uid, context, input, deps });
    const captured = await captureManifestInputs(deps.db, input, deps);
    const snapshot = buildTadabburManifestSnapshot({
      entries: captured.entries,
      startPage: input.startPage,
      endPage: input.endPage,
      cycleId,
      appConfig: captured.appConfig,
    });
    const manifestHash = buildManifestHash(snapshot);
    const cleanupDeleteOperations = await clearPreparationArtifacts(compRef, cycleId, deps);

    const timestamp = deps.timestampFromMillis(nowMillis);
    const operations = [{
      ref: cycleRef,
      data: {
        schemaVersion: snapshot.schemaVersion,
        cycleId,
        status: 'ready',
        startPage: snapshot.startPage,
        endPage: snapshot.endPage,
        totalEligiblePages: snapshot.totalEligiblePages,
        manifestHash,
        preparedAt: timestamp,
      },
    }];
    for (const page of snapshot.pages) {
      operations.push({
        ref: cycleRef.collection('manifest').doc(page.documentId),
        data: plainObject(page.publicPage),
      });
      operations.push({
        ref: cycleRef.collection('answerKeys').doc(page.documentId),
        data: plainObject(page.privateAnswerKeys),
      });
    }
    const batches = queueOperations(deps.db, operations);
    for (const batch of batches) await batch.commit();

    const publication = await finalizeCompetition({
      db: deps.db,
      uid,
      context,
      input,
      reservation,
      isAdmin,
      compRef,
      cycleRef,
      snapshot,
      manifestHash,
      deps,
    });
    deps.logger?.info?.('Prepared Tadabbur competition', {
      pageRangeSize: input.endPage - input.startPage + 1,
      sourceReadCounts: captured.sourceReadCounts,
      eligiblePages: snapshot.totalEligiblePages,
      participantCount: publication.participantCount,
      writeCounts: {
        requestReservation: 1,
        preparationCleanup: cleanupDeleteOperations,
        manifestWrites: operations.length,
        finalPublication: 2 + publication.participantCount,
      },
      logicalWriteOperationCount: 1 + cleanupDeleteOperations + operations.length + 2 +
        publication.participantCount,
    });
    return {
      success: true,
      idempotent: publication.idempotent,
      competitionId: reservation.competitionId,
      excludedCount: publication.excludedCount,
      cycleId,
      eligiblePageCount: snapshot.totalEligiblePages,
    };
  } catch (error) {
    await markRetryable(reservation, deps, error);
    if (error instanceof functions.https.HttpsError) throw error;
    if (error instanceof TypeError) {
      deps.logger?.warn?.('Tadabbur manifest content was not eligible', {
        failureType: 'TypeError',
      });
      const competitionSnapshot = await compRef.get().catch(() => null);
      if (!competitionSnapshot?.exists) {
        await clearPreparationArtifacts(compRef, cycleId, deps).catch(() => {});
      }
      if (error.message === 'No eligible Tadabbur pages exist in the selected range') {
        throw httpsError(
          'failed-precondition',
          `لا يمكن إنشاء منافسة تدبر على الصفحات ${input.startPage}–${input.endPage}؛ لا توجد صفحة تحتوي محتوى تدبر وسؤالًا إلزاميًا صالحًا بمفتاح إجابة لتقييم الإنجاز. أضف المحتوى والأسئلة أو اختر نطاقًا آخر.`,
        );
      }
      throw httpsError(
        'failed-precondition',
        'تعذر تجهيز صفحات التدبر لأن بعض المحتوى أو الأسئلة غير مكتملة أو غير صالحة. راجعها ثم أعد المحاولة.',
      );
    }
    deps.logger?.error?.('Failed to prepare Tadabbur competition', {
      failureType: typeof error?.name === 'string' ? error.name : 'unknown',
      failureCode: typeof error?.code === 'string' ? error.code : null,
    });
    throw httpsError('internal', 'تعذر إنشاء المنافسة الآن؛ أعد المحاولة بالطلب نفسه');
  }
}

module.exports = {
  MAX_PARTICIPANTS,
  handleCreateTadabburCompetition,
  normalizeInput,
};
