import 'package:flutter_test/flutter_test.dart';

import '../../support/monkey.dart';
import '../../support/zeni_tester.dart';

void main() {
  setUpAll(loadPhoneFonts);

  monkey(1);
}
