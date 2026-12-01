import 'package:flutter/widgets.dart';

/// Menjadwalkan [onTrigger] sekali per frame saat [listenable] memberi notifikasi.
///
/// Dipakai halaman tujuan supaya perubahan badge realtime juga memicu auto-read,
/// bukan hanya saat data halaman selesai dimuat atau tab diganti.
class NotificationConsumeTrigger {
  NotificationConsumeTrigger({
    required Listenable listenable,
    required VoidCallback onTrigger,
  }) : _listenable = listenable,
       _onTrigger = onTrigger {
    _listenable.addListener(_handleChange);
  }

  final Listenable _listenable;
  final VoidCallback _onTrigger;
  bool _scheduled = false;
  bool _disposed = false;

  void _handleChange() {
    if (_disposed || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (_disposed) return;
      _onTrigger();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _listenable.removeListener(_handleChange);
  }
}
