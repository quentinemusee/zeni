import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/common_account.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/domain/usecases/sharing_changes.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';

part 'sharing_providers.g.dart';

/// The members of [spaceId], from the cache.
@riverpod
Stream<List<SpaceMember>> spaceMembers(Ref ref, String spaceId) =>
    ref.watch(sharingRepositoryProvider).watchMembers(spaceId);

/// The requests of [spaceId], newest first, from the cache.
@riverpod
Stream<List<SpaceRequest>> spaceRequests(Ref ref, String spaceId) =>
    ref.watch(sharingRepositoryProvider).watchRequests(spaceId);

/// The levels at which accounts show in the user's shared spaces.
@riverpod
Stream<Map<AccountVisibilityKey, AccountVisibility>> accountVisibilities(
  Ref ref,
) => ref.watch(sharingRepositoryProvider).watchVisibilities();

/// The other sources of the common accounts, from the cache.
@riverpod
Stream<List<AccountSource>> accountSources(Ref ref) =>
    ref.watch(sharingRepositoryProvider).watchAccountSources();

/// Every cached account, whatever the current space, payment cards included.
@riverpod
Stream<List<Account>> cachedAccounts(Ref ref) =>
    ref.watch(accountsRepositoryProvider).watchAccounts();

@riverpod
SharingChanges sharingChanges(Ref ref) => SharingChanges(
  ref.watch(sharingRepositoryProvider),
  ref.watch(spacesRepositoryProvider),
);
