
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/user/user_model.dart';

class SessionController {
  static final SessionController _session = SessionController._internal();

  static final Future<SharedPreferences> _prefsFuture =
  SharedPreferences.getInstance();

  UserModel userModel = UserModel();
  bool isLogin = false;

  SessionController._internal();

  factory SessionController() {
    return _session;
  }

  Future<void> saveUserPreference(UserModel user) async {
    try {
      final prefs = await _prefsFuture;

      final userSaved = await prefs.setString('user', jsonEncode(user));
      final loginSaved = await prefs.setString('isLogin', 'true');

      if (!userSaved || !loginSaved) {
        throw StateError('Unable to save user session.');
      }

      // Keep in-memory session synchronized with storage.
      userModel = user;
      isLogin = true;

      debugPrint('User session saved');
    } catch (e, stackTrace) {
      debugPrint('Error saving user: $e');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<void> getUserPreference() async {
    try {
      final prefs = await _prefsFuture;

      final userData = prefs.getString('user');
      final loginFlag = prefs.getString('isLogin');

      if (loginFlag != 'true' || userData == null || userData.isEmpty) {
        isLogin = false;
        userModel = UserModel();
        return;
      }

      final decoded = jsonDecode(userData);

      if (decoded is! Map) {
        throw const FormatException('Invalid saved user data.');
      }

      final parsedUser = UserModel.fromJson(
        Map<String, dynamic>.from(decoded),
      );

      userModel = parsedUser;
      isLogin = true;

      debugPrint('User session loaded');
    } catch (e, stackTrace) {
      // Do not retain a potentially stale session.
      isLogin = false;
      userModel = UserModel();

      debugPrint('Error reading user: $e');
      debugPrintStack(stackTrace: stackTrace);

      rethrow;
    }
  }

  Future<void> clearUser() async {
    try {
      final prefs = await _prefsFuture;

      await prefs.remove('user');
      await prefs.remove('isLogin');

      debugPrint('User session cleared');
    } catch (e, stackTrace) {
      debugPrint('Error clearing user: $e');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    } finally {
      isLogin = false;
      userModel = UserModel();
    }
  }
}
