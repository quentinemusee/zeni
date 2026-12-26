import 'dart:math';

import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/label_group.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';

/// Guesses the categories of the transactions the server could not sort,
/// from what the user sorted before and from the words of trades.
final class SuggestCategories {
  /// Learns from the sorted transactions of [history], in [categories].
  new({
    required Iterable<AccountTransaction> history,
    required Iterable<Category> categories,
  }) : _categories = {
         for (final category in categories)
           if (!category.hidden &&
               category.systemKind != CategorySystemKind.uncategorized)
             category.id: category,
       } {
    for (final transaction in history) {
      final category = _categories[transaction.categoryId];
      if (category == null || transaction.isTransfer) continue;
      final incoming = !transaction.amount.isNegative;
      final uses = _uses[(category.spaceId, incoming)] ??= {};
      uses[category.id] = (uses[category.id] ?? 0) + 1;
      if (!_labels.add((category.id, transaction.normalizedLabel, incoming))) {
        continue;
      }
      for (final word in _wordsOf(transaction.normalizedLabel)) {
        final counts = _words[(category.spaceId, incoming, word)] ??=
            <String, int>{};
        counts[category.id] = (counts[category.id] ?? 0) + 1;
      }
    }
  }

  final Map<String, Category> _categories;
  final _labels = <(String, String, bool)>{};
  final _uses = <(String, bool), Map<String, int>>{};
  final _words = <(String, bool, String), Map<String, int>>{};

  static final _separators = RegExp('[^a-z&]+');

  static Set<String> _wordsOf(String label) => {
    for (final word in TransactionFilter.fold(label).split(_separators))
      if (word.length >= 3) word,
  };

  /// Up to [count] category ids for [group], the likeliest first.
  List<String> call(LabelGroup group, {int count = 4}) {
    final spaceId = group.latest.spaceId;
    final incoming = group.isIncoming;
    final words = _wordsOf(group.latest.normalizedLabel);
    final scores = <String, double>{};
    void add(String id, double score) => scores[id] = (scores[id] ?? 0) + score;

    for (final word in words) {
      // A word the user always sorts the same way says more than one found
      // everywhere, such as a city.
      final seen = _words[(spaceId, incoming, word)];
      if (seen != null) {
        final total = seen.values.reduce((a, b) => a + b);
        for (final MapEntry(key: id, value: times) in seen.entries) {
          add(id, 4 * times / total / seen.length);
        }
      }
    }
    if (!incoming) {
      final keys = {
        for (final word in words)
          for (final MapEntry(:key, value: trades) in _trades.entries)
            if (trades.any((trade) => _names(trade, word))) key,
      };
      for (final category in _categories.values) {
        if (category.spaceId == spaceId && keys.contains(category.nameKey)) {
          add(category.id, 5);
        }
      }
    }
    // The most used categories complete the choice.
    final uses = _uses[(spaceId, incoming)] ?? const {};
    final most = uses.values.fold(1, max);
    for (final MapEntry(key: id, value: times) in uses.entries) {
      add(id, times / most);
    }
    for (final category in _categories.values) {
      if (category.spaceId != spaceId) continue;
      final isIncome = category.systemKind == CategorySystemKind.income;
      if (isIncome && incoming) add(category.id, 6);
      if (isIncome && !incoming) scores.remove(category.id);
    }

    final ids = scores.keys.toList()
      ..sort((a, b) {
        final byScore = scores[b]!.compareTo(scores[a]!);
        if (byScore != 0) return byScore;
        return _categories[a]!.position.compareTo(_categories[b]!.position);
      });
    return ids.take(count).toList();
  }

  /// Whether [word] is [trade] or, for a long one, starts with it.
  static bool _names(String trade, String word) =>
      word == trade || (trade.length >= 6 && word.startsWith(trade));

  /// The words of trades (not of brands), by default category.
  static const _trades = {
    'groceries': [
      'boulangerie', 'boulanger', 'patisserie', 'boucherie', 'poissonnerie', //
      'fromagerie', 'primeur', 'epicerie', 'supermarche', 'hypermarche',
      'supermarket', 'grocery', 'bakery', 'marche', 'market', 'bio',
    ],
    'restaurants': [
      'restaurant', 'resto', 'brasserie', 'bistrot', 'bistro', 'pizzeria', //
      'pizza', 'sushi', 'burger', 'kebab', 'creperie', 'traiteur', 'cafe',
      'coffee', 'snack', 'tacos', 'ramen', 'cantine',
    ],
    'fuel': ['station', 'carburant', 'essence', 'petrol'],
    'tolls_parking': ['parking', 'parc', 'peage', 'autoroute', 'indigo'],
    'public_transport': [
      'metro',
      'tramway',
      'taxi',
      'vtc',
      'velo',
      'transports',
    ],
    'train_plane': ['gare', 'train', 'airlines', 'airways', 'aeroport'],
    'vehicle_maintenance': ['garage', 'pneus', 'carrosserie', 'lavage'],
    'pharmacy': ['pharmacie', 'parapharmacie', 'pharmacy'],
    'doctor': [
      'medecin', 'docteur', 'dentiste', 'dentaire', 'laboratoire', //
      'clinique', 'hopital', 'cabinet', 'opticien', 'optique', 'kine',
    ],
    'outings': [
      'cinema',
      'theatre',
      'concert',
      'billetterie',
      'bowling',
      'bar',
    ],
    'culture': ['librairie', 'musee', 'bookshop', 'presse', 'livres'],
    'sport': ['sport', 'fitness', 'piscine', 'gym', 'escalade', 'club'],
    'holidays': ['hotel', 'camping', 'auberge', 'hostel', 'gite'],
    'clothing': ['vetements', 'chaussures', 'pressing', 'mode'],
    'home_goods': ['meubles', 'decoration', 'mobilier'],
    'home_maintenance': [
      'bricolage',
      'jardinerie',
      'quincaillerie',
      'plombier',
    ],
    'gifts': ['fleuriste', 'fleurs', 'cadeau', 'jouets'],
    'insurance': ['assurance', 'assurances', 'insurance'],
    'health_insurance': ['mutuelle'],
    'rent': ['loyer', 'rent'],
    'taxes': ['impot', 'impots', 'amende', 'dgfip'],
    'bank_fees': ['cotisation', 'commission', 'frais', 'agios'],
    'cash': ['retrait', 'dab', 'distributeur'],
    'education': ['ecole', 'universite', 'creche', 'cantine', 'formation'],
  };
}
