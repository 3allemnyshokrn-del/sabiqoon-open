'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { handleCreateAgoraRtcToken } = require('../agora_token');

const sessionId = 'session-007!room';
const appId = '1234567890abcdef1234567890abcdef';
const certificate = 'abcdef0123456789abcdef0123456789';
const session = { studentUid: 'student-1', assistantUid: 'assistant-1' };

function createHarness(options = {}) {
  const sessionValue = Object.hasOwn(options, 'session') ? options.session : session;
  const settings = Object.hasOwn(options, 'settings') ? options.settings : { agoraAppId: appId };
  const documents = new Map();
  if (sessionValue !== undefined) documents.set(`sessions/${sessionId}`, sessionValue);
  if (settings !== undefined) documents.set('settings/general', settings);
  return {
    db: {
      collection(collectionName) {
        return {
          doc(documentId) {
            const path = `${collectionName}/${documentId}`;
            return {
              get: async () => ({
                exists: documents.has(path),
                data: () => documents.has(path) ? { ...documents.get(path) } : undefined,
              }),
            };
          },
        };
      },
    },
  };
}

function invoke({
  data = { sessionId, uid: 7 },
  context = { auth: { uid: 'assistant-1' } },
  harness = createHarness(),
  appCertificate = certificate,
} = {}) {
  return handleCreateAgoraRtcToken(data, context, {
    db: harness.db,
    appCertificate,
    now: () => 1700000000,
  });
}

describe('createAgoraRtcToken callable handler', () => {
  it('participant gets a publisher token for the cleaned channel name', async () => {
    const result = await invoke();
    assert.equal(typeof result.token, 'string');
    assert.ok(result.token.startsWith('007'));
    assert.equal(result.channelName, 'session007room');
    assert.equal(result.appId, appId);
    assert.equal(result.uid, 7);
    assert.equal(result.expiresAt, 1700003600);
  });

  it('two calls for the same session return different tokens', async () => {
    const first = await invoke();
    const second = await invoke();
    assert.notEqual(first.token, second.token);
  });

  it('non-participant is refused with permission-denied', async () => {
    await assert.rejects(
      invoke({ context: { auth: { uid: 'outsider' } } }),
      { code: 'permission-denied' },
    );
  });

  it('missing session is refused with not-found', async () => {
    await assert.rejects(
      invoke({ harness: createHarness({ session: undefined }) }),
      { code: 'not-found' },
    );
  });

  it('unauthenticated caller is refused with unauthenticated', async () => {
    await assert.rejects(invoke({ context: {} }), { code: 'unauthenticated' });
  });

  it('invalid uid is refused with invalid-argument', async () => {
    for (const uid of [-1, 4294967296, 1.5, '7']) {
      await assert.rejects(
        invoke({ data: { sessionId, uid } }),
        { code: 'invalid-argument' },
      );
    }
  });

  it('sessionId with a slash is refused with invalid-argument', async () => {
    await assert.rejects(
      invoke({ data: { sessionId: 'session/room', uid: 7 } }),
      { code: 'invalid-argument' },
    );
  });

  it('missing certificate is refused with failed-precondition', async () => {
    await assert.rejects(invoke({ appCertificate: '' }), {
      code: 'failed-precondition',
      message: 'Agora is not configured',
    });
  });

  it('certificate is never returned in the response', async () => {
    const result = await invoke();
    assert.equal(Object.values(result).includes(certificate), false);
  });
});
