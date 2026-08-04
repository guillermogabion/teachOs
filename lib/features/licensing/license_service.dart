import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../core/database/database_service.dart';

class LicenseService extends ChangeNotifier {
  LicenseService._internal();
  static final LicenseService instance = LicenseService._internal();

  static const _baseUrl = 'https://teach-os-backend-web.onrender.com/api';
  static const _activateEndpoint = '$_baseUrl/licenses/activate';
  static const _validateEndpoint = '$_baseUrl/licenses/validate';

  // Legacy SharedPreferences keys -- only read once, to migrate anyone
  // who already had a license state stored before this moved to the
  // database. Nothing writes to these anymore.
  static const _legacyPrefsStateKey = 'license_state_v1';
  static const _legacyPrefsDeviceIdKey = 'license_device_id';

  // BETA: every fresh install (nothing in the license_state table yet)
  // is auto-granted this much time, fully unlocked, no key/email needed.
  // To turn this off once the beta period ends, delete the
  // _grantBetaLicense() call in load() below (and this constant/method)
  // so new installs fall through to the normal "not activated" state.
  static const Duration _betaLicenseDuration = Duration(days: 90);

  bool _isActivated = false;
  bool get isActivated => _isActivated;

  bool _isLoaded = false;
  bool get isLoaded => _isLoaded;

  // True for a locally-granted beta trial rather than a real
  // server-issued license. Nothing to revalidate or offline-lock against,
  // since there's no backend record of it -- it's purely time-limited.
  bool _isBeta = false;
  bool get isBeta => _isBeta;

  String? _licenseKey;
  String? _email;
  String? _status;
  String? _planName;
  int? _maxDevices;
  DateTime? _activatedAt;
  DateTime? _expiresAt;
  DateTime? _lastValidatedAt;
  String? _deviceId;

  Timer? _dailyValidationTimer;

  String? get status => _status;
  String? get planName => _planName;
  DateTime? get expiresAt => _expiresAt;

  /// Days left on a beta trial, or null if there's no active beta license
  /// (either never granted, already expired, or upgraded to a real key).
  /// Handy for a small "Beta · N days left" indicator in the UI.
  int? get betaDaysRemaining {
    if (!_isBeta || !_isActivated || _expiresAt == null) return null;
    final remaining = _expiresAt!.difference(DateTime.now()).inDays;
    return remaining < 0 ? 0 : remaining;
  }

  static const Set<String> _gatedFeatures = {
    'calendar',
    'gradebook',
    'omr',
    'assessment',
  };

  /// Check if the user has been offline for 15+ days. Never true for a
  /// beta license -- there's no server backing it to go stale against, so
  /// gating purely on the 3-month [_expiresAt] is the whole story for beta.
  bool get isOfflineLocked {
    if (!_isActivated || _isBeta || _lastValidatedAt == null) return false;
    final daysOffline = DateTime.now().difference(_lastValidatedAt!).inDays;
    return daysOffline >= 15;
  }

  Future<void> load() async {
    if (_isLoaded) {
      _setupDailyValidationTimer();
      return;
    }

    final db = await DatabaseService.instance.database;
    final rows = await db.query(
      'license_state',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );

    if (rows.isEmpty) {
      // Nothing in the database yet. Before treating this as a fresh
      // install, check whether there's a pre-migration state sitting in
      // SharedPreferences from an earlier version of the app -- don't
      // want to hand out a fresh beta grant on top of a real activation.
      final migrated = await _migrateLegacyPrefsStateIfPresent();
      if (!migrated) {
        _deviceId = const Uuid().v4();
        await _grantBetaLicense();
      }
    } else {
      final row = rows.first;
      _deviceId = row['device_id'] as String? ?? const Uuid().v4();
      _licenseKey = row['license_key'] as String?;
      _email = row['email'] as String?;
      _status = row['status'] as String?;
      _planName = row['plan_name'] as String?;
      _maxDevices = row['max_devices'] as int?;
      _activatedAt = _parseDate(row['activated_at']);
      _expiresAt = _parseDate(row['expires_at']);
      _lastValidatedAt = _parseDate(row['last_validated_at']);
      _isActivated = (row['is_activated'] as int? ?? 0) == 1;
      _isBeta = (row['is_beta'] as int? ?? 0) == 1;
    }

    if (_isActivated &&
        _expiresAt != null &&
        _expiresAt!.isBefore(DateTime.now())) {
      _isActivated = false;
      _status = _isBeta ? 'BETA_EXPIRED' : 'EXPIRED';
      await _persist();
    }

    _isLoaded = true;
    notifyListeners();

    // Automatically check on app load, then schedule the 7 AM timer. A
    // beta grant has no server record, so there's nothing to revalidate.
    if (!_isBeta) {
      unawaited(revalidate());
    }
    _setupDailyValidationTimer();
  }

