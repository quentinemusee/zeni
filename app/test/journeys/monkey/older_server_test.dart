import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_supabase.dart';
import '../../support/monkey.dart';
import '../../support/zeni_tester.dart';

void main() {
  setUpAll(loadPhoneFonts);

  monkey(
    7,
    server: FakeSupabase()..missing.addAll(FakeSupabase.sinceTheTesters),
  );
}
