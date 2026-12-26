const admin = require('./firebase_admin_compat');

const projectId = 'demo-alsheikh-hifz';
const password = 'local-test-password';
const accounts = [
  {
    email: 'assistant-a@sabiqoon.local',
    uid: 'local-assistant-a',
    fullName: 'مساعد أ',
    username: 'local_assistant_a',
    assistants: ['local-student-c'],
    students: ['local-student-b'],
  },
  {
    email: 'student-b@sabiqoon.local',
    uid: 'local-student-b',
    fullName: 'طالب ب',
    username: 'local_student_b',
    assistants: ['local-assistant-a'],
    students: [],
  },
  {
    email: 'student-c@sabiqoon.local',
    uid: 'local-student-c',
    fullName: 'طالب ج',
    username: 'local_student_c',
    assistants: [],
    students: ['local-assistant-a'],
  },
  {
    email: 'competitor-n@sabiqoon.local',
    uid: 'local-competitor-n',
    fullName: 'منافس ن',
    username: 'local_competitor_n',
    assistants: [],
    students: [],
  },
  {
    email: 'admin@sabiqoon.local',
    uid: 'local-admin',
    fullName: 'مدير النظام',
    username: 'local_admin',
    assistants: [],
    students: [],
    role: 'admin',
    customClaims: { admin: true },
  },
];

function assertEmulatorEnvironment() {
  if (process.env.GCLOUD_PROJECT !== projectId ||
      process.env.FIREBASE_AUTH_EMULATOR_HOST !== '127.0.0.1:19099' ||
      process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:18081') {
    throw new Error('Refusing to seed users outside the configured local emulators.');
  }
}

async function getOrCreateAuthUser(auth, account) {
  try {
    return await auth.getUser(account.uid);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
  }
  return auth.createUser({
    uid: account.uid,
    email: account.email,
    password,
    displayName: account.fullName,
    emailVerified: true,
  });
}

async function seedLocalBoards(db) {
  const pagesPerPart = Array.from({ length: 30 }, () => 20);
  pagesPerPart[0] = 21;
  pagesPerPart[29] = 23;

  let batch = db.batch();
  let writesInBatch = 0;
  let pageNumber = 1;
  let totalPages = 0;

  for (let partId = 1; partId <= pagesPerPart.length; partId++) {
    const partPageCount = pagesPerPart[partId - 1];
    for (let pageInPart = 1; pageInPart <= partPageCount; pageInPart++) {
      const pageKey = String(pageNumber).padStart(3, '0');
      const hasTadabburFixture = pageNumber >= 1 && pageNumber <= 5;
      batch.set(db.collection('boards').doc(`local-test-page-${pageKey}`), {
        boardId: pageNumber,
        partId,
        pageNumber,
        title: `صفحة ${pageNumber}`,
        startSurah: '',
        startVerse: '',
        endSurah: '',
        endVerse: '',
        imageMadina: '',
        imageShamrali: '',
        videoUrl: '',
        audioUrl: '',
        hTop: 0,
        hLeft: 0,
        hWidth: 100,
        hHeight: 100,
        questions: [],
        tadabburText: hasTadabburFixture
          ? 'تأمل معاني الآيات في هذه الصفحة، واستخرج منها هداية عملية.'
          : '',
        tadabburQuestions: hasTadabburFixture
          ? [{
            question: 'ما الطريقة الأقرب للتدبر في هذه الآيات؟',
            options: ['التأمل في المعنى والعمل به', 'الاكتفاء بقراءة الكلمات دون فهم'],
            second: 0,
            isMandatory: true,
          }]
          : [],
        preQuestions: [],
        minRecitationTimeSeconds: 5,
        hasTadabbur: hasTadabburFixture,
      });

      writesInBatch++;
      if (hasTadabburFixture) {
        batch.set(db.collection('tadabburAnswerKeys').doc(`local-test-page-${pageKey}`), {
          schemaVersion: 1,
          tadabburQuestions: [0],
        });
        writesInBatch++;
      }
      totalPages++;
      pageNumber++;

      // Keep each local fixture batch below Firestore's 500-write limit.
      if (writesInBatch === 450) {
        await batch.commit();
        batch = db.batch();
        writesInBatch = 0;
      }
    }
  }

  if (writesInBatch > 0) await batch.commit();
  if (totalPages !== 604) {
    throw new Error(`Expected 604 local board pages; seeded ${totalPages}.`);
  }
  console.log(`Seeded ${totalPages} local-only board page records across 30 parts.`);
}

async function main() {
  assertEmulatorEnvironment();
  admin.initializeApp({ projectId });
  const auth = admin.auth();
  const db = admin.firestore();
  const batch = db.batch();

  for (const account of accounts) {
    const authUser = await getOrCreateAuthUser(auth, account);
    await auth.setCustomUserClaims(authUser.uid, account.customClaims ?? {});
    batch.set(db.collection('users').doc(account.uid), {
      uid: account.uid,
      fullName: account.fullName,
      username: account.username,
      gender: 'male',
      role: account.role ?? 'student',
      assistants: account.assistants,
      students: account.students,
      isPublicAssistant: false,
      quranicCv: '',
      badges: [],
      badgesCount: 0,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  }

  await batch.commit();
  await seedLocalBoards(db);
  await db.collection('metadata').doc('boards_catalog').set({
    epoch: 1,
    parts: {},
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  console.log('Seeded 3 local emulator accounts and bidirectional test relationships.');
  console.log('A is assistant to B and student of C.');
}

main().catch((error) => {
  console.error('Local emulator seeding failed:', error);
  process.exitCode = 1;
});
