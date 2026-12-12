import "package:flutter/foundation.dart";

import "../models/app_user.dart";
import "api_client.dart";
import "token_storage.dart";

class AuthService extends ChangeNotifier {
  AuthService({ApiClient? api, TokenStorage? storage})
    : _api = api ?? ApiClient(),
      _storage = storage ?? TokenStorage();

  final ApiClient _api;
  final TokenStorage _storage;

  ApiClient get api => _api;

  AppUser? user;
  bool initialized = false;
  bool busy = false;
  String? error;

  bool get isAuthenticated => user != null;

  Future<void> initialize() async {
    final token = await _storage.read();
    if (token == null || token.isEmpty) {
      initialized = true;
      notifyListeners();
      return;
    }

    _api.setToken(token);
    try {
      final data = await _api.get("/api/auth/me");
      if (data is Map<String, dynamic>) {
        user = AppUser.fromJson(data);
      }
    } on ApiException {
      await _clearSession();
    } catch (_) {
      // Keep the token on network failures and retry on the next launch.
    } finally {
      initialized = true;
      notifyListeners();
    }
  }

  Future<bool> login({required String email, required String password}) async {
    return _authenticate("/api/auth/login", {
      "email": email.trim(),
      "password": password,
    });
  }

  Future<bool> signup({
    required String name,
    required String email,
    required String password,
  }) async {
    return _authenticate("/api/auth/signup", {
      "name": name.trim(),
      "email": email.trim(),
      "password": password,
    });
  }

  Future<bool> _authenticate(String path, Map<String, dynamic> body) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final data = await _api.post(path, body: body);
      if (data is! Map<String, dynamic>) {
        throw const ApiException("Unexpected authentication response.");
      }
      final token = data["token"]?.toString();
      final rawUser = data["user"];
      if (token == null || token.isEmpty || rawUser is! Map<String, dynamic>) {
        throw const ApiException("The server did not return a session.");
      }
      _api.setToken(token);
      await _storage.write(token);
      user = AppUser.fromJson(rawUser);
      busy = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      error = e.message;
      busy = false;
      notifyListeners();
      return false;
    } catch (_) {
      error = "Something went wrong. Please try again.";
      busy = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    busy = true;
    notifyListeners();
    try {
      await _api.post("/api/auth/logout");
    } catch (_) {
      // Local sign-out must still succeed if the API is offline.
    }
    await _clearSession();
    busy = false;
    notifyListeners();
  }

  /* ------------------------- account recovery --------------------------- */

  /// Requests a password-reset email. The response is intentionally generic so
  /// it never reveals whether an account exists.
  Future<bool> requestPasswordReset(String email) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _api.post(
        "/api/auth/forgot-password",
        body: {"email": email.trim().toLowerCase()},
      );
      return true;
    } on ApiException catch (e) {
      error = e.message;
      return false;
    } catch (_) {
      error = "Could not send the reset email. Check your connection.";
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> resetPassword({
    required String token,
    required String password,
  }) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _api.post(
        "/api/auth/reset-password",
        body: {"token": token.trim(), "password": password},
      );
      return true;
    } on ApiException catch (e) {
      error = e.message;
      return false;
    } catch (_) {
      error = "Could not reset your password. Check your connection.";
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> verifyEmailToken(String token) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _api.post("/api/auth/verify-email", body: {"token": token.trim()});
      return true;
    } on ApiException catch (e) {
      error = e.message;
      return false;
    } catch (_) {
      error = "Could not verify your email. Check your connection.";
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> resendVerificationEmail(String email) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _api.post(
        "/api/auth/resend-verification",
        body: {"email": email.trim().toLowerCase()},
      );
      return true;
    } on ApiException catch (e) {
      error = e.message;
      return false;
    } catch (_) {
      error = "Could not resend the verification email.";
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Permanently closes the signed-in customer account and clears the local
  /// session. The server anonymises the account and revokes access immediately.
  Future<bool> deleteAccount({required String password}) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _api.delete(
        "/api/auth/me",
        body: {"password": password, "confirmation": "DELETE"},
      );
      await _clearSession();
      return true;
    } on ApiException catch (e) {
      error = e.message;
      return false;
    } catch (_) {
      error = "Could not delete your account. Check your connection.";
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _clearSession() async {
    _api.setToken(null);
    user = null;
    await _storage.clear();
  }

  Map<String, List<String>> get fieldErrors {
    return const {};
  }
}
