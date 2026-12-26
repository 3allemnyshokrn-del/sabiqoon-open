'use strict';

// A password account without Gmail signs in with a synthetic address built
// from its username. An email local part must be ASCII, so a username that
// is not already a plain ASCII local part is stored as "xn--" + its RFC 3492
// Punycode, the encoding internationalized domain names use. The client
// (lib/core/utils/password_account.dart) builds the same alias.

const usernameDomain = '@users.sabiqoon.web.app';
const asciiLocalPart = /^[a-z0-9_+-]+(?:\.[a-z0-9_+-]+)*$/;
// Arabic letters (without tatweel or diacritics), Arabic-Indic digits,
// English letters, digits, dot, underscore and hyphen. Mirrors
// isPasswordUsername in lib/core/utils/password_account.dart.
const usernameChars = '[a-z0-9_\\-\u0621-\u063A\u0641-\u064A\u0660-\u0669]+';
const usernamePattern = new RegExp(`^${usernameChars}(?:\\.${usernameChars})*$`);

const base = 36;
const tMin = 1;
const tMax = 26;
const skew = 38;
const damp = 700;
const initialBias = 72;
const initialN = 128;

function adapt(delta, numPoints, firstTime) {
  let d = firstTime ? Math.floor(delta / damp) : Math.floor(delta / 2);
  d += Math.floor(d / numPoints);
  let k = 0;
  while (d > Math.floor(((base - tMin) * tMax) / 2)) {
    d = Math.floor(d / (base - tMin));
    k += base;
  }
  return k + Math.floor(((base - tMin + 1) * d) / (d + skew));
}

function digit(d) {
  return String.fromCharCode(d < 26 ? 97 + d : 22 + d);
}

function punycodeEncode(input) {
  const codePoints = Array.from(input, (c) => c.codePointAt(0));
  let output = codePoints.filter((c) => c < 0x80).map((c) => String.fromCharCode(c)).join('');
  const basicLength = output.length;
  let handled = basicLength;
  if (basicLength > 0) output += '-';
  let n = initialN;
  let delta = 0;
  let bias = initialBias;
  while (handled < codePoints.length) {
    const m = Math.min(...codePoints.filter((c) => c >= n));
    delta += (m - n) * (handled + 1);
    n = m;
    for (const c of codePoints) {
      if (c < n) delta++;
      if (c === n) {
        let q = delta;
        for (let k = base; ; k += base) {
          const t = k <= bias ? tMin : k >= bias + tMax ? tMax : k - bias;
          if (q < t) break;
          output += digit(t + ((q - t) % (base - t)));
          q = Math.floor((q - t) / (base - t));
        }
        output += digit(q);
        bias = adapt(delta, handled + 1, handled === basicLength);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return output;
}

/** The local part of the synthetic sign-in address for a normalized username. */
function usernameAliasLocalPart(username) {
  if (username.length <= 64 && asciiLocalPart.test(username)) return username;
  return `xn--${punycodeEncode(username)}`;
}

/** Whether a normalized username follows the rule for new usernames. */
function isValidUsername(username) {
  return usernamePattern.test(username) && !username.startsWith('xn--') &&
    usernameAliasLocalPart(username).length <= 64;
}

function usernameAliasEmail(username) {
  return `${usernameAliasLocalPart(username)}${usernameDomain}`;
}

module.exports = {isValidUsername, punycodeEncode, usernameAliasEmail, usernameAliasLocalPart, usernameDomain};
