/// Direct UPI payment with backend verification.
///
/// Flow:
/// 1. User selects GPay/PhonePe/UPI
/// 2. App launches UPI intent with pre-filled VPA and amount
/// 3. User pays in their UPI app
/// 4. User returns to app and taps "I COMPLETED THE PAYMENT"
/// 5. App creates order + payment record on backend
/// 6. Backend sends WhatsApp notification to admin
/// 7. Admin verifies payment externally
/// 8. Admin approves/rejects via WhatsApp or dashboard
/// 9. Pro is activated automatically on approval
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/config.dart';
import '../core/db.dart';
import 'package:sqflite/sqflite.dart';

class DirectPaymentService {
  DirectPaymentService._();

  static String get _baseUrl {
    if (AppConfig.backendUrl.isNotEmpty) return AppConfig.backendUrl;
    throw StateError('Backend not configured');
  }

  /// Get stored auth token from settings.
  static Future<String?> getToken() async {
    try {
      final db = await openDatabase('sitebahi.db');
      final rows = await db.query('settings', where: 'key = ?', whereArgs: [SKey.authToken]);
      if (rows.isEmpty) return null;
      final token = rows.first['value'] as String?;
      return token?.isEmpty == true ? null : token;
    } catch (_) {
      return null;
    }
  }

  /// Create order on backend
  static Future<Map<String, dynamic>> createOrder({
    required String userId,
    required String planId,
    required String planName,
    required int months,
    required int amountPaise,
  }) async {
    final token = await getToken();
    if (token == null) throw StateError('Not authenticated');

    final response = await http.post(
      Uri.parse('$_baseUrl/api/payments/orders'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'userId': userId,
        'planId': planId,
        'planName': planName,
        'months': months,
        'amountPaise': amountPaise,
      }),
    ).timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      throw Exception('Failed to create order: ${response.body}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Submit payment confirmation
  static Future<Map<String, dynamic>> confirmPayment(String orderId, String userId) async {
    final token = await getToken();
    if (token == null) throw StateError('Not authenticated');

    final response = await http.post(
      Uri.parse('$_baseUrl/api/payments/orders/$orderId/confirm'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else if (response.statusCode == 409) {
      // Already pending
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Failed to confirm payment: ${response.body}');
  }

  /// Check payment status
  static Future<String> getPaymentStatus(String orderId, String userId) async {
    final token = await getToken();
    if (token == null) return 'UNKNOWN';

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/payments/orders/$orderId/status'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['status'] as String? ?? 'UNKNOWN';
      }
    } catch (e) {}
    return 'UNKNOWN';
  }

  /// Get UPI details for payment
  static Map<String, String> getUpiDetails() {
    return {
      'vpa': AppConfig.defaultUpiVpa,
      'name': AppConfig.defaultUpiPayeeName,
    };
  }
}
