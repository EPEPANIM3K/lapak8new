import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/providers/auth_provider.dart';

typedef AccountStatusStreamFactory =
    Stream<List<Map<String, dynamic>>> Function(String userId);

/// Memantau `pengguna.aktif` dan mengelogout sesi saat akun disuspend.
class AccountStatusController extends ChangeNotifier {
  AccountStatusController({
    AccountStatusStreamFactory? streamFactory,
    Future<void> Function()? onDeactivated,
  })  : _streamFactory = streamFactory ?? _defaultStreamFactory,
        _onDeactivated = onDeactivated ?? _signOut;

  final AccountStatusStreamFactory _streamFactory;
  final Future<void> Function() _onDeactivated;

  StreamSubscription<List<Map<String, dynamic>>>? _subscription;
  String? _userId;
  bool _deactivated = false;

  bool get deactivated => _deactivated;

  static Stream<List<Map<String, dynamic>>> _defaultStreamFactory(
    String userId,
  ) {
    return Supabase.instance.client
        .from('pengguna')
        .stream(primaryKey: ['id'])
        .eq('id', userId);
  }

  static Future<void> _signOut() => authProvider.signOut();

  void bind(String? userId) {
    if (_userId == userId) return;
    _subscription?.cancel();
    _subscription = null;
    _userId = userId;
    _deactivated = false;
    if (userId == null) return;
    _subscription = _streamFactory(userId).listen(
      _handleRows,
      onError: (_) {
        // Realtime sementara putus: biarkan status terakhir apa adanya.
      },
    );
  }

  void _handleRows(List<Map<String, dynamic>> rows) {
    final userId = _userId;
    if (userId == null) return;

    Map<String, dynamic>? row;
    for (final candidate in rows) {
      if (candidate['id'] == userId) {
        row = candidate;
        break;
      }
    }
    if (row == null) return;

    if (row['aktif'] != false) {
      _deactivated = false;
      return;
    }
    if (_deactivated) return;

    _deactivated = true;
    unawaited(() async {
      try {
        await _onDeactivated();
      } catch (_) {
        // Logout gagal tetap dicoba lagi bila status berubah ke aktif lalu nonaktif.
      }
    }());
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _userId = null;
    super.dispose();
  }
}

final accountStatusController = AccountStatusController();
