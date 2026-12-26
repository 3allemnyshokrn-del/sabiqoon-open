const assert = require('node:assert/strict');

const projectId = 'demo-alsheikh-hifz';
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST || '';
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST || '';
if (
  process.env.GCLOUD_PROJECT !== projectId ||
  !/^127\.0\.0\.1:\d+$/.test(authHost) ||
  !/^127\.0\.0\.1:\d+$/.test(firestoreHost)
) {
  throw new Error('Self-reading rules tests require loopback demo emulators.');
}

const admin = require('../firebase_admin_compat');
const { handleRecordCompetitionReading } = require('../competition_reading');

const studentUid = 'local-student-b';
const databasePath = `projects/${projectId}/databases/(default)/documents`;
const firestoreApi = `http://${firestoreHost}/v1/${databasePath}`;
let idToken;

async function requestJson(url, { method = 'GET', body } = {}) {
  const headers = {};
  if (idToken) headers.Authorization = `Bearer ${idToken}`;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const response = await fetch(url, {
    method,
    headers,
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const text = await response.text();
  let data;
  try {
    data = text ? JSON.parse(text) : {};
  } catch (_) {
    data = text;
  }
  if (!response.ok) {
    const error = new Error(
      `${method} ${url} returned ${response.status}: ${text}`,
    );
    error.status = response.status;
    error.payload = data;
    throw error;
  }
  return data;
}

async function signIn() {
  const response = await requestJson(
    `http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`,
    {
      method: 'POST',
      body: {
        email: 'student-b@sabiqoon.local',
        password: 'local-test-password',
        returnSecureToken: true,
      },
    },
  );
  assert.equal(response.localId, studentUid);
  idToken = response.idToken;
}

function progressName(competitionId) {
  return `${databasePath}/competitions/${competitionId}/progress/${studentUid}`;
}

function pagesFrom(field) {
  return (field?.arrayValue?.values ?? []).map((value) =>
    Number(value.integerValue),
  );
}

async function readProgressRest(competitionId) {
  return requestJson(
    `${firestoreApi}/competitions/${competitionId}/progress/${studentUid}`,
  );
}

// The client may no longer write self-reading progress directly. The write
// must be rejected by Firestore rules, and the stored document must not move.
async function assertClientProgressWriteDenied(competitionId) {
  const before = await readProgressRest(competitionId);
  await assert.rejects(
    requestJson(`${firestoreApi}:commit`, {
      method: 'POST',
      body: {
        writes: [
          {
            update: {
              name: progressName(competitionId),
              fields: {
                completedPages: {
                  arrayValue: { values: [{ integerValue: '1' }] },
                },
                progressPercent: { doubleValue: 50 },
                completedCount: { integerValue: '1' },
              },
            },
            updateMask: {
              fieldPaths: ['completedPages', 'progressPercent', 'completedCount'],
            },
          },
        ],
      },
    }),
    (error) => error.status === 403,
  );
  const after = await readProgressRest(competitionId);
  assert.deepEqual(
    pagesFrom(after.fields?.completedPages),
    pagesFrom(before.fields?.completedPages),
  );
}

function studentContext() {
  return { auth: { uid: studentUid } };
}

function readingPayload(competitionId, page) {
  return {
    competitionId,
    page,
    isVocalRead: true,
    expectedCycleId: null,
  };
}

async function main() {
  await signIn();
  if (admin.apps.length === 0) {
    admin.initializeApp({ projectId });
  }
  const db = admin.firestore();

  const concurrentId = 'emulator-self-read-concurrent';
  await assertClientProgressWriteDenied(concurrentId);

  // Two server credits run at the same time. The transaction must keep both
  // pages and report the completion exactly once.
  const results = await Promise.all([
    handleRecordCompetitionReading(
      readingPayload(concurrentId, 1),
      studentContext(),
      { db },
    ),
    handleRecordCompetitionReading(
      readingPayload(concurrentId, 2),
      studentContext(),
      { db },
    ),
  ]);
  assert.ok(results.every((result) => result.credited === true));
  assert.equal(
    results.filter((result) => result.didBecomeComplete === true).length,
    1,
  );
  const concurrent = await db
    .collection('competitions')
    .doc(concurrentId)
    .collection('progress')
    .doc(studentUid)
    .get();
  assert.deepEqual(concurrent.get('completedPages'), [1, 2]);
  assert.equal(concurrent.get('progressPercent'), 100);
  assert.equal(concurrent.get('cycleId'), 'cycle-current');

  // A page that is already counted must not be credited twice.
  const duplicate = await handleRecordCompetitionReading(
    readingPayload(concurrentId, 1),
    studentContext(),
    { db },
  );
  assert.equal(duplicate.credited, false);

  // A legacy competition uses its own ID as the stable original cycle, so the
  // first server credit stamps that cycle onto the existing progress record.
  const legacyId = 'emulator-self-read-legacy';
  const legacy = await handleRecordCompetitionReading(
    readingPayload(legacyId, 1),
    studentContext(),
    { db },
  );
  assert.equal(legacy.credited, true);
  const legacyDoc = await db
    .collection('competitions')
    .doc(legacyId)
    .collection('progress')
    .doc(studentUid)
    .get();
  assert.deepEqual(legacyDoc.get('completedPages'), [1]);
  assert.equal(legacyDoc.get('progressPercent'), 50);
  assert.equal(legacyDoc.data().cycleId, legacyId);

  console.log(
    'Firestore Emulator checks passed: client progress writes denied, concurrent server credits union correctly, and legacy progress stamped to its original cycle.',
  );
}

main().catch((error) => {
  console.error('Self-reading Firestore Emulator test failed:', error);
  process.exitCode = 1;
});
