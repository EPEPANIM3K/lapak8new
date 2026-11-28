import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/fcm_token_payload.dart';

class FcmTokenController {
  String? _userId;
  String? _token;
  StreamSubscription<String>? _refreshSub;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> bind(String? userId) async {
    final previousSub = _refreshSub;
    _refreshSub = null;
    await previousSub?.cancel();

    _userId = userId;
    _token = null;
    if (userId == null || !_isAndroid) return;

    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty || _userId != userId) return;

      _token = token;
      await _upsert(token);
      if (_userId != userId) return;

      // ignore: deprecated_member_use
      _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        if (_userId != userId || newToken.isEmpty) return;
        _token = newToken;
        unawaited(_upsert(newToken));
      });
    } catch (_) {
      // Token registration is best-effort and must never block login.
    }
  }

  Future<void> unbind() async {
    final previousSub = _refreshSub;
    final userId = _userId;
    final token = _token;

    await previousSub?.cancel();
    if (userId != null && token != null && _isAndroid) {
      try {
        await Supabase.instance.client
            .from('fcm_tokens')
            .delete()
            .eq('user_id', userId)
            .eq('token', token);
      } catch (_) {
        // Cleanup is best-effort and must never block logout.
      }
    }

    _refreshSub = null;
    _userId = null;
    _token = null;
  }

  void dispose() {
    final previousSub = _refreshSub;
    _refreshSub = null;
    _userId = null;
    _token = null;
    unawaited(previousSub?.cancel() ?? Future<void>.value());
  }

  Future<void> _upsert(String token) async {
    final userId = _userId;
    if (userId == null) return;

    try {
      await Supabase.instance.client.from('fcm_tokens').upsert(
            fcmTokenPayload(userId, token),
            onConflict: 'user_id,token',
          );
    } catch (_) {
      // Token refresh is best-effort and must never surface to the user.
    }
  }
}
