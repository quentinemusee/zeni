import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/monkey.dart';
import '../../support/zeni_tester.dart';

void main() {
  setUpAll(loadPhoneFonts);

  monkey(3, locks: true, phone: Phone.small, brightness: Brightness.dark);
}
