import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/monkey.dart';
import '../support/zeni_tester.dart';

void main() {
  setUpAll(loadPhoneFonts);

  monkey(1);
  monkey(2, locale: const Locale('fr'));
  monkey(3, locks: true, phone: Phone.small, brightness: Brightness.dark);
  monkey(4, phone: Phone.small, locale: const Locale('fr'), textScale: 1.5);
}
