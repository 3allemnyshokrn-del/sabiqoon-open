'use strict';

const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const { createSocialQuotaHandlers } = require('../social_quota');

const DAY_MS = 24 * 60 * 60 * 1000;

class FakeTimestamp {
  constructor(millis) { this.millis = millis; }
  toMillis() { return this.millis; }
  toDate() { return new Date(this.millis); }
  static fromMillis(millis) { return new FakeTimestamp(millis); }
  static fromDate(date) { return new FakeTimestamp(date.getTime()); }
}

function clone(value) {
  if (value instanceof FakeTimestamp) return new FakeTimestamp(value.millis);
  if (Array.isArray(value)) return value.map(clone);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, clone(item)]));
  }
  return value;
}

class FakeDocumentSnapshot {
  constructor(ref, data) {
    this.ref = ref;
    this.id = ref.id;
    this.exists = data !== undefined;
    this._data = data === undefined ? undefined : clone(data);
  }
  data() { return this._data === undefined ? undefined : clone(this._data); }
}

class FakeQuerySnapshot {
  constructor(docs) { this.docs = docs; }
}

class FakeQuery {
  constructor(db, collectionName, filters = [], limitCount = null, cursorId = null) {
    this.db = db;
    this.collectionName = collectionName;
    this.filters = filters;
    this.limitCount = limitCount;
    this.cursorId = cursorId;
  }
  where(field, operator, value) {
    assert.equal(operator, '==');
    return new FakeQuery(this.db, this.collectionName, [...this.filters, [field, value]], this.limitCount, this.cursorId);
  }
  orderBy() { return this; }
  limit(count) { return new FakeQuery(this.db, this.collectionName, this.filters, count, this.cursorId); }
  startAfter(snapshot) { return new FakeQuery(this.db, this.collectionName, this.filters, this.limitCount, snapshot.id); }
  async get() { return this.db.readQuery(this); }
}

class FakeTransaction {
  constructor(db) { this.db = db; this.writes = []; this.documentReads = []; }
  async get(target) {
    assert.equal(this.writes.length, 0, 'Firestore requires all reads before writes');
    if (target instanceof FakeQuery) return this.db.readQuery(target);
    this.documentReads.push(target.path);
    return this.db.readDoc(target);
  }
  async getAll(...refs) { return Promise.all(refs.map((ref) => this.get(ref))); }
  set(ref, data, options) {
    this.writes.push({ type: 'set', ref, data: clone(data), merge: options?.merge === true });
  }
  create(ref, data) {
    assert.equal(this.db.readDoc(ref).exists, false);
    this.set(ref, data);
  }
  update(ref, data) { this.writes.push({ type: 'update', ref, data: clone(data) }); }
  delete(ref) { this.writes.push({ type: 'delete', ref }); }
}

class FakeFirestore {
  constructor(seed = {}) {
    this.documents = new Map(Object.entries(seed).map(([path, value]) => [path, clone(value)]));
    this.nextId = 1;
    this.committedTransactions = [];
  }
  collection(collectionName) {
    return {
      doc: (id) => {
        const docId = id || `generated-${this.nextId++}`;
        return { id: docId, path: `${collectionName}/${docId}` };
      },
      where: (field, operator, value) => new FakeQuery(this, collectionName).where(field, operator, value),
    };
  }
  async runTransaction(callback) {
    for (let attempt = 0; attempt < 2; attempt += 1) {
      const transaction = new FakeTransaction(this);
      const result = await callback(transaction);
      if (this.retryBeforeCommit?.(transaction)) continue;
      this.applyWrites(transaction.writes);
      this.committedTransactions.push(transaction);
      return result;
    }
    assert.fail('Test did not finish retrying the transaction');
  }
  readDoc(ref) { return new FakeDocumentSnapshot(ref, this.documents.get(ref.path)); }
  async readQuery(query) {
    const prefix = `${query.collectionName}/`;
    const docs = [];
    for (const [path, value] of this.documents) {
      if (!path.startsWith(prefix) || path.slice(prefix.length).includes('/')) continue;
      if (query.filters.every(([field, expected]) => value?.[field] === expected)) {
        const id = path.slice(prefix.length);
        docs.push(new FakeDocumentSnapshot({ id, path }, value));
      }
    }
    docs.sort((left, right) => left.id.localeCompare(right.id));
    const afterCursor = query.cursorId === null
      ? docs
      : docs.filter(doc => doc.id.localeCompare(query.cursorId) > 0);
    return new FakeQuerySnapshot(query.limitCount === null
      ? afterCursor
      : afterCursor.slice(0, query.limitCount));
  }
  applyWrites(writes) {
    for (const write of writes) {
      if (write.type === 'delete') {
        this.documents.delete(write.ref.path);
      } else if (write.type === 'update' && !this.documents.has(write.ref.path)) {
        throw new Error(`Missing document: ${write.ref.path}`);
      } else {
        const prior = this.documents.get(write.ref.path) || {};
        this.documents.set(write.ref.path, write.merge ? { ...prior, ...clone(write.data) } : clone(write.data));
      }
    }
  }
  values(collectionName) {
    const prefix = `${collectionName}/`;
    return [...this.documents.entries()]
      .filter(([path]) => path.startsWith(prefix) && !path.slice(prefix.length).includes('/'))
      .map(([path, data]) => ({ id: path.slice(prefix.length), data: clone(data) }));
  }
}

