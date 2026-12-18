import 'package:file_selector/file_selector.dart';

/// Shared file type filters for InkFrame Mobile file pickers.
///
/// On iOS, `file_selector_ios` rejects any non-wildcard [XTypeGroup] without
/// non-empty `uniformTypeIdentifiers`, and custom UTIs must be declared in
/// `ios/Runner/Info.plist` so `UTType(_:)` resolves them at runtime.
abstract final class InkFrameFileTypes {
  /// Exported UTI for InkFrame `.ifw` (ZIP-based) firmware packages.
  static const String ifwUti = 'com.inkframe.ifw';

  /// Imported UTI for `.pem` public key files used for OTA signature verification.
  static const String pemUti = 'org.openssl.pem';

  /// Accepted image formats for editing (PNG, JPEG, WebP).
  static const XTypeGroup image = XTypeGroup(
    label: 'Images',
    extensions: ['png', 'jpg', 'jpeg', 'webp'],
    mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
    uniformTypeIdentifiers: [
      'public.png',
      'public.jpeg',
      'org.webmproject.webp',
    ],
  );

  /// Accepted firmware package format (`.ifw` only).
  static const XTypeGroup ifwPackage = XTypeGroup(
    label: 'IFW Package',
    extensions: ['ifw'],
    uniformTypeIdentifiers: [ifwUti],
  );

  /// Accepted OTA verification public key format (`.pem` only).
  static const XTypeGroup pemPublicKey = XTypeGroup(
    label: 'PEM Public Key',
    extensions: ['pem'],
    uniformTypeIdentifiers: [pemUti],
  );
}