  /// One-time migration for installs that already had a license saved
  /// under the old SharedPreferences-based storage. Returns true if a
  /// state was found and carried over (in which case the DB row is now
  /// populated and the old prefs entries are cleared), false if there
  /// was nothing to migrate.
  Future<bool> _migrateLegacyPrefsStateIfPresent() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_legacyPrefsStateKey);
    if (raw == null) return false;

    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _deviceId = prefs.getString(_legacyPrefsDeviceIdKey) ?? const Uuid().v4();
      _licenseKey = map['licenseKey'] as String?;
      _email = map['email'] as String?;
      _status = map['status'] as String?;
      _planName = map['planName'] as String?;
      _maxDevices = map['maxDevices'] as int?;
      _activatedAt = _parseDate(map['activatedAt']);
      _expiresAt = _parseDate(map['expiresAt']);
      _lastValidatedAt = _parseDate(map['lastValidatedAt']);
      _isActivated = map['isActivated'] as bool? ?? false;
      _isBeta = map['isBeta'] as bool? ?? false;

      await _persist();
      await prefs.remove(_legacyPrefsStateKey);
      await prefs.remove(_legacyPrefsDeviceIdKey);
      debugPrint(
        'LicenseService: migrated legacy SharedPreferences state into the database.',
      );
      return true;
    } catch (e) {
      debugPrint('LicenseService: failed to migrate legacy state: $e');
      return false;
    }
  }

  /// BETA: grants a 3-month, fully-unlocked license stored in the
  /// database, no server call involved. See the comment on
  /// [_betaLicenseDuration] for how to retire this once the beta period
  /// is over.
  Future<void> _grantBetaLicense() async {
    _isBeta = true;
    _isActivated = true;
    _status = 'BETA';
    _planName = 'Beta Access';
    _activatedAt = DateTime.now();
    _expiresAt = DateTime.now().add(_betaLicenseDuration);
    await _persist();
    debugPrint('LicenseService: granted beta license, expires $_expiresAt');
  }

  /// Schedules a background validation exactly at the next 7:00 AM
  void _setupDailyValidationTimer() {
    _dailyValidationTimer?.cancel();
    if (!_isActivated || _isBeta) return;

    final now = DateTime.now();
    var next7AM = DateTime(now.year, now.month, now.day, 7, 0, 0);

    // If it's already past 7 AM today, schedule for 7 AM tomorrow
    if (now.isAfter(next7AM)) {
      next7AM = next7AM.add(const Duration(days: 1));
    }

    final durationUntil7AM = next7AM.difference(now);

    _dailyValidationTimer = Timer(durationUntil7AM, () async {
      await revalidate();
      _setupDailyValidationTimer(); // Reschedule for the next day
    });
  }

  bool hasFeature(String feature) {
    if (_isActivated) return true;
    return !_gatedFeatures.contains(feature);
  }

  Future<String?> activateWithKey(
    String key,
    String email, {
    String? deviceName,
  }) async {
    final trimmedKey = key.trim();
    final trimmedEmail = email.trim();

    if (trimmedKey.isEmpty) return 'Enter a license key.';
    if (!_isValidEmail(trimmedEmail)) return 'Enter a valid email address.';

    _deviceId ??= const Uuid().v4();

    try {
      final response = await http
          .post(
            Uri.parse(_activateEndpoint),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'licenseKey': trimmedKey,
              'email': trimmedEmail,
              'deviceId': _deviceId,
              'deviceName': deviceName ?? _defaultDeviceName(),
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = _tryDecodeJson(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        // A real key takes over from here -- this is no longer a beta grant.
        _isBeta = false;
        _licenseKey = trimmedKey;
        _email = trimmedEmail;
        _status = body?['status'] as String? ?? 'ACTIVATED';
        _planName = (body?['plan'] is Map)
            ? body!['plan']['name'] as String?
            : null;
        _maxDevices = body?['maxDevices'] as int?;
        _activatedAt = _parseDate(body?['activatedAt']) ?? DateTime.now();
        _expiresAt = _parseDate(body?['expiresAt']);
        _lastValidatedAt = DateTime.now();
        _isActivated = true;

        await _persist();
        _setupDailyValidationTimer(); // Start timer after activation
        notifyListeners();
        return null;
      }

      return _extractErrorMessage(body, response.statusCode);
    } on Exception catch (e) {
      debugPrint('LicenseService.activateWithKey error: $e');
      return 'Could not reach the license server. Check your connection and try again.';
    }
  }

  /// UPDATED: Now returns a boolean indicating if a successful network
  /// connection was made (true) or if it failed/timed out (false).
  Future<bool> revalidate() async {
    // Nothing to check against a server for a purely local beta grant.
    if (_isBeta) return true;
    if (_licenseKey == null || _email == null || _deviceId == null)
      return false;

    try {
      final response = await http
          .post(
            Uri.parse(_validateEndpoint),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'licenseKey': _licenseKey,
              'email': _email,
              'deviceId': _deviceId,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final body = _tryDecodeJson(response.body);

      // Successful validation
      if (response.statusCode >= 200 && response.statusCode < 300) {
        _status = body?['status'] as String? ?? _status;
        _planName = (body?['plan'] is Map)
            ? body!['plan']['name'] as String?
            : _planName;
        _maxDevices = body?['maxDevices'] as int? ?? _maxDevices;
        _expiresAt = _parseDate(body?['expiresAt']) ?? _expiresAt;
        _isActivated = body?['isValid'] as bool? ?? _isActivated;
        _lastValidatedAt = DateTime.now(); // Resets the 15-day timer
        await _persist();
        notifyListeners();
        return true;
      }

      // Explicit server rejection (revoked, device removed, etc.)
      if (response.statusCode == 400 ||
          response.statusCode == 403 ||
          response.statusCode == 404) {
        _isActivated = false;
        _status = body?['status'] as String? ?? 'INVALID';
        await _persist();
        notifyListeners();
        return true; // We successfully talked to the server
      }

      return false; // Reached server but got a 500 error
    } catch (e) {
      debugPrint('LicenseService.revalidate: skipping, unreachable ($e)');
      return false; // Offline or timed out
    }
  }

  Future<void> deactivate() async {
    _isActivated = false;
    _isBeta = false;
    _status = null;
    _dailyValidationTimer?.cancel();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final db = await DatabaseService.instance.database;
    await db.insert('license_state', {
      'id': 1,
      'device_id': _deviceId,
      'is_activated': _isActivated ? 1 : 0,
      'is_beta': _isBeta ? 1 : 0,
      'license_key': _licenseKey,
      'email': _email,
      'status': _status,
      'plan_name': _planName,
      'max_devices': _maxDevices,
      'activated_at': _activatedAt?.toIso8601String(),
      'expires_at': _expiresAt?.toIso8601String(),
      'last_validated_at': _lastValidatedAt?.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value as String);
  }

  Map<String, dynamic>? _tryDecodeJson(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  String _extractErrorMessage(Map<String, dynamic>? body, int statusCode) {
    if (body != null) {
      final err = body['error'];
      if (err is String && err.isNotEmpty) return err;
      final msg = body['message'];
      if (msg is String && msg.isNotEmpty) return msg;
      final errors = body['errors'];
      if (errors is List && errors.isNotEmpty) {
        final first = errors.first;
        if (first is Map && first['message'] is String) {
          return first['message'] as String;
        }
      }
    }
    switch (statusCode) {
      case 404:
        return 'License key not found.';
      case 403:
        return 'This license key cannot be used with this account or device.';
      case 409:
        return 'This email already has an active license.';
      case 400:
        return 'This license key is invalid or has expired.';
      default:
        return 'Activation failed (error $statusCode). Please try again.';
    }
  }

  bool _isValidEmail(String value) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  String _defaultDeviceName() {
    if (kIsWeb) return 'Web';
    try {
      return '${Platform.operatingSystem} device';
    } catch (_) {
      return 'Unknown device';
    }
  }
}
