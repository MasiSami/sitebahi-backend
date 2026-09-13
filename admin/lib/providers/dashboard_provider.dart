import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class DashboardProvider extends ChangeNotifier {
  Map<String, dynamic>? _stats;
  List<dynamic> _users = [];
  List<dynamic> _sites = [];
  List<dynamic> _payments = [];
  List<dynamic> _auditLogs = [];
  bool _loading = false;
  String? _error;

  Map<String, dynamic>? get stats => _stats;
  List<dynamic> get users => _users;
  List<dynamic> get sites => _sites;
  List<dynamic> get payments => _payments;
  List<dynamic> get auditLogs => _auditLogs;
  bool get loading => _loading;
  String? get error => _error;

  String _baseUrl() {
    return kDebugMode ? 'http://localhost:3000' : 'https://your-backend-url.com';
  }

  Future<void> fetchStats(String token) async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/stats'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        _stats = jsonDecode(response.body);
      }
    } catch (e) {
      _error = 'Failed to fetch stats: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> fetchUsers(String token, {int page = 1, int limit = 50}) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/users?page=$page&limit=$limit'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _users = data['users'] ?? [];
      }
    } catch (e) {
      _error = 'Failed to fetch users: $e';
    }
    notifyListeners();
  }

  Future<void> fetchSites(String token, {int page = 1, int limit = 50}) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/sites?page=$page&limit=$limit'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _sites = data['sites'] ?? [];
      }
    } catch (e) {
      _error = 'Failed to fetch sites: $e';
    }
    notifyListeners();
  }

  Future<void> fetchPayments(String token, {int page = 1, int limit = 50}) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/payments?page=$page&limit=$limit'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _payments = data['payments'] ?? [];
      }
    } catch (e) {
      _error = 'Failed to fetch payments: $e';
    }
    notifyListeners();
  }

  Future<void> fetchAuditLogs(String token, {int page = 1, int limit = 50}) async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/admin/audit-logs?page=$page&limit=$limit'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _auditLogs = data['logs'] ?? [];
      }
    } catch (e) {
      _error = 'Failed to fetch audit logs: $e';
    }
    notifyListeners();
  }
}