function createHarness({ users = {}, publicProfiles = {}, studentRequests = {}, now = Date.UTC(2026, 10, 29, 12) } = {}) {
  const seed = {};
  for (const [uid, data] of Object.entries(users)) seed[`users/${uid}`] = data;
  for (const [uid, data] of Object.entries(publicProfiles)) seed[`publicProfiles/${uid}`] = data;
  for (const [id, data] of Object.entries(studentRequests)) seed[`studentRequests/${id}`] = data;
  const db = new FakeFirestore(seed);
  let currentTime = now;
  const deps = {
    db,
    Timestamp: FakeTimestamp,
    FieldValue: { serverTimestamp: () => new FakeTimestamp(currentTime) },
    now: () => currentTime,
  };
  return {
    ...createSocialQuotaHandlers(deps),
    db,
    setNow(value) { currentTime = value; },
  };
}

function user(fullName, extra = {}) {
  return { fullName, username: fullName.toLowerCase().replaceAll(' ', ''), ...extra };
}

function auth(uid) { return { auth: { uid } }; }

function notification(recipientUid, referenceId = 'ref-1', extra = {}) {
  return {
    recipientUid,
    type: 'sessionRequest',
    title: 'طلب تسميع جديد',
    body: 'لديك طلب تسميع جديد',
    referenceId,
    ...extra,
  };
}

function hasCode(code) {
  return error => error?.code === code;
}

function assertNoSocialWrites(harness) {
  for (const collection of ['studentRequests', 'notifications', 'socialQuotas']) {
    assert.equal(harness.db.values(collection).length, 0, collection);
  }
}

