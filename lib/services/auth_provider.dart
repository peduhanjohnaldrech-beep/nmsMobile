import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config/app_config.dart';
import '../models/user_model.dart';
import 'api_service.dart';

class AuthProvider extends ChangeNotifier {
  UserModel? _user;
  bool       _loading = false;
  String?    _error;

  /// Non-null when admin login requires OTP verification
  String?    _pendingOtpToken;
  String?    _pendingMaskedEmail;

  UserModel? get user             => _user;
  bool       get loading          => _loading;
  String?    get error            => _error;
  bool       get isLoggedIn       => _user != null;
  String?    get pendingOtpToken  => _pendingOtpToken;
  String?    get pendingMaskedEmail => _pendingMaskedEmail;

  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final _api     = ApiService();

  // -------------------------------------------------------
  // AUTO LOGIN
  // -------------------------------------------------------

  /// Called on app start — loads persisted token + user, then verifies with server.
  /// Wipes all secure storage when Android keystore is invalidated (BAD_DECRYPT).
  /// Called on any [PlatformException] from a storage read.
  Future<void> _handleKeystoreInvalidation() async {
    try {
      await _storage.deleteAll();
      await _api.clearToken();
    } catch (_) {}
  }

  Future<bool> tryAutoLogin() async {
    try {
      String? token, userJson;
      try {
        final results = await Future.wait([
          _storage.read(key: AppConfig.tokenKey),
          _storage.read(key: AppConfig.userKey),
        ]).timeout(const Duration(seconds: 5));
        token    = results[0];
        userJson = results[1];
      } on PlatformException {
        await _handleKeystoreInvalidation();
        return false;
      }

      if (token == null || userJson == null) return false;

      // Load cached user first so UI can proceed if offline
      _user = UserModel.fromJson(jsonDecode(userJson) as Map<String, dynamic>);

      // Verify token is still valid on server (best-effort — never log out here)
      try {
        final me = await _api.getMe().timeout(const Duration(seconds: 8));
        if (me['success'] == true) {
          final userData = me['data'] as Map<String, dynamic>;
          _user = UserModel.fromJson(userData);
          await _storage.write(key: AppConfig.userKey, value: jsonEncode(_user!.toJson()));
        }
      } catch (_) {
        // Network error / offline — proceed with cached user
      }

      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  // -------------------------------------------------------
  // LOGIN
  // -------------------------------------------------------

  Future<bool> login(String username, String password) async {
    _loading = true;
    _error   = null;
    notifyListeners();

    try {
      final result = await _api.login(username, password, AppConfig.appName);

      if (result['success'] == true) {
        final data = result['data'] as Map<String, dynamic>;

        // Admin OTP challenge
        if (data['requires_otp'] == true) {
          _pendingOtpToken    = data['otp_token'] as String?;
          _pendingMaskedEmail = data['masked_email'] as String?;
          _loading = false;
          notifyListeners();
          return false; // login screen checks pendingOtpToken to navigate
        }

        await _completeLogin(data, password: password);
        return true;
      } else {
        _error   = result['message'] as String? ?? 'Login failed';
        _loading = false;
        notifyListeners();
        return false;
      }
    } catch (e) {
      // No internet — try offline login with cached credentials
      return await _tryOfflineLogin(username, password, networkError: e.toString());
    }
  }

  Future<bool> _tryOfflineLogin(String username, String password, {String? networkError}) async {
    try {
      String? credsJson, userJson;
      try {
        credsJson = await _storage.read(key: AppConfig.offlineCredsKey);
        userJson  = await _storage.read(key: AppConfig.userKey);
      } on PlatformException {
        await _handleKeystoreInvalidation();
        _error   = 'Session data was lost (device security change). Please log in with internet.';
        _loading = false;
        notifyListeners();
        return false;
      }
      if (credsJson == null || userJson == null) {
        final detail = networkError != null ? '\n\nDetail: $networkError' : '';
        _error   = 'No internet connection. Please connect to log in for the first time.$detail';
        _loading = false;
        notifyListeners();
        return false;
      }
      final creds = jsonDecode(credsJson) as Map<String, dynamic>;
      final hash  = sha256.convert(utf8.encode(password)).toString();
      if (creds['username'] == username && creds['hash'] == hash) {
        _user    = UserModel.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
        _loading = false;
        _error   = null;
        notifyListeners();
        return true;
      }
      _error   = 'Incorrect username or password.';
      _loading = false;
      notifyListeners();
      return false;
    } catch (_) {
      _error   = 'Cannot connect to server. Please check your internet connection.';
      _loading = false;
      notifyListeners();
      return false;
    }
  }

  // -------------------------------------------------------
  // OTP VERIFY
  // -------------------------------------------------------

  Future<bool> verifyOtp(String otpCode) async {
    if (_pendingOtpToken == null) return false;
    _loading = true;
    _error   = null;
    notifyListeners();

    try {
      final result = await _api.verifyOtp(_pendingOtpToken!, otpCode, AppConfig.appName);
      if (result['success'] == true) {
        final data = result['data'] as Map<String, dynamic>;
        _pendingOtpToken    = null;
        _pendingMaskedEmail = null;
        await _completeLogin(data);
        return true;
      } else {
        _error   = result['message'] as String? ?? 'Invalid OTP';
        _loading = false;
        notifyListeners();
        return false;
      }
    } catch (_) {
      _error   = 'Cannot connect to server.';
      _loading = false;
      notifyListeners();
      return false;
    }
  }

  void clearPendingOtp() {
    _pendingOtpToken    = null;
    _pendingMaskedEmail = null;
    notifyListeners();
  }

  Future<void> _completeLogin(Map<String, dynamic> data, {String? password}) async {
    await _api.setToken(data['token'] as String);
    _user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
    await _storage.write(key: AppConfig.userKey, value: jsonEncode(_user!.toJson()));
    if (password != null) {
      final hash = sha256.convert(utf8.encode(password)).toString();
      await _storage.write(
        key:   AppConfig.offlineCredsKey,
        value: jsonEncode({'username': _user!.username, 'hash': hash}),
      );
    }
    _loading = false;
    _error   = null;
    notifyListeners();
  }

  // -------------------------------------------------------
  // LOGOUT
  // -------------------------------------------------------

  Future<void> logout() async {
    await _api.logout();
    await _storage.delete(key: AppConfig.userKey);
    // Keep offlineCredsKey and tokenKey so user can log back in without internet
    _user  = null;
    _error = null;
    notifyListeners();
  }

  // -------------------------------------------------------
  // CLEAR ERROR
  // -------------------------------------------------------

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
