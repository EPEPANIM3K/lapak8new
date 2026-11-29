List<int> availableBookingStartHours({
  required DateTime date,
  required DateTime now,
  required Iterable<int> hours,
}) {
  return hours.where((hour) {
    final start = DateTime(date.year, date.month, date.day, hour);
    return start.isAfter(now);
  }).toList(growable: false);
}