describe('sendUserNotifications quota callable', () => {
  it('allows 20 notifications to one recipient, rejects the 21st, and allows another recipient', async () => {
    const harness = createHarness({ users: {
      sender: user('المرسل'), first: user('الأول'), second: user('الثاني'),
    } });

    for (let index = 0; index < 20; index += 1) {
      await harness.sendUserNotifications({ notifications: [notification('first', `r-${index}`)] }, auth('sender'));
    }
    await assert.rejects(
      harness.sendUserNotifications({ notifications: [notification('first', 'r-21')] }, auth('sender')),
      hasCode('resource-exhausted'),
    );
    assert.deepEqual(
      await harness.sendUserNotifications({ notifications: [notification('second', 'r-other')] }, auth('sender')),
      { created: 1 },
    );
    assert.equal(harness.db.values('notifications').length, 21);
    assert.equal(harness.db.documents.get('socialQuotas/n_sender_20261129').count, 21);
    assert.equal(harness.db.documents.get('socialQuotas/p_sender_first_20261129').count, 20);
  });

  it('enforces the 200 notification daily sender cap', async () => {
    const users = { sender: user('Sender') };
    for (let index = 0; index < 11; index += 1) users[`recipient-${index}`] = user(`Recipient ${index}`);
    const harness = createHarness({ users });

    for (let recipient = 0; recipient < 10; recipient += 1) {
      const notifications = Array.from({ length: 20 }, (_, index) =>
        notification(`recipient-${recipient}`, `${recipient}-${index}`));
      assert.deepEqual(await harness.sendUserNotifications({ notifications }, auth('sender')), { created: 20 });
    }
    assert.equal(harness.db.documents.get('socialQuotas/n_sender_20261129').count, 200);
    await assert.rejects(
      harness.sendUserNotifications({ notifications: [notification('recipient-10', 'overflow')] }, auth('sender')),
      hasCode('resource-exhausted'),
    );
    assert.equal(harness.db.values('notifications').length, 200);
  });

  it('resets daily counters when UTC day changes', async () => {
    const harness = createHarness({ users: { sender: user('Sender'), recipient: user('Recipient') } });
    for (let index = 0; index < 20; index += 1) {
      await harness.sendUserNotifications({ notifications: [notification('recipient', `day-1-${index}`)] }, auth('sender'));
    }
    harness.setNow(Date.UTC(2026, 10, 30, 0, 0));
    assert.deepEqual(
      await harness.sendUserNotifications({ notifications: [notification('recipient', 'day-2')] }, auth('sender')),
      { created: 1 },
    );
    assert.equal(harness.db.documents.get('socialQuotas/n_sender_20261130').count, 1);
  });

  it('rejects self and missing recipients without quota or notification writes', async () => {
    const harness = createHarness({ users: { sender: user('Sender') } });
    await assert.rejects(
      harness.sendUserNotifications({ notifications: [notification('sender')] }, auth('sender')),
      hasCode('invalid-argument'),
    );
    await assert.rejects(
      harness.sendUserNotifications({ notifications: [notification('missing')] }, auth('sender')),
      hasCode('not-found'),
    );
    assert.equal(harness.db.values('notifications').length, 0);
    assert.equal(harness.db.values('socialQuotas').length, 0);
  });

  it('rejects duplicate entries in a batch without partial writes', async () => {
    const harness = createHarness({ users: { sender: user('Sender'), recipient: user('Recipient') } });
    await assert.rejects(
      harness.sendUserNotifications({ notifications: [
        notification('recipient', 'same'), notification('recipient', 'same'),
      ] }, auth('sender')),
      hasCode('invalid-argument'),
    );
    assert.equal(harness.db.values('notifications').length, 0);
    assert.equal(harness.db.values('socialQuotas').length, 0);
  });

  it('derives sender identity from the authenticated user and ignores client senderName', async () => {
    const harness = createHarness({ users: { sender: user('الاسم المعتمد'), recipient: user('المستلم') } });
    await harness.sendUserNotifications({ notifications: [notification('recipient', 'spoof', {
      senderName: 'اسم مزيف',
    })] }, auth('sender'));
    const stored = harness.db.values('notifications')[0].data;
    assert.equal(stored.senderUid, 'sender');
    assert.equal(stored.senderName, 'الاسم المعتمد');
    assert.equal(stored.status, 'unread');
    assert.ok(stored.createdAt instanceof FakeTimestamp);
  });
});

