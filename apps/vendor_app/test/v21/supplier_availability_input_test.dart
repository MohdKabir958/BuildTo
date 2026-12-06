import 'package:flutter_test/flutter_test.dart';
import 'package:vendor_app/v21/delivery/supplier_availability_view.dart';

void main() {
  test('split operating windows preserve exact minutes', () {
    expect(parseOpeningWindows('09:00-12:00,13:00-18:00'), [
      [540, 720],
      [780, 1080]
    ]);
    expect(parseOpeningWindows(''), isEmpty);
    expect(parseOpeningWindows('00:00-24:00'), [
      [0, 1440]
    ]);
    expect(() => parseOpeningWindows('09:00-12:00,11:00-18:00'),
        throwsFormatException);
    expect(() => parseOpeningWindows('25:00-26:00'), throwsFormatException);
  });
  test('closures validate actual dates', () {
    expect(parseHolidayClosures('2027-01-01'), {'2027-01-01': <List<int>>[]});
    expect(() => parseHolidayClosures('2027-02-30'), throwsFormatException);
  });
}
