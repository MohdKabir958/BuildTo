import 'dart:typed_data';

/// The one product-photo detector shared by the catalog editor and the
/// photo-review screen. It matches the backend sniffing rules exactly:
/// full PNG signature, GIF87a/GIF89a only, and case-sensitive ISO-BMFF
/// `ftyp` brands (an uppercase `HEIC` brand is not a HEIC photo).
/// Unknown bytes return null; callers must reject them instead of
/// trusting a picker-supplied mime type or a default.
const supplierProductPhotoTypes = <String>{
  'image/jpeg',
  'image/png',
  'image/webp',
  'image/gif',
  'image/bmp',
  'image/heic',
  'image/heif',
  'image/avif',
};

/// Internal rejection code; screens show the localized
/// SplyzoStrings.photoTypeHint instead of this text.
const supplierPhotoTypeHint = 'unsupported_photo_type';

bool _ascii(Uint8List bytes, int start, String text) {
  if (bytes.length < start + text.length) return false;
  for (var i = 0; i < text.length; i++) {
    if (bytes[start + i] != text.codeUnitAt(i)) return false;
  }
  return true;
}

String? supplierDetectPhotoType(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  const pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  if (bytes.length >= pngSignature.length &&
      pngSignature.indexed.every((e) => bytes[e.$1] == e.$2)) {
    return 'image/png';
  }
  if (_ascii(bytes, 0, 'RIFF') && _ascii(bytes, 8, 'WEBP')) {
    return 'image/webp';
  }
  if (_ascii(bytes, 0, 'GIF87a') || _ascii(bytes, 0, 'GIF89a')) {
    return 'image/gif';
  }
  if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4d) {
    return 'image/bmp';
  }
  if (bytes.length >= 12 && _ascii(bytes, 4, 'ftyp')) {
    // Case-sensitive on purpose: brands are registered lowercase.
    final brand = String.fromCharCodes(bytes.sublist(8, 12));
    if (brand == 'avif' || brand == 'avis') return 'image/avif';
    if (const {
      'heic',
      'heix',
      'hevc',
      'hevx',
      'heim',
      'heis',
    }.contains(brand)) {
      return 'image/heic';
    }
    if (const {'heif', 'mif1', 'msf1'}.contains(brand)) return 'image/heif';
  }
  return null;
}

/// True when [declared] may be sent for [bytes]: the declared type is on
/// the allowlist and the bytes really are that type (HEIC/HEIF count as
/// one family, matching the backend).
bool supplierPhotoTypeMatches(Uint8List bytes, String declared) {
  if (!supplierProductPhotoTypes.contains(declared)) return false;
  final detected = supplierDetectPhotoType(bytes);
  if (detected == null) return false;
  if (detected == declared) return true;
  const heifFamily = {'image/heic', 'image/heif'};
  return heifFamily.contains(detected) && heifFamily.contains(declared);
}
