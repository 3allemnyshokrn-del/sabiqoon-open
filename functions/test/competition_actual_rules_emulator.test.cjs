/**
 * competition_actual_rules_emulator.test.cjs
 *
 * Proves the reported completion failure against the ACTUAL deployed-rules
 * snapshot, then proves the reviewed server command repairs it.
 *
 * Scope of the proof:
 * - CLIENT action: Firestore REST update authenticated with an unsigned
 *   Firebase Auth emulator JWT (verifier uid), exactly like a client SDK.
 * - Unchanged `mistakes` means affectedKeys() lacks `mistakes`, so the
 *   deployed isCompletingDelta() must deny and write nothing.
 * - REPAIR: `handleCompetitionCommand` injected with Admin SDK deps and an
 *   explicit auth context. This is NOT a deployed HTTP callable auth test.
 *
 * Demo emulator only: 127.0.0.1:18081 / demo-alsheikh-hifz.
 */

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const HOST = '127.0.0.1:18081';
const PROJECT = 'demo-alsheikh-hifz';
const MARKER = 'deployed-20261120';

const active =
  process.env.FIRESTORE_EMULATOR_HOST === HOST &&
  process.env.GCLOUD_PROJECT === PROJECT &&
  process.env.COMPETITION_RULES_SNAPSHOT === MARKER;

if (!active) {
  describe('Actual deployed rules snapshot completion', () => {
    it('SKIPPED: requires demo emulator 127.0.0.1:18081, demo-alsheikh-hifz, and the deployed snapshot marker', (t) => {
      t.skip('Run through scripts/test-competition-commands.ps1 -UseDeployedRulesSnapshot.');
    });
  });
} else {
  const admin = require('../firebase_admin_compat');
  if (admin.apps.length === 0) {
    admin.initializeApp({ projectId: PROJECT });
  }

  const db = admin.firestore();
  const FieldValue = admin.firestore.FieldValue;
  const { handleCompetitionCommand } = require('../competition_commands');

  const origin = `http://${HOST}`;
  const documents =
    `projects/${PROJECT}/databases/(default)/documents`;

  function token(uid) {
    const part = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
    const seconds = Math.floor(Date.now() / 1000);
    return `${part({ alg: 'none', typ: 'JWT' })}.${part({
      iss: `https://securetoken.google.com/${PROJECT}`,
      aud: PROJECT,
      sub: uid,
      user_id: uid,
      iat: seconds - 60,
      exp: seconds + 3600,
      firebase: { sign_in_provider: 'custom' },
    })}.`;
  }

  function encode(value) {
    if (value === null) return { nullValue: null };
    if (value instanceof Date) return { timestampValue: value.toISOString() };
    if (typeof value === 'string') return { stringValue: value };
    if (typeof value === 'boolean') return { booleanValue: value };
    if (typeof value === 'number') {
      return Number.isInteger(value)
        ? { integerValue: String(value) }
        : { doubleValue: value };
    }
    if (Array.isArray(value)) {
      return { arrayValue: { values: value.map(encode) } };
    }
    return {
      mapValue: {
        fields: Object.fromEntries(
          Object.entries(value).map(([key, item]) => [key, encode(item)]),
        ),
      },
    };
  }

  async function clientCompletionUpdate(path, uid, values) {
    const mask = Object.keys(values)
      .map((key) => `updateMask.fieldPaths=${encodeURIComponent(key)}`)
      .join('&');
    const url =
      `${origin}/v1/${documents}/${path}?${mask}` +
      '&currentDocument.exists=true';
    const response = await fetch(url, {
      method: 'PATCH',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token(uid)}`,
      },
      body: JSON.stringify({
        fields: Object.fromEntries(
          Object.entries(values).map(([key, value]) => [key, encode(value)]),
        ),
      }),
      signal: AbortSignal.timeout(30000),
    });
    return { status: response.status, text: await response.text() };
  }

  function uniqueId(prefix) {
    return `${prefix}_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
  }

  describe('Actual deployed rules snapshot completion', () => {
    const studentId = 'rules-student-1';
    const verifierId = 'rules-verifier-1';

    it('denies the unchanged-mistakes client completion, then the injected server command completes', async () => {
      const competitionId = uniqueId('rules_comp');
      const sessionId = uniqueId('rules_sess');
      const compRef = db.collection('competitions').doc(competitionId);
      const sessionRef = compRef.collection('sessions').doc(sessionId);
      const progressRef = compRef.collection('progress').doc(studentId);

      const now = Date.now();
      await compRef.set({
        type: 'hifz',
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 5,
        startDate: new Date(now - 10000),
        endDate: new Date(now + 50000),
        participants: [studentId],
        participantsCount: 1,
      });

      await sessionRef.set({
        studentId,
        verifierId,
        status: 'active',
        cycleId: 'cycle-1',
        startPage: 1,
        endPage: 5,
        requiredPages: [1, 2, 3, 4, 5],
        startedAt: new Date(now - 5000),
        mistakes: { list: [] },
      });

      // CLIENT action: the mistakes map is identical to the stored value.
      const client = await clientCompletionUpdate(
        `competitions/${competitionId}/sessions/${sessionId}`,
        verifierId,
        {
          status: 'completed',
          endedAt: new Date(),
          mistakes: { list: [] },
          qualityPassed: true,
          qualityScore: 100,
          completedPages: [1],
          pageScores: { '1': 100 },
        },
      );

      assert.equal(client.status, 403, client.text);

      const deniedSession = await sessionRef.get();
      assert.equal(deniedSession.data().status, 'active');
      assert.equal(deniedSession.data().completedPages, undefined);
      assert.equal((await progressRef.get()).exists, false);

      // REPAIR: reviewed server command, injected Admin SDK + auth context.
      const repaired = await handleCompetitionCommand(
        {
          action: 'completeSession',
          competitionId,
          sessionId,
          studentId,
          completedPages: [1],
          recitedPages: [1, 2, 3, 4, 5],
          pageScores: { '1': 100 },
          mistakes: { list: [] },
          recitedCount: 5,
        },
        { auth: { uid: verifierId } },
        { db, FieldValue, now: Date.now() },
      );

      assert.equal(repaired.success, true);
      assert.deepEqual(repaired.completedPages, [1]);
      assert.deepEqual(repaired.repeatPages, [2, 3, 4, 5]);

      const completedSession = await sessionRef.get();
      assert.equal(completedSession.data().status, 'completed');
      assert.deepEqual(completedSession.data().completedPages, [1]);

      const progress = await progressRef.get();
      assert.equal(progress.exists, true);
      assert.deepEqual(progress.data().completedPages, [1]);
      assert.deepEqual(progress.data().pendingRecitationPages, [2, 3, 4, 5]);
    });
  });
}
