const usernameEmailSuffix = '@users.sabiqoon.web.app';

/// The server's answer about a username: whether it is free, and for a taken
/// one up to three free alternatives.
typedef UsernameCheck = ({bool available, List<String> suggestions});

const usernameRuleMessage =
    'اسم المستخدم يقبل الحروف العربية أو الإنجليزية والأرقام، والنقطة (.) '
    'والشرطة (-) والشرطة السفلية (_)، بدون مسافات أو تشكيل أو رموز أخرى.';

/// Prefix of a synthetic sign-in alias that holds a Punycode-encoded username.
const _aliasPrefix = 'xn--';

final _asciiLocalPart = RegExp(r'^[a-z0-9_+-]+(?:\.[a-z0-9_+-]+)*$');

/// Arabic letters (without tatweel or diacritics), Arabic-Indic digits,
/// English letters, digits, dot, underscore and hyphen.
final _passwordUsername = RegExp(
  r'^[a-z0-9_\-\u0621-\u063A\u0641-\u064A\u0660-\u0669]+'
  r'(?:\.[a-z0-9_\-\u0621-\u063A\u0641-\u064A\u0660-\u0669]+)*$',
);

String normalizeUsername(String value) => value.trim().toLowerCase();

/// The local part of the synthetic sign-in address for [username].
///
/// An email local part must be ASCII. A plain ASCII username keeps its
/// existing alias; any other username, such as an Arabic one, becomes
/// "xn--" + its RFC 3492 Punycode, as internationalized domain names do.
/// functions/username_alias.js builds the same alias on the server.
String usernameAliasLocalPart(String username) {
  final normalized = normalizeUsername(username);
  if (normalized.length <= 64 && _asciiLocalPart.hasMatch(normalized)) {
    return normalized;
  }
  return '$_aliasPrefix${punycodeEncode(normalized)}';
}

String passwordLoginEmail(String value) {
  final identifier = normalizeUsername(value);
  return identifier.contains('@')
      ? identifier
      : '${usernameAliasLocalPart(identifier)}$usernameEmailSuffix';
}

String? usernameFromLoginEmail(String? email) {
  if (email == null || !email.endsWith(usernameEmailSuffix)) return null;
  final local = email.substring(0, email.length - usernameEmailSuffix.length);
  if (!local.startsWith(_aliasPrefix)) return local;
  return punycodeDecode(local.substring(_aliasPrefix.length)) ?? local;
}

bool isGmailAddress(String value) => RegExp(
  r'^[a-z0-9_+%-]+(?:\.[a-z0-9_+%-]+)*@gmail\.com$',
  caseSensitive: false,
).hasMatch(value.trim());

/// Whether [value] follows the rule for a new username: Arabic or English
/// letters, digits, dot, underscore and hyphen, with no leading, trailing or
/// doubled dot, and a sign-in alias that fits an email address. The server
/// enforces the same rule (functions/username_alias.js).
bool isPasswordUsername(String value) {
  final username = normalizeUsername(value);
  if (!_passwordUsername.hasMatch(username)) return false;
  // An ASCII "xn--" name would collide with the alias of an encoded name.
  if (username.startsWith(_aliasPrefix)) return false;
  return usernameAliasLocalPart(username).length <= 64;
}

// RFC 3492 Punycode.
const _base = 36;
const _tMin = 1;
const _tMax = 26;
const _skew = 38;
const _damp = 700;
const _initialBias = 72;
const _initialN = 128;

int _adapt(int delta, int numPoints, bool firstTime) {
  var d = firstTime ? delta ~/ _damp : delta ~/ 2;
  d += d ~/ numPoints;
  var k = 0;
  while (d > ((_base - _tMin) * _tMax) ~/ 2) {
    d ~/= _base - _tMin;
    k += _base;
  }
  return k + ((_base - _tMin + 1) * d) ~/ (d + _skew);
}

int _threshold(int k, int bias) => k <= bias
    ? _tMin
    : k >= bias + _tMax
    ? _tMax
    : k - bias;

String _digit(int d) => String.fromCharCode(d < 26 ? 97 + d : 22 + d);

int? _digitValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 22;
  if (c >= 0x61 && c <= 0x7A) return c - 0x61;
  if (c >= 0x41 && c <= 0x5A) return c - 0x41;
  return null;
}

String punycodeEncode(String input) {
  final codePoints = input.runes.toList();
  final output = StringBuffer();
  for (final c in codePoints) {
    if (c < 0x80) output.writeCharCode(c);
  }
  final basicLength = output.length;
  var handled = basicLength;
  if (basicLength > 0) output.write('-');
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  while (handled < codePoints.length) {
    final m = codePoints.where((c) => c >= n).reduce((a, b) => a < b ? a : b);
    delta += (m - n) * (handled + 1);
    n = m;
    for (final c in codePoints) {
      if (c < n) delta++;
      if (c == n) {
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = _threshold(k, bias);
          if (q < t) break;
          output.write(_digit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        output.write(_digit(q));
        bias = _adapt(delta, handled + 1, handled == basicLength);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return output.toString();
}

/// Decodes RFC 3492 Punycode, or returns null for malformed input.
String? punycodeDecode(String input) {
  final delimiter = input.lastIndexOf('-');
  final output = <int>[];
  for (var j = 0; j < (delimiter < 0 ? 0 : delimiter); j++) {
    final c = input.codeUnitAt(j);
    if (c >= 0x80) return null;
    output.add(c);
  }
  var n = _initialN;
  var bias = _initialBias;
  var i = 0;
  var index = delimiter < 0 ? 0 : delimiter + 1;
  while (index < input.length) {
    final oldI = i;
    var w = 1;
    for (var k = _base; ; k += _base) {
      if (index >= input.length) return null;
      final d = _digitValue(input.codeUnitAt(index++));
      if (d == null) return null;
      i += d * w;
      final t = _threshold(k, bias);
      if (d < t) break;
      w *= _base - t;
      if (w > 0x10FFFF * _base) return null;
    }
    bias = _adapt(i - oldI, output.length + 1, oldI == 0);
    n += i ~/ (output.length + 1);
    if (n > 0x10FFFF) return null;
    i %= output.length + 1;
    output.insert(i, n);
    i++;
  }
  return String.fromCharCodes(output);
}
