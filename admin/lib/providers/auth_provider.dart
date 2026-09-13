import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class AuthProvider extends ChangeNotifier {
  bool _isAuthenticated = false;
  String? _token;
  Map<String, dynamic>? _user;

  bool get isAuthenticated => _isAuthenticated;
  String? get token => _token;
  Map<String, dynamic>? get user => _user;

  Future<void> checkAuth() async {
    final storedToken = await _getStoredToken();
    if (storedToken != null) {
      _token = storedToken;
      _isAuthenticated = true;
      notifyListeners();
    }
  }

  Future<bool> login(String email, String password) async {
    try {
      final response = await http.post(
        Uri.parse('${_baseUrl()}/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'password': password}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _token = data['token'];
        _user = data['user'];
        _isAuthenticated = true;
        await _saveToken(_token!);
        notifyListeners();
        return true;
      }
    } catch (e) {
      print('Login error: $e');
    }
    return false;
  }

  Future<bool> sendOtp(String email) async {
    try {
      final response = await http.post(
        Uri.parse('${_baseUrl()}/api/auth/otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      );
      return response.statusCode == 200;
    } catch (e) {
      print('OTP send error: $e');
      return false;
    }
  }

  Future<bool> verifyOtp(String email, String code) async {
    try {
      final response = await http.post(
        Uri.parse('${_baseUrl()}/api/auth/otp/verify'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'code': code}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _token = data['token'];
        _user = data['user'];
        _isAuthenticated = true;
        await _saveToken(_token!);
        notifyListeners();
        return true;
      }
    } catch (e) {
      print('OTP verify error: $e');
    }
    return false;
  }

  Future<void> logout() async {
    _token = null;
    _user = null;
    _isAuthenticated = false;
    await _deleteToken();
    notifyListeners();
  }

  String _baseUrl() {
    return kDebugMode ? 'http://localhost:3000' : 'https://your-backend-url.com';
  }

  // Storage methods (use flutter_secure_storage in production)
  Future<void> _saveToken(String token) async {
    // Implement with flutter_secure_storage
  }

  Future<String?> _getStoredToken() async {
    // Implement with flutter_secure_storage
    return null;
  }

  Future<void> _deleteToken() async {
    // Implement with flutter_secure_storage
  }
}