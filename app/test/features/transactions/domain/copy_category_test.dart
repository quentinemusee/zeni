import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_copy.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/domain/usecases/copy_category.dart';

class MockTransactionsRepository extends Mock implements TransactionsRepository;

/// A category of [space]; its id tells its space and its name.
Category category(
  String space,
  String name, {
  String? parent,
  String? key,
  CategorySystemKind? system,
  bool hidden = false,
  int position = 0,
}) => Category(
  id: '$space/$name',
  spaceId: space,
  parentId: parent == null ? null : '$space/$parent',
  nameKey: key,
  name: key == null ? name : null,
  icon: 'park',
  color: '#43A047',
  systemKind: system,
  hidden: hidden,
  position: position,
);

CategoryLook look(String name) => (name: name, icon: 'park', color: '#43A047');

String nameOf(Category category) =>
    category.name ??
    switch (category.nameKey) {
      'housing' => 'Housing',
      _ => 'Other',
    };

void main() {
  /// What the group has: a default category, completed, and one of its own.
  final shared = [
    category('group', 'Housing', key: 'housing'),
    category('group', 'Cleaning', parent: 'Housing'),
    category('group', 'Garden'),
    category('group', 'Tools', parent: 'Garden', position: 1),
    category('group', 'Plants', parent: 'Garden'),
    category('group', 'Pond', parent: 'Garden', hidden: true),
  ];

  CategoryCopy copy(String name, List<Category> own) {
    final all = [...shared, category('me', 'Housing', key: 'housing'), ...own];
    return CategoryCopy.of(
      all.firstWhere((category) => category.id == 'group/$name'),
      categories: all,
      spaceId: 'me',
      name: nameOf,
    );
  }

  group('CategoryCopy', () {
    test('a main category comes with the subcategories it shows', () {
      final garden = copy('Garden', const []);
      expect(garden.isEmpty, isFalse);
      expect(garden.spaceId, 'me');
      expect(garden.main, look('Garden'));
      expect(garden.mainId, isNull);
      expect(garden.subcategories, [look('Plants'), look('Tools')]);
      expect(garden.hiddenIds, isEmpty);
    });

    test('a subcategory comes with its main category', () {
      final tools = copy('Tools', const []);
      expect(tools.main, look('Garden'));
      expect(tools.mainId, isNull);
      expect(tools.subcategories, [look('Tools')]);
    });

    test('a default category is the same one everywhere', () {
      final cleaning = copy('Cleaning', const []);
      expect(cleaning.mainId, 'me/Housing');
      expect(cleaning.subcategories, [look('Cleaning')]);
      expect(cleaning.isEmpty, isFalse);
    });

    test('completes what reads the same', () {
      final garden = copy('Garden', [
        category('me', 'GARDEN'),
        category('me', 'Plants', parent: 'GARDEN'),
      ]);
      expect(garden.mainId, 'me/GARDEN');
      expect(garden.subcategories, [look('Tools')]);
      expect(garden.isEmpty, isFalse);
    });

    test('the same name elsewhere is another category', () {
      final garden = copy('Garden', [
        category('me', 'Garden', parent: 'Housing'),
        category('me', 'Leisure'),
        category('me', 'Tools', parent: 'Leisure'),
      ]);
      expect(garden.mainId, isNull);
      expect(garden.subcategories, [look('Plants'), look('Tools')]);
    });

    test('a system category is never completed', () {
      final garden = copy('Garden', [
        category('me', 'Garden', system: CategorySystemKind.savings),
      ]);
      expect(garden.mainId, isNull);
    });

    test('there is nothing to copy twice', () {
      final own = [
        category('me', 'Garden'),
        category('me', 'Plants', parent: 'Garden'),
        // Hidden on purpose: the main category does not bring it back.
        category('me', 'Tools', parent: 'Garden', hidden: true),
      ];
      expect(copy('Garden', own).isEmpty, isTrue);
      expect(copy('Plants', own).isEmpty, isTrue);
    });

    test('shows again what is asked for and was hidden', () {
      final tools = copy('Tools', [
        category('me', 'Garden', hidden: true),
        category('me', 'Tools', parent: 'Garden', hidden: true),
      ]);
      expect(tools.isEmpty, isFalse);
      expect(tools.subcategories, isEmpty);
      expect(tools.hiddenIds, ['me/Garden', 'me/Tools']);
    });
  });

  group('CopyCategory', () {
    late MockTransactionsRepository repository;
    late List<Category> categories;

    setUpAll(() => registerFallbackValue(copy('Garden', const [])));

    setUp(() {
      repository = MockTransactionsRepository();
      categories = [...shared];
      when(repository.refresh).thenAnswer((_) async => const Ok(null));
      when(repository.watchCategories)
          .thenAnswer((_) => Stream.value(categories));
      when(() => repository.copyCategory(any()))
          .thenAnswer((_) async => const Ok(null));
    });

    Future<Result<void, Failure>> run() =>
        CopyCategory(repository)('group/Garden', spaceId: 'me', name: nameOf);

    test('starts from what the server has now', () async {
      when(repository.refresh).thenAnswer((_) async {
        categories = [...shared, category('me', 'Garden')];
        return const Ok(null);
      });
      expect((await run()).isOk, isTrue);
      final copied =
          verify(() => repository.copyCategory(captureAny())).captured.single
              as CategoryCopy;
      expect(copied.mainId, 'me/Garden');
      expect(copied.subcategories, [look('Plants'), look('Tools')]);
    });

    test('does nothing without the server', () async {
      when(repository.refresh)
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect((await run()).failureOrNull, isA<NetworkFailure>());
      verifyNever(() => repository.copyCategory(any()));
    });

    test('tells when the category is gone', () async {
      categories = const [];
      expect((await run()).failureOrNull, isA<NotFoundFailure>());
      verifyNever(() => repository.copyCategory(any()));
    });
  });
}