describe('sendUserNotifications input contract', () => {
  const users = {
    student: user('Student', { role: 'student' }),
    assistant: user('Assistant', { role: 'assistant' }),
    admin: user('Admin', { role: 'admin' }),
  };

  function cancellation(name = 'أحمد', extra = {}) {
    return notification('assistant', 'ref-cancellation', {
      type: 'system',
      title: 'إلغاء طلب التسميع',
      body: `طالب التسميع ${name} ألغى الطلب. سيتم احتساب ذلك في رصيد حالات عدم الالتزام الخاصة به.`,
      ...extra,
    });
  }

  it('accepts the client cancellation template and writes only the notification and its counters', async () => {
    const harness = createHarness({ users });
    const item = cancellation();
    assert.deepEqual(
      await harness.sendUserNotifications({ notifications: [item] }, auth('student')),
      { created: 1 },
    );
    const [stored] = harness.db.values('notifications');
    for (const [field, value] of Object.entries(item)) {
      assert.equal(stored.data[field], value);
    }
    assert.deepEqual([...harness.db.documents.keys()].sort(), [
      `notifications/${stored.id}`,
      'socialQuotas/n_student_20261129',
      'socialQuotas/p_student_assistant_20261129',
      'users/admin',
      'users/assistant',
      'users/student',
    ]);
    assert.deepEqual(harness.db.values('socialQuotas').map(({ data }) => data.count), [1, 1]);
  });

  it('requires the exact cancellation title and body boundaries', async () => {
    const harness = createHarness({ users });
    const { body } = cancellation();
    for (const item of [
      cancellation('أحمد', { title: 'طلب التسميع' }),
      cancellation('أحمد', { body: `تنبيه ${body}` }),
      cancellation('أحمد', { body: `${body} تنبيه` }),
      cancellation('أحمد', { body: body.replace('أحمد ألغى', 'أحمدألغى') }),
    ]) {
      await assert.rejects(
        harness.sendUserNotifications({ notifications: [item] }, auth('student')),
        hasCode('invalid-argument'),
      );
    }
    assert.equal(harness.db.values('notifications').length, 0);
    assert.equal(harness.db.values('socialQuotas').length, 0);
  });

  it('rejects disallowed text within the cancellation name', async () => {
    const harness = createHarness({ users });
    for (const name of ['https://example.test', '<b>أحمد', 'أحمد\nمحمد']) {
      await assert.rejects(
        harness.sendUserNotifications({ notifications: [cancellation(name)] }, auth('student')),
        hasCode('invalid-argument'),
      );
    }
  });

  it('requires a cancellation name of one to 60 characters', async () => {
    const harness = createHarness({ users });
    for (const name of ['', ' ', 'أ'.repeat(61)]) {
      await assert.rejects(
        harness.sendUserNotifications({ notifications: [cancellation(name)] }, auth('student')),
        hasCode('invalid-argument'),
      );
    }
    for (const name of ['أ', 'أ'.repeat(60)]) {
      assert.deepEqual(
        await harness.sendUserNotifications({ notifications: [cancellation(name)] }, auth('student')),
        { created: 1 },
      );
    }
  });

  it('requires both the admin claim and stored admin role for free-form system notifications', async () => {
    const harness = createHarness({ users });
    const item = notification('assistant', 'ref-system', {
      type: 'system', title: 'تنبيه إداري', body: 'ستقام جلسة عامة اليوم',
    });
    for (const context of [
      auth('student'),
      auth('admin'),
      { auth: { uid: 'student', token: { admin: true } } },
    ]) {
      await assert.rejects(
        harness.sendUserNotifications({ notifications: [item] }, context),
        hasCode('invalid-argument'),
      );
    }
    assert.equal(harness.db.values('socialQuotas').length, 0);
    assert.deepEqual(await harness.sendUserNotifications({ notifications: [item] }, {
      auth: { uid: 'admin', token: { admin: true } },
    }), { created: 1 });
    assert.equal(harness.db.values('notifications').length, 1);
  });

  it('accepts every listed non-system type and rejects an unlisted type', async () => {
    const harness = createHarness({ users });
    const types = [
      'sessionRequest', 'sessionAccepted', 'sessionRejected', 'sessionRescheduled',
      'rescheduleAccepted', 'sessionEnded', 'directSessionRequest', 'relationshipRequest',
      'publicRequest', 'competitionSessionRequest', 'relationshipAccepted',
    ];
    const notifications = types.map((type) => notification('assistant', 'ref-type', { type }));
    assert.deepEqual(await harness.sendUserNotifications({ notifications }, auth('student')), {
      created: types.length,
    });
    await assert.rejects(harness.sendUserNotifications({ notifications: [
      notification('assistant', 'ref-unknown', { type: 'unlisted' }),
    ] }, auth('student')), hasCode('invalid-argument'));
    assert.equal(harness.db.values('notifications').length, types.length);
  });

  it('rejects links, markup and control characters in titles and bodies', async () => {
    const harness = createHarness({ users });
    for (const [type, context] of [
      ['sessionRequest', auth('student')],
      ['system', { auth: { uid: 'admin', token: { admin: true } } }],
    ]) {
      for (const field of ['title', 'body']) {
        for (const text of [
          'HTTP://example.test', 'https://example.test', 'WWW.example.test',
          '<b>', '</b>', '<!text>', 'نص\tآخر', 'نص\nآخر', 'نص\u2028آخر',
        ]) {
          await assert.rejects(harness.sendUserNotifications({ notifications: [
            notification('assistant', 'ref-text', { type, [field]: text }),
          ] }, context), hasCode('invalid-argument'));
        }
      }
    }
    assert.equal(harness.db.values('notifications').length, 0);
    assert.equal(harness.db.values('socialQuotas').length, 0);
  });

  it('accepts bidirectional marks in normal notifications and cancellation names', async () => {
    // The owner approved accepting bidirectional marks on 2026-12-02.
    const harness = createHarness({ users });
    const notifications = [
      notification('assistant', 'ref-bidi', {
        title: 'طلب\u200f تسميع\u200e \u202eجديد',
        body: 'لديك\u200f طلب\u200e \u202eتسميع جديد',
      }),
      cancellation('أحمد\u200f محمد'),
    ];
    assert.deepEqual(
      await harness.sendUserNotifications({ notifications }, auth('student')),
      { created: 2 },
    );
    assert.deepEqual(
      harness.db.values('notifications').map(({ data }) => ({ title: data.title, body: data.body })),
      notifications.map(({ title, body }) => ({ title, body })),
    );
  });

  it('accepts standalone angle brackets in Arabic text', async () => {
    const harness = createHarness({ users });
    const item = notification('assistant', 'ref-plain', {
      title: 'العدد < خمسة', body: 'العدد > ثلاثة',
    });
    assert.deepEqual(
      await harness.sendUserNotifications({ notifications: [item] }, auth('student')),
      { created: 1 },
    );
  });

  it('preserves the 50 notification call cap with no writes on rejection', async () => {
    const harness = createHarness({ users: { ...users, other: user('Other') } });
    const recipients = ['assistant', 'admin', 'other'];
    const notifications = Array.from({ length: 51 }, (_, index) =>
      notification(recipients[index % recipients.length], `ref-${index}`));
    await assert.rejects(
      harness.sendUserNotifications({ notifications }, auth('student')),
      hasCode('invalid-argument'),
    );
    assert.equal(harness.db.values('notifications').length, 0);
    assert.equal(harness.db.values('socialQuotas').length, 0);
    assert.deepEqual(await harness.sendUserNotifications({ notifications: notifications.slice(0, 50) },
      auth('student')), { created: 50 });
  });
});

