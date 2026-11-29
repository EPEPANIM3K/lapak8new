import 'package:flutter_test/flutter_test.dart';
import 'package:lapak8new/features/borrowings/utils/booking_time_options.dart';

void main() {
  test('excludes start times that have already passed today', () {
    expect(
      availableBookingStartHours(
        date: DateTime(2026, 11, 29),
        now: DateTime(2026, 11, 29, 11, 28),
        hours: [8, 9, 10, 11, 12, 13],
      ),
      [12, 13],
    );
  });

  test('keeps all start times available on a future date', () {
    expect(
      availableBookingStartHours(
        date: DateTime(2026, 11, 30),
        now: DateTime(2026, 11, 29, 11, 28),
        hours: [8, 9, 10, 11, 12, 13],
      ),
      [8, 9, 10, 11, 12, 13],
    );
  });

  test('returns no start times after the last booking hour today', () {
    expect(
      availableBookingStartHours(
        date: DateTime(2026, 11, 29),
        now: DateTime(2026, 11, 29, 16),
        hours: [8, 9, 10, 11, 12, 13, 14, 15],
      ),
      isEmpty,
    );
  });
}
