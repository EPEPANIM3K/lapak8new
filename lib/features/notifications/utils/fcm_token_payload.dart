Map<String, dynamic> fcmTokenPayload(
  String userId,
  String token, {
  String platform = 'android',
  DateTime? now,
}) {
  return {
    'user_id': userId,
    'token': token,
    'platform': platform,
    'diperbarui_pada': (now ?? DateTime.now().toUtc()).toIso8601String(),
  };
}