describe('createStudentRequest quota callable', () => {
  it('rechecks that a public-search request is pending on a fanout transaction retry', async () => {
    const harness = createHarness({
      users: { student: user('Student') },
      publicProfiles: { assistant: { isPublicAssistant: true } },
    });
    const { db } = harness;
    let conflictSimulated = false;
    db.retryBeforeCommit = (transaction) => {
      if (conflictSimulated || !transaction.writes.some(({ ref }) => ref.path.startsWith('notifications/'))) return false;
      const [request] = db.values('studentRequests');
      const path = `studentRequests/${request.id}`;
      assert.deepEqual(transaction.documentReads, [path, 'users/student']);
      db.documents.set(path, { ...request.data, status: 'cancelled' });
      conflictSimulated = true;
      return true;
    };

    await harness.createStudentRequest({ type: 'public_search' }, auth('student'));
    assert.equal(conflictSimulated, true);
    assert.equal(db.values('notifications').length, 0);
    assert.equal(db.values('studentRequests').length, 1);
  });

  it('allows 20 relationship requests per user and rejects the 21st', async () => {
    const users = { student: user('Student') };
    for (let index = 0; index < 21; index += 1) users[`assistant-${index}`] = user(`Assistant ${index}`);
    const harness = createHarness({ users });

    for (let index = 0; index < 20; index += 1) {
      await harness.createStudentRequest({ type: 'relationship', assistantUid: `assistant-${index}` }, auth('student'));
    }
    await assert.rejects(
      harness.createStudentRequest({ type: 'relationship', assistantUid: 'assistant-20' }, auth('student')),
      hasCode('resource-exhausted'),
    );
    assert.equal(harness.db.values('studentRequests').length, 20);
    assert.equal(harness.db.documents.get('socialQuotas/r_student_20261129').count, 20);
  });

  it('rejects active relationship duplicates in either direction without partial writes', async () => {
    const harness = createHarness({
      users: { student: user('Student'), assistant: user('Assistant') },
      studentRequests: {
        reverse: {
          studentUid: 'assistant', assistantUid: 'student', type: 'relationship',
          status: 'accepted', initiatorUid: 'assistant',
        },
      },
    });
    await assert.rejects(
      harness.createStudentRequest({ type: 'relationship', assistantUid: 'assistant' }, auth('student')),
      hasCode('failed-precondition'),
    );
    assert.equal(harness.db.values('studentRequests').length, 1);
    assert.equal(harness.db.values('socialQuotas').length, 0);
  });

  it('derives initiator and party names from Auth and user documents', async () => {
    const harness = createHarness({
      users: { student: user('Student Name'), assistant: user('Assistant Name') },
    });
    await harness.createStudentRequest({
      type: 'relationship',
      assistantUid: 'assistant',
      initiatorUid: 'spoofed-initiator',
      studentName: 'Spoofed Student',
      assistantName: 'Spoofed Assistant',
    }, auth('student'));
    const request = harness.db.values('studentRequests')[0].data;
    const notification = harness.db.values('notifications')[0].data;
    assert.equal(request.studentUid, 'student');
    assert.equal(request.assistantUid, 'assistant');
    assert.equal(request.initiatorUid, 'student');
    assert.equal(request.studentName, 'Student Name');
    assert.equal(request.assistantName, 'Assistant Name');
    assert.equal(notification.senderName, 'Student Name');
    assert.equal(notification.body, 'يرغب Student Name في إضافتك كمساعد له في التسميع');
  });

  it('preserves assistant-initiated offers without using notification quota and checks the actor', async () => {
    const harness = createHarness({
      users: { student: user('Student Name'), assistant: user('Assistant Name') },
    });
    const senderQuota = 'socialQuotas/n_assistant_20261129';
    const recipientQuota = 'socialQuotas/p_assistant_student_20261129';
    harness.db.documents.set(senderQuota, { count: 200 });
    harness.db.documents.set(recipientQuota, { count: 20 });
    await harness.createStudentRequest({
      type: 'relationship',
      studentUid: 'student',
      assistantUid: 'assistant',
      initiatorUid: 'student',
    }, auth('assistant'));
    const request = harness.db.values('studentRequests')[0].data;
    assert.equal(request.studentUid, 'student');
    assert.equal(request.assistantUid, 'assistant');
    assert.equal(request.initiatorUid, 'assistant');
    assert.equal(harness.db.values('notifications').length, 0);
    assert.equal(harness.db.documents.get(senderQuota).count, 200);
    assert.equal(harness.db.documents.get(recipientQuota).count, 20);
    assert.equal(harness.db.documents.get('socialQuotas/r_assistant_20261129').count, 1);
    await assert.rejects(
      harness.createStudentRequest({
        type: 'relationship', studentUid: 'student', assistantUid: 'other',
      }, auth('outsider')),
      hasCode('permission-denied'),
    );
  });

  it('limits public search to two requests in 30 days and restores quota after the window', async () => {
    const harness = createHarness({ users: { student: user('Student', { gender: 'ذكر' }) } });
    await harness.createStudentRequest({ type: 'public_search' }, auth('student'));
    harness.setNow(Date.UTC(2026, 10, 30, 12));
    await harness.createStudentRequest({ type: 'public_search' }, auth('student'));
    await assert.rejects(
      harness.createStudentRequest({ type: 'public_search' }, auth('student')),
      hasCode('resource-exhausted'),
    );
    assert.equal(harness.db.values('studentRequests').length, 2);
    harness.setNow(Date.UTC(2026, 11, 31, 12));
    await harness.createStudentRequest({ type: 'public_search' }, auth('student'));
    assert.equal(harness.db.values('studentRequests').length, 3);
  });

  it('fans out only to public assistants with matching gender, defaulting empty gender to male', async () => {
    const profiles = {
      student: { isPublicAssistant: true, gender: 'ذكر' },
      male: { isPublicAssistant: true, gender: 'ذكر' },
      female: { isPublicAssistant: true, gender: 'أنثى' },
      empty: { isPublicAssistant: true, gender: '' },
      private: { isPublicAssistant: false, gender: 'ذكر' },
    };
    const users = { student: user('Student', { gender: '' }) };
    for (const uid of Object.keys(profiles)) {
      if (uid !== 'student') users[uid] = user(uid);
    }
    const harness = createHarness({ users, publicProfiles: profiles });
    await harness.createStudentRequest({ type: 'public_search', studentUid: 'spoof' }, auth('student'));
    const notifications = harness.db.values('notifications');
    assert.deepEqual(notifications.map(item => item.data.recipientUid).sort(), ['empty', 'male']);
    assert.ok(notifications.every(item => item.data.studentUid === undefined));
    assert.equal(harness.db.values('socialQuotas').some(({ id }) => id.startsWith('n_') || id.startsWith('p_')), false);
    const request = harness.db.values('studentRequests')[0].data;
    assert.equal(request.studentGender, 'ذكر');
    assert.equal(request.studentUid, 'student');
  });

  it('does not send a public-search notice to the student\'s current assistants', async () => {
    const profiles = {
      student: { isPublicAssistant: true, gender: 'ذكر' },
      current: { isPublicAssistant: true, gender: 'ذكر' },
      fresh: { isPublicAssistant: true, gender: 'ذكر' },
    };
    const users = {
      student: user('Student', { gender: 'ذكر', assistants: ['current'] }),
      current: user('Current'),
      fresh: user('Fresh'),
    };
    const harness = createHarness({ users, publicProfiles: profiles });
    await harness.createStudentRequest({ type: 'public_search' }, auth('student'));
    const notifications = harness.db.values('notifications');
    assert.deepEqual(notifications.map(item => item.data.recipientUid), ['fresh']);
    assert.equal(notifications[0].data.title, 'طلب إضافة مساعد عام');
  });

  it('splits public-search fanout into batches of at most 400', async () => {
    const profiles = Object.fromEntries(Array.from({ length: 401 }, (_, index) => [
      `assistant-${String(index).padStart(3, '0')}`,
      { isPublicAssistant: true, gender: 'ذكر' },
    ]));
    const harness = createHarness({
      users: { student: user('Student', { gender: 'ذكر' }) },
      publicProfiles: profiles,
    });
    await harness.createStudentRequest({ type: 'public_search' }, auth('student'));
    assert.equal(harness.db.values('notifications').length, 401);
    const fanoutTransactions = harness.db.committedTransactions.filter(({ writes }) =>
      writes.some(({ ref }) => ref.path.startsWith('notifications/')));
    assert.deepEqual(fanoutTransactions.map(({ writes }) => writes.length), [400, 1]);
    // Each fanout page also reads the student's assistants list once, inside its transaction.
    assert.deepEqual(fanoutTransactions.map(({ documentReads }) => documentReads.length), [2, 2]);
    assert.deepEqual(harness.db.values('notifications').map(({ data }) => data.recipientUid), Object.keys(profiles));
  });

  it('counts search requests and daily request quota atomically on quota rejection', async () => {
    const users = { student: user('Student') };
    for (let index = 0; index < 20; index += 1) users[`assistant-${index}`] = user(`Assistant ${index}`);
    const harness = createHarness({ users });
    for (let index = 0; index < 20; index += 1) {
      await harness.createStudentRequest({ type: 'relationship', assistantUid: `assistant-${index}` }, auth('student'));
    }
    const beforeRequests = harness.db.values('studentRequests').length;
    const beforeQuotas = harness.db.values('socialQuotas').length;
    await assert.rejects(
      harness.createStudentRequest({ type: 'public_search' }, auth('student')),
      hasCode('resource-exhausted'),
    );
    assert.equal(harness.db.values('studentRequests').length, beforeRequests);
    assert.equal(harness.db.values('socialQuotas').length, beforeQuotas);
  });
});
