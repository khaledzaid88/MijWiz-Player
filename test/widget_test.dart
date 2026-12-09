import 'package:flutter_test/flutter_test.dart';
import 'package:mijwiz/data/arabic_search.dart';

void main() {
  test('Arabizi matches Arabic names', () {
    expect(matchScore('3amr diab', 'عمرو دياب') > 0, isTrue);
    expect(matchScore('elissa', 'اليسا') > 0, isTrue);
    expect(matchScore('أليسا', 'اليسا') > 0, isTrue);
  });
}
