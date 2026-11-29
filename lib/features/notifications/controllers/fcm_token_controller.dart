import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/fcm_token_payload.dart';

class FcmTokenController {
  String? _userId;
  String? _token;
  StreamSubscription<String>? _refreshSub;
  int _generation = 0;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> bind(String? userId) async {
    final generation = ++_generation;
    final previousSub = _refreshSub;
    _refreshSub = null;
    _userId = userId;
    _token = null;
    await previousSub?.cancel();

    if (_generation != generation) return;
    if (userId == null || !_isAndroid) return;

    try {
      // FCM HTTP v1 currently targets registration tokens stored server-side.
      // ignore: deprecated_member_use
      _refreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
        (newToken) {
          if (_generation != generation ||
              _userId != userId ||
              newToken.isEmpty) {
            return;
          }
          final previousToken = _token;
          _token = newToken;
          unawaited(
            _upsert(userId, generation, newToken, previousToken: previousToken),
          );
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('FCM token refresh listener failed: $error');
        },
      );

      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null ||
          token.isEmpty ||
          _generation != generation ||
          _userId != userId) {
        return;
      }

      final previousToken = _token;
      _token = token;
      await _upsert(userId, generation, token, previousToken: previousToken);
    } catch (error) {
      debugPrint('FCM token registration failed: $error');
    }
  }

  Future<void> unbind() async {
    _generation++;
    final previousSub = _refreshSub;
    final userId = _userId;
    final token = _token;

    _refreshSub = null;
    _userId = null;
    _token = null;
    await previousSub?.cancel();
    if (userId != null && _isAndroid) {
      try {
        var tokenToDelete = token;
        // ignore: deprecated_member_use
        tokenToDelete ??= await FirebaseMessaging.instance.getToken();
        if (tokenToDelete != null && tokenToDelete.isNotEmpty) {
          await Supabase.instance.client
              .from('fcm_tokens')
              .delete()
              .eq('user_id', userId)
              .eq('token', tokenToDelete);
        }
      } catch (error) {
        debugPrint('FCM token cleanup failed: $error');
      }
    }
  }

  void dispose() {
    _generation++;
    final previousSub = _refreshSub;
    _refreshSub = null;
    _userId = null;
    _token = null;
    unawaited(previousSub?.cancel() ?? Future<void>.value());
  }

  Future<void> _upsert(
    String userId,
    int generation,
    String token, {
    String? previousToken,
  }) async {
    try {
      await Supabase.instance.client
          .from('fcm_tokens')
          .upsert(fcmTokenPayload(userId, token), onConflict: 'user_id,token');
      if (_generation != generation || _userId != userId) {
        await _deleteToken(userId, token);
        return;
      }
      if (previousToken != null &&
          previousToken.isNotEmpty &&
          previousToken != token) {
        await _deleteToken(userId, previousToken);
      }
    } catch (error) {
      debugPrint('FCM token synchronization failed: $error');
    }
  }

  Future<void> _deleteToken(String userId, String token) async {
    await Supabase.instance.client
        .from('fcm_tokens')
        .delete()
        .eq('user_id', userId)
        .eq('token', token);
  }
}
