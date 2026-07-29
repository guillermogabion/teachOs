import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class LicenseService extends ChangeNotifier {
  LicenseService._internal();
  static final LicenseService instance = LicenseService._internal();

  static const _baseUrl = 'https://teach-os-backend-web.onrender.com/api';
  static const _activateEndpoint = '$_baseUrl/licenses/activate';
  static const _validateEndpoint = '$_baseUrl/licenses/validate';

  static const _prefsStateKey = 'license_state_v1';
  static const _prefsDeviceIdKey = 'license_device_id';

  bool _isActivated = false;
  bool get isActivated => _isActivated;

  bool _isLoaded = false;
  bool get isLoaded => _isLoaded;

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

  static const Set<String> _gatedFeatures = {
    'calendar',
    'gradebook',
    'omr',
    'assessment',
  };

  /// NEW: Check if the user has been offline for 15+ days
  bool get isOfflineLocked {
    if (!_isActivated || _lastValidatedAt == null) return false;
    final daysOffline = DateTime.now().difference(_lastValidatedAt!).inDays;
    return daysOffline >= 15;
  }

  Future<void> load() async {
    if (_isLoaded) {
      _setupDailyValidationTimer();
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    _deviceId = prefs.getString(_prefsDeviceIdKey);
    if (_deviceId == null) {
      _deviceId = const Uuid().v4();
      await prefs.setString(_prefsDeviceIdKey, _deviceId!);
    }

    final raw = prefs.getString(_prefsStateKey);
    if (raw != null) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _licenseKey = map['licenseKey'] as String?;
        _email = map['email'] as String?;
        _status = map['status'] as String?;
        _planName = map['planName'] as String?;
        _maxDevices = map['maxDevices'] as int?;
        _activatedAt = _parseDate(map['activatedAt']);
        _expiresAt = _parseDate(map['expiresAt']);
        _lastValidatedAt = _parseDate(map['lastValidatedAt']);
        _isActivated = map['isActivated'] as bool? ?? false;
      } catch (e) {
        debugPrint('LicenseService: failed to parse cached state: $e');
      }
    }

    if (_isActivated &&
        _expiresAt != null &&
        _expiresAt!.isBefore(DateTime.now())) {
      _isActivated = false;
      _status = 'EXPIRED';
      await _persist();
    }

    _isLoaded = true;
    notifyListeners();

    // Automatically check on app load, then schedule the 7 AM timer
    unawaited(revalidate());
    _setupDailyValidationTimer();
  }

  /// NEW: Schedules a background validation exactly at the next 7:00 AM
  void _setupDailyValidationTimer() {
    _dailyValidationTimer?.cancel();
    if (!_isActivated) return;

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

    final prefs = await SharedPreferences.getInstance();
    _deviceId ??= prefs.getString(_prefsDeviceIdKey) ?? const Uuid().v4();
    await prefs.setString(_prefsDeviceIdKey, _deviceId!);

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
    _status = null;
    _dailyValidationTimer?.cancel();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsStateKey,
      jsonEncode({
        'isActivated': _isActivated,
        'licenseKey': _licenseKey,
        'email': _email,
        'status': _status,
        'planName': _planName,
        'maxDevices': _maxDevices,
        'activatedAt': _activatedAt?.toIso8601String(),
        'expiresAt': _expiresAt?.toIso8601String(),
        'lastValidatedAt': _lastValidatedAt?.toIso8601String(),
      }),
    );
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
