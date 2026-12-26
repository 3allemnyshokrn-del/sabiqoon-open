'use strict';

const IMAGE_LIMITS = Object.freeze({
  avatar: 3 * 1024 * 1024,
  feedback: 2 * 1024 * 1024,
});

function detectImageType(bytes) {
  if (!Buffer.isBuffer(bytes) || bytes.length < 12) return null;

  if (bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))) {
    return {extension: 'png', contentType: 'image/png'};
  }
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return {extension: 'jpg', contentType: 'image/jpeg'};
  }
  if (bytes.toString('ascii', 0, 4) === 'RIFF' &&
      bytes.toString('ascii', 8, 12) === 'WEBP') {
    return {extension: 'webp', contentType: 'image/webp'};
  }
  const gifHeader = bytes.toString('ascii', 0, 6);
  if (gifHeader === 'GIF87a' || gifHeader === 'GIF89a') {
    return {extension: 'gif', contentType: 'image/gif'};
  }
  return null;
}

function validateImageBase64(imageBase64, purpose) {
  const maxBytes = IMAGE_LIMITS[purpose];
  if (!maxBytes) throw new TypeError('Unsupported image purpose.');
  if (typeof imageBase64 !== 'string' || imageBase64.length === 0) {
    throw new TypeError('أرفق صورة صالحة.');
  }
  const maxEncodedLength = Math.ceil(maxBytes / 3) * 4;
  if (imageBase64.length > maxEncodedLength ||
      imageBase64.length % 4 !== 0 ||
      !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(imageBase64)) {
    throw new TypeError('حجم الصورة أو ترميزها غير صالح.');
  }

  const bytes = Buffer.from(imageBase64, 'base64');
  if (bytes.length === 0 || bytes.length > maxBytes ||
      bytes.toString('base64') !== imageBase64) {
    throw new TypeError('حجم الصورة أو ترميزها غير صالح.');
  }
  const detected = detectImageType(bytes);
  if (!detected) {
    throw new TypeError('نوع الصورة غير مدعوم. استخدم PNG أو JPEG أو WebP أو GIF.');
  }
  return {...detected, bytes};
}

module.exports = {IMAGE_LIMITS, detectImageType, validateImageBase64};
