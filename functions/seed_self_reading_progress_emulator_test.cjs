const admin = require('./firebase_admin_compat');

const projectId = 'demo-alsheikh-hifz';
const firestoreEmulatorHost = process.env.FIRESTORE_EMULATOR_HOST || '';
const authEmulatorHost = process.env.FIREBASE_AUTH_EMULATOR_HOST || '';
if (
  process.env.GCLOUD_PROJECT !== projectId ||
  !/^127\.0\.0\.1:\d+$/.test(firestoreEmulatorHost) ||
  !/^127\.0\.0\.1:\d+$/.test(authEmulatorHost)
) {
  throw new Error(
    'Refusing to seed self-reading fixtures outside the loopback demo emulators.'
  );
}

if (admin.apps.length === 0) admin.initializeApp({ projectId });
const db = admin.firestore();
const studentUid = 'local-student-b';
const creatorUid = 'local-assistant-a';

function progressSeed(cycleId, completedPages = []) {
  const completedCount = completedPages.length;
  const progressPercent = completedCount * 50;
  return {
    ...(cycleId ? { cycleId } : {}),
    completedPages,
    progressPercent,
    rankScore: progressPercent,
    completedCount,
    rankTieAt: admin.firestore.Timestamp.now(),
    lastUpdated: admin.firestore.Timestamp.now(),
    lastReadingType: 'visual',
    vocalPagesCount: 0,
    visualPagesCount: completedCount,
  };
}

async function seedCompetition(id, { cycleId, completedPages = [] } = {}) {
  const now = Date.now();
  const competition = {
    type: 'recitation',
    status: 'active',
    creatorId: creatorUid,
    participants: [studentUid],
    participantsCount: 1,
    startPage: 1,
    endPage: 2,
    startDate: new Date(now - 60 * 60 * 1000),
    endDate: new Date(now + 60 * 60 * 1000),
    isRewarded: false,
    ...(cycleId ? { cycleId } : {}),
  };
  const ref = db.collection('competitions').doc(id);
  await ref.set(competition);
  await ref.collection('progress').doc(studentUid).set(
    progressSeed(cycleId, completedPages),
  );
}

async function main() {
  if (admin.apps.length === 0) admin.initializeApp({ projectId });
  const auth = admin.auth();
  try {
    await auth.getUser(studentUid);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    await auth.createUser({
      uid: studentUid,
      email: 'student-b@sabiqoon.local',
      password: 'local-test-password',
      emailVerified: true,
    });
  }

  await Promise.all([
    seedCompetition('emulator-self-read-concurrent', {
      cycleId: 'cycle-current',
    }),
    seedCompetition('emulator-self-read-legacy'),
    seedCompetition('emulator-self-read-current', {
      cycleId: 'cycle-new',
      completedPages: [1],
    }),
  ]);
  console.log('Seeded three isolated self-reading transaction fixtures.');
}

main().catch((error) => {
  console.error('Unable to seed self-reading emulator fixtures:', error);
  process.exitCode = 1;
});
