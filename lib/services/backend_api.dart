/// SITEBAHI Backend API Client
/// Replaces Google Sheets with proper PostgreSQL database
library;

import 'dart:convert';


import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../core/config.dart';

class BackendApi {
  BackendApi._();

  static const _baseUrl = String.fromEnvironment(
    'SITEBAHI_BACKEND_URL',
    defaultValue: '', // Set this to your deployed backend URL
  );

  static bool get isConfigured => _baseUrl.isNotEmpty && Uri.tryParse(_baseUrl)?.isScheme('https') == true;

  /// Send OTP for password reset
  static Future<bool> sendResetOtp(String email) async {
    if (!isConfigured) return false;
    try {
      final uri = Uri.parse('$_baseUrl/api/resetmail');
      final body = jsonEncode({'app': AppConfig.appName, 'email': email, 'code': _generateCode()});
      final sig = _sign('resetmail-v1|$body');
      final response = await http.post(
        uri.replace(queryParameters: {'sig': sig}),
        headers: {'Content-Type': 'application/json'},
        body: body,
      ).timeout(const Duration(seconds: 30));
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  /// Create payment link via Razorpay
  static Future<Map<String, dynamic>?> createPaymentLink({
    required String referenceId,
    required int amountPaise,
    required int months,
    String? coupon,
    String? email,
    String? name,
  }) async {
    if (!isConfigured) return null;
    try {
      final uri = Uri.parse('$_baseUrl/api/pay/link');
      final body = jsonEncode({
        'ref': referenceId,
        'months': months,
        'paise': amountPaise,
        'email': email ?? '',
        'name': name ?? '',
        if (coupon != null) 'coupon': coupon,
      });
      final sig = _sign('pay-v1|$body');
      final response = await http.post(
        uri.replace(queryParameters: {'sig': sig}),
        headers: {'Content-Type': 'application/json'},
        body: body,
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  /// Check payment status
  static Future<String?> checkPaymentStatus(String referenceId) async {
    if (!isConfigured) return null;
    try {
      final uri = Uri.parse('$_baseUrl/api/pay/status').replace(queryParameters: {'ref': referenceId});
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['state'] as String?;
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  /// Upload event (sign-up, payment, etc.)
  static Future<void> uploadEvent(Map<String, dynamic> event) async {
    if (!isConfigured) return;
    try {
      final uri = Uri.parse('$_baseUrl/api/events');
      final body = jsonEncode({'app': AppConfig.appName, ...event});
      final sig = _sign('event-v1|$body');
      await http.post(
        uri.replace(queryParameters: {'sig': sig}),
        headers: {'Content-Type': 'application/json'},
        body: body,
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      // Silently fail - event will be retried later
    }
  }

  static String _generateCode() {
    return (100000 + DateTime.now().millisecondsSinceEpoch % 900000).toString();
  }

  static String _sign(String message) {
    final key = utf8.encode(AppConfig.activationSecret);
    return Hmac(sha256, key).convert(utf8.encode(message)).toString();
  }
}