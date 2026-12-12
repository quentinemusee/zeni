import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/accounts/presentation/open_consent.dart';

/// Picks the bank to link, then opens its consent page.
class InstitutionsPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<InstitutionsPage> createState() => _InstitutionsPageState();
}

class _InstitutionsPageState extends ConsumerState<InstitutionsPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final institutions = ref.watch(institutionsProvider);
    final busy = ref.watch(accountsControllerProvider).isLoading;
    final controller = ref.read(accountsControllerProvider.notifier);

    ref.listen(accountsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.institutionsTitle),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: l10n.institutionsSearch,
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
        ),
      ),
      body: switch (institutions) {
        AsyncData(:final value) => Builder(
          builder: (context) {
            final matches = value.where((i) => i.matches(_query)).toList();
            if (matches.isEmpty) {
              return Center(child: Text(l10n.institutionsEmpty));
            }
            return Stack(
              children: [
                ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final institution = matches[index];
                    return ListTile(
                      leading: _Logo(url: institution.logoUrl),
                      title: Text(institution.name),
                      enabled: !busy,
                      onTap: () =>
                          openConsent(context, controller, institution),
                    );
                  },
                ),
                if (busy) const LinearProgressIndicator(),
              ],
            );
          },
        ),
        AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.failureMessage(
                    error is Failure ? error : UnexpectedFailure(error),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(institutionsProvider),
                  child: Text(l10n.retry),
                ),
              ],
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Logo extends StatelessWidget {
  const new({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    const placeholder = Icon(Icons.account_balance_outlined);
    if (url == null) return placeholder;
    return SizedBox.square(
      dimension: 40,
      child: Image.network(
        url!,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}
