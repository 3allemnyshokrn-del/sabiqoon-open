"use strict";

const { createHash } = require("node:crypto");

function inboxEventId(event, recipientUid) {
  return createHash("sha256").update(JSON.stringify([event, recipientUid])).digest("hex");
}

function inboxWrite(db, notification, event, serverTimestamp) {
  const { recipientUid, ...details } = notification;
  const id = inboxEventId(event, recipientUid);
  return {
    ref: db.collection("notifications").doc(id),
    data: {
      senderUid: "",
      senderName: "سابقون",
      ...details,
      recipientUid,
      status: "unread",
      createdAt: serverTimestamp(),
    },
  };
}

function isNotificationPair(senderUid, recipientUid) {
  return senderUid !== recipientUid && [senderUid, recipientUid].every((uid) =>
    typeof uid === "string" && uid.length > 0 && uid.length <= 128 && !uid.includes("/"));
}

function recitationAcceptance(requestId, request) {
  if (request?.status === "scheduled_accepted" && typeof request.claimedBy === "string" && request.claimedBy) {
    return {
      senderUid: request.claimedBy,
      senderName: request.assistantName,
      event: ["recitation-accepted", requestId, request.claimedBy, "scheduled"],
    };
  }
  const pending = request?.pendingAcceptance;
  if (request?.status !== "open" || typeof pending?.assistantUid !== "string" || !pending.assistantUid) return null;
  const acceptedAt = pending.acceptedAt;
  const stamp = typeof acceptedAt?.toMillis === "function" ? acceptedAt.toMillis()
    : acceptedAt instanceof Date ? acceptedAt.getTime() : null;
  return {
    senderUid: pending.assistantUid,
    senderName: pending.assistantName,
    event: ["recitation-accepted", requestId, pending.assistantUid, stamp],
  };
}

async function recordInboxEvent(db, notification, event, serverTimestamp) {
  await db.runTransaction(async (transaction) => {
    const { ref, data } = inboxWrite(db, notification, event, serverTimestamp);
    const existing = await transaction.get(ref);
    if (!existing.exists) transaction.create(ref, data);
  });
}

module.exports = { inboxEventId, inboxWrite, recordInboxEvent, isNotificationPair, recitationAcceptance };
