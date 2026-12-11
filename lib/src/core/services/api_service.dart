import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

part 'api_service.inventory.dart';
part 'api_service.purchases.dart';
part 'api_service.admin.dart';

class SubscriptionLimitException implements Exception {
  final String message;
  final String? limitType;
  final int? limit;
  final int? current;
  final String? tierName;

  SubscriptionLimitException({
    required this.message,
    this.limitType,
    this.limit,
    this.current,
    this.tierName,
  });

  @override
  String toString() => message;
}

/// Thrown when /verify-token reports the business's subscription is blocked
/// (expired trial, expired subscription, cancelled, or payment failed) — the
/// login flow uses this to route to a renewal screen instead of the business home.
class SubscriptionExpiredException implements Exception {
  final String message;
  final String subscriptionStatus;
  final bool accountDisabled;

  SubscriptionExpiredException({
    required this.message,
    required this.subscriptionStatus,
    this.accountDisabled = false,
  });

  @override
  String toString() => message;
}

class _ApiServiceBase {
  _ApiServiceBase({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  
  // Cache app version info to avoid repeated package_info calls
  static String? _cachedAppVersion;
  static String? _cachedAppVersionCode;
  
  Future<void> _initializeAppVersion() async {
    if (_cachedAppVersion == null) {
      try {
        final packageInfo = await PackageInfo.fromPlatform();
        _cachedAppVersion = packageInfo.version;
        _cachedAppVersionCode = packageInfo.buildNumber;
      } catch (e) {
        // Fallback if package_info fails
        _cachedAppVersion = '1.0.0';
        _cachedAppVersionCode = '1';
      }
    }
  }
  
  Future<Map<String, String>> _getHeaders() async {
    await _initializeAppVersion();
    return {
      'Content-Type': 'application/json',
      'X-App-Version': _cachedAppVersion ?? '1.0.0',
      'X-App-Version-Code': _cachedAppVersionCode ?? '1',
    };
  }

  // Defaults to the production backend so a release build accidentally made without
  // --dart-define (e.g. `flutter build apk/appbundle --release` run directly) still
  // points somewhere real, instead of silently baking in the emulator-only loopback
  // address. Local dev explicitly overrides this via npm run dev's --dart-define flag.
  static const String baseUrl = String.fromEnvironment(
    'AWEHPAY_API_BASE_URL',
    defaultValue: 'https://api.awehpay.co.za',
  );

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Check if it's a subscription limit error (403 with requiresUpgrade flag)
      if (response.statusCode == 403 && body['requiresUpgrade'] == true) {
        throw SubscriptionLimitException(
          message: body['error'] ?? 'Subscription limit exceeded',
          limitType: body['limitType'] as String?,
          limit: body['limit'] as int?,
          current: body['current'] as int?,
          tierName: body['tierName'] as String?,
        );
      }
      // /verify-token's blocked-subscription responses (expired trial, expired
      // subscription, cancelled, payment_failed) always include this field.
      if (response.statusCode == 403 && body['subscriptionStatus'] != null) {
        throw SubscriptionExpiredException(
          message: body['error'] ?? 'Subscription inactive',
          subscriptionStatus: body['subscriptionStatus'] as String,
          accountDisabled: body['accountDisabled'] == true,
        );
      }
      throw Exception(
        body['error'] ?? 'Request failed with ${response.statusCode}',
      );
    }

    return body;
  }
}

class ApiService extends _ApiServiceBase
    with _InventoryApiMixin, _PurchasesApiMixin, _AdminApiMixin {
  ApiService({http.Client? client}) : super(client: client);

  Future<Map<String, dynamic>> healthCheck() async {
    final response = await _client.get(_uri('/health'));
    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> verifyCurrentUserToken() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('No Firebase user is signed in');
    }

    final idToken = await user.getIdToken();
    final headers = await _getHeaders();
    final response = await _client.post(
      _uri('/verify-token'),
      headers: headers,
      body: jsonEncode({'idToken': idToken}),
    );

    return _decodeResponse(response);
  }

  /// Self-service disable, triggered from the Settings screen. Cancels the
  /// business's trial/subscription and signs the door shut — the next
  /// /verify-token call for this account will be blocked until the owner
  /// chooses to re-enable it (and then pays, since the subscription stays
  /// cancelled).
  Future<Map<String, dynamic>> disableAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('No Firebase user is signed in');

    final idToken = await user.getIdToken();
    final headers = await _getHeaders();
    final response = await _client.post(
      _uri('/account/disable'),
      headers: headers,
      body: jsonEncode({'idToken': idToken}),
    );

    return _decodeResponse(response);
  }

  /// Clears the self-disabled flag. Access is still blocked afterward because
  /// the subscription itself stays cancelled — this only stops /verify-token
  /// from reporting accountDisabled, so the caller falls through to the
  /// normal subscription paywall.
  Future<Map<String, dynamic>> enableAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('No Firebase user is signed in');

    final idToken = await user.getIdToken();
    final headers = await _getHeaders();
    final response = await _client.post(
      _uri('/account/enable'),
      headers: headers,
      body: jsonEncode({'idToken': idToken}),
    );

    return _decodeResponse(response);
  }

  /// Requests a password-reset email. The backend generates the Firebase
  /// reset link and sends it via SES from our own domain, so the sender is
  /// noreply@awehpay.co.za rather than Firebase's default address.
  /// No auth required — the user is by definition signed out.
  Future<Map<String, dynamic>> forgotPassword({required String email}) async {
    final headers = await _getHeaders();
    final response = await _client.post(
      _uri('/auth/forgot-password'),
      headers: headers,
      body: jsonEncode({'email': email}),
    );

    return _decodeResponse(response);
  }

  /// Pre-flight check run during sign-up, before the Firebase Auth account is
  /// created. Pass whichever fields are known so far — `email` alone for an
  /// early check, plus `bankCode`/`accountNumber` once those are collected —
  /// to catch a business dodging trial expiry by re-registering under a new
  /// email with the same settlement bank account. No auth required: this is
  /// always called before the user has an account to sign in with.
  Future<Map<String, dynamic>> checkRegistrationEligibility({
    String? email,
    String? bankCode,
    String? accountNumber,
  }) async {
    final headers = await _getHeaders();
    final response = await _client.post(
      _uri('/registration/check'),
      headers: headers,
      body: jsonEncode({
        if (email != null) 'email': email,
        if (bankCode != null) 'bankCode': bankCode,
        if (accountNumber != null) 'accountNumber': accountNumber,
      }),
    );

    return _decodeResponse(response);
  }

  Future<Map<String, dynamic>> saveUserProfile({
    required String uid,
    required String name,
    required String email,
  }) async {
    final headers = await _getHeaders();
    final response = await _client.post(
      _uri('/test-user-profile'),
      headers: headers,
      body: jsonEncode({
        'uid': uid,
        'name': name,
        'email': email,
      }),
    );

    return _decodeResponse(response);
  }

  Future<String?> getCurrentBusinessId() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;

    final userDoc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();

    if (!userDoc.exists) return null;

    final userData = userDoc.data();
    return userData?['businessId'] as String?;
  }
}
