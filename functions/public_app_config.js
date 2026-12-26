const NEVER_PUBLIC_FIELDS = new Set(['geminiApiKey', 'aiQuestionApiKey']);

function buildPublicAppConfig(appData, allowlist) {
  const source = appData && typeof appData === 'object' && !Array.isArray(appData) ?
    appData : {};
  const allowedFields = new Set(
    (Array.isArray(allowlist) ? allowlist : allowlist instanceof Set ? [...allowlist] : [])
      .filter((field) => typeof field === 'string'),
  );
  const entries = [];
  const copied = [];
  const excluded = [];

  for (const field of Object.keys(source)) {
    if (allowedFields.has(field) && !NEVER_PUBLIC_FIELDS.has(field)) {
      entries.push([field, source[field]]);
      copied.push(field);
    } else {
      excluded.push(field);
    }
  }

  return { data: Object.fromEntries(entries), copied, excluded };
}

// Plan the public document write: allowlisted fields are merged in, and any
// field already present in the public document that is not allowlisted is
// reported in staleFields so the caller can delete it.
function planPublicConfigWrite(appData, publicData, allowlist) {
  const { data, copied, excluded } = buildPublicAppConfig(appData, allowlist);
  const allowed = new Set(
    (Array.isArray(allowlist) ? allowlist : allowlist instanceof Set ? [...allowlist] : [])
      .filter((field) => typeof field === 'string'),
  );
  const current = publicData && typeof publicData === 'object' && !Array.isArray(publicData) ?
    publicData : {};
  const staleFields = Object.keys(current).filter((field) => !allowed.has(field));
  return { data, copied, excluded, staleFields };
}

module.exports = { buildPublicAppConfig, planPublicConfigWrite };
