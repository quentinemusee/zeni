import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/ignored_series.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/domain/usecases/provision_changes.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'provisions_providers.g.dart';

/// The cached provisions of the personal space.
@riverpod
Stream<List<Provision>> provisions(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return Stream.value(const []);
  return ref.watch(provisionsRepositoryProvider).watchProvisions(space.id);
}

/// The cached recurring series of the personal space.
@riverpod
Stream<List<RecurringSeries>> recurringSeries(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return Stream.value(const []);
  return ref.watch(provisionsRepositoryProvider).watchRecurring(space.id);
}

/// What the members of the space stopped expecting, the latest first.
@riverpod
Stream<List<IgnoredSeries>> ignoredSeries(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return Stream.value(const []);
  return ref.watch(provisionsRepositoryProvider).watchIgnored(space.id);
}

/// The cached balance header of the personal space, one per currency.
@riverpod
Stream<List<BalanceHeader>> balanceHeader(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return Stream.value(const []);
  return ref.watch(provisionsRepositoryProvider).watchHeader(space.id);
}

/// The provision each linked transaction pays, by transaction id.
@riverpod
Stream<Map<String, String>> provisionLinks(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null) return Stream.value(const {});
  return ref.watch(provisionsRepositoryProvider).watchLinks(space.id);
}

@riverpod
ProvisionChanges provisionChanges(Ref ref) => ProvisionChanges(
  ref.watch(provisionsRepositoryProvider),
  ref.watch(budgetsRepositoryProvider),
);
