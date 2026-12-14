import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/features/accounts/presentation/accounts_page.dart';
import 'package:zeni/features/accounts/presentation/bank_return_page.dart';
import 'package:zeni/features/accounts/presentation/consent_page.dart';
import 'package:zeni/features/accounts/presentation/institutions_page.dart';
import 'package:zeni/features/accounts/presentation/manual_account_page.dart';
import 'package:zeni/features/accounts/presentation/net_worth_page.dart';
import 'package:zeni/features/auth/presentation/sign_in_page.dart';
import 'package:zeni/features/budgets/presentation/budget_page.dart';
import 'package:zeni/features/budgets/presentation/project_page.dart';
import 'package:zeni/features/budgets/presentation/savings_goal_page.dart';
import 'package:zeni/features/provisions/presentation/provision_page.dart';
import 'package:zeni/features/provisions/presentation/provisions_page.dart';
import 'package:zeni/features/settings/presentation/settings_page.dart';
import 'package:zeni/features/shared_expenses/presentation/balance_page.dart';
import 'package:zeni/features/sharing/presentation/join_page.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/home_page.dart';
import 'package:zeni/features/transactions/presentation/categories_page.dart';
import 'package:zeni/features/transactions/presentation/rules_page.dart';
import 'package:zeni/features/transactions/presentation/split_page.dart';
import 'package:zeni/features/transactions/presentation/transactions_page.dart';

part 'routes.g.dart';

@TypedGoRoute<SignInRoute>(path: '/sign-in')
class SignInRoute extends GoRouteData with $SignInRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const SignInPage();
}

@TypedGoRoute<HomeRoute>(
  path: '/',
  routes: [
    TypedGoRoute<SettingsRoute>(path: 'settings'),
    TypedGoRoute<AccountsRoute>(
      path: 'accounts',
      routes: [
        TypedGoRoute<InstitutionsRoute>(path: 'link'),
        TypedGoRoute<ManualAccountRoute>(path: 'manual'),
        TypedGoRoute<ConsentRoute>(path: 'consent'),
      ],
    ),
    TypedGoRoute<NetWorthRoute>(path: 'net-worth'),
    TypedGoRoute<BudgetRoute>(path: 'budget'),
    TypedGoRoute<SavingsGoalRoute>(path: 'savings-goal'),
    TypedGoRoute<ProjectRoute>(path: 'project'),
    TypedGoRoute<ProvisionsRoute>(path: 'provisions'),
    TypedGoRoute<ProvisionRoute>(path: 'provision'),
    TypedGoRoute<SpaceRoute>(
      path: 'space',
      routes: [TypedGoRoute<BalanceRoute>(path: 'balance')],
    ),
    TypedGoRoute<TransactionsRoute>(
      path: 'transactions',
      routes: [
        TypedGoRoute<CategoriesRoute>(path: 'categories'),
        TypedGoRoute<RulesRoute>(path: 'rules'),
        TypedGoRoute<SplitRoute>(path: 'split/:transactionId'),
      ],
    ),
  ],
)
class HomeRoute extends GoRouteData with $HomeRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const HomePage();
}

class SettingsRoute extends GoRouteData with $SettingsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsPage();
}

class AccountsRoute extends GoRouteData with $AccountsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AccountsPage();
}

class InstitutionsRoute extends GoRouteData with $InstitutionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InstitutionsPage();
}

/// The bank consent, started in a web view on the provider's page.
class ConsentRoute extends GoRouteData with $ConsentRoute {
  const new({required this.url, this.inBrowser = false});

  /// The provider's consent page.
  final String url;

  /// Whether the bank page opens in the browser rather than the bank app.
  final bool inBrowser;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ConsentPage(url: Uri.parse(url), inBrowser: inBrowser);
}

/// Creates a manual account, or edits the one with [id].
class ManualAccountRoute extends GoRouteData with $ManualAccountRoute {
  const new({this.id});

  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ManualAccountPage(accountId: id);
}

class NetWorthRoute extends GoRouteData with $NetWorthRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const NetWorthPage();
}

/// Creates a budget, or edits the one with [id].
class BudgetRoute extends GoRouteData with $BudgetRoute {
  const new({this.id});

  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      BudgetPage(budgetId: id);
}

/// Sets the monthly savings goal.
class SavingsGoalRoute extends GoRouteData with $SavingsGoalRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SavingsGoalPage();
}

/// Creates a project, or edits the one with [id].
class ProjectRoute extends GoRouteData with $ProjectRoute {
  const new({this.id});

  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ProjectPage(projectId: id);
}

/// The provisions and the recurring series.
class ProvisionsRoute extends GoRouteData with $ProvisionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ProvisionsPage();
}

/// Creates a provision, or edits the one with [id].
class ProvisionRoute extends GoRouteData with $ProvisionRoute {
  const new({this.id});

  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ProvisionPage(provisionId: id);
}

class TransactionsRoute extends GoRouteData with $TransactionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const TransactionsPage();
}

class CategoriesRoute extends GoRouteData with $CategoriesRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CategoriesPage();
}

class RulesRoute extends GoRouteData with $RulesRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const RulesPage();
}

/// Splits a transaction into several categories.
class SplitRoute extends GoRouteData with $SplitRoute {
  const new({required this.transactionId});

  final String transactionId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SplitPage(transactionId: transactionId);
}

/// The App Link the bank returns to (prod flavor).
@TypedGoRoute<BankReturnRoute>(path: '/bank/return')
class BankReturnRoute extends GoRouteData with $BankReturnRoute {
  const new({this.code, this.state, this.error});

  final String? code;

  /// The consent `state` echoed by the bank (shadowed in [build]).
  final String? state;
  final String? error;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      BankReturnPage(code: code, state: this.state, error: error);
}

/// The App Link the bank returns to (dev flavor).
@TypedGoRoute<DevBankReturnRoute>(path: '/dev/bank/return')
class DevBankReturnRoute extends GoRouteData with $DevBankReturnRoute {
  const new({this.code, this.state, this.error});

  final String? code;

  /// The consent `state` echoed by the bank (shadowed in [build]).
  final String? state;
  final String? error;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      BankReturnPage(code: code, state: this.state, error: error);
}

/// The current shared space.
class SpaceRoute extends GoRouteData with $SpaceRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const SpacePage();
}

/// Who owes whom in the current shared space.
class BalanceRoute extends GoRouteData with $BalanceRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BalancePage();
}

/// The App Link of an invitation (prod flavor).
@TypedGoRoute<InviteRoute>(path: '/invite')
class InviteRoute extends GoRouteData with $InviteRoute {
  const new({this.t});

  /// The invitation token.
  final String? t;

  @override
  Widget build(BuildContext context, GoRouterState state) => JoinPage(token: t);
}

/// The App Link of an invitation (dev flavor).
@TypedGoRoute<DevInviteRoute>(path: '/dev/invite')
class DevInviteRoute extends GoRouteData with $DevInviteRoute {
  const new({this.t});

  /// The invitation token.
  final String? t;

  @override
  Widget build(BuildContext context, GoRouterState state) => JoinPage(token: t);
}
