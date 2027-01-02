import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/app_shell.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/accounts/presentation/account_page.dart';
import 'package:zeni/features/accounts/presentation/accounts_page.dart';
import 'package:zeni/features/accounts/presentation/bank_return_page.dart';
import 'package:zeni/features/accounts/presentation/consent_page.dart';
import 'package:zeni/features/accounts/presentation/institutions_page.dart';
import 'package:zeni/features/accounts/presentation/manual_account_page.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/presentation/auth_link_page.dart';
import 'package:zeni/features/auth/presentation/change_password_page.dart';
import 'package:zeni/features/auth/presentation/email_sign_in_page.dart';
import 'package:zeni/features/auth/presentation/mail_code_page.dart';
import 'package:zeni/features/auth/presentation/sign_in_page.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budget_detail_page.dart';
import 'package:zeni/features/budgets/presentation/budget_page.dart';
import 'package:zeni/features/budgets/presentation/budgets_page.dart';
import 'package:zeni/features/budgets/presentation/month_shares_page.dart';
import 'package:zeni/features/budgets/presentation/months_page.dart';
import 'package:zeni/features/budgets/presentation/project_page.dart';
import 'package:zeni/features/budgets/presentation/savings_goal_page.dart';
import 'package:zeni/features/contributions/presentation/contribution_plan_page.dart';
import 'package:zeni/features/contributions/presentation/contributions_page.dart';
import 'package:zeni/features/files/presentation/import_page.dart';
import 'package:zeni/features/files/presentation/which_account_page.dart';
import 'package:zeni/features/home/presentation/home_page.dart';
import 'package:zeni/features/notifications/presentation/activity_page.dart';
import 'package:zeni/features/notifications/presentation/alerts_page.dart';
import 'package:zeni/features/provisions/presentation/provision_page.dart';
import 'package:zeni/features/provisions/presentation/provisions_page.dart';
import 'package:zeni/features/settings/presentation/delete_account_page.dart';
import 'package:zeni/features/settings/presentation/settings_page.dart';
import 'package:zeni/features/shared_expenses/presentation/balance_page.dart';
import 'package:zeni/features/sharing/presentation/join_page.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/transactions/presentation/categories_page.dart';
import 'package:zeni/features/transactions/presentation/quick_sort_page.dart';
import 'package:zeni/features/transactions/presentation/rules_page.dart';
import 'package:zeni/features/transactions/presentation/split_page.dart';
import 'package:zeni/features/transactions/presentation/transactions_page.dart';

part 'routes.g.dart';

/// The navigator above the tabs. What takes the whole screen (forms,
/// settings, quick sort) shows there; the tabs keep their own navigator.
final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

@TypedGoRoute<SignInRoute>(
  path: '/sign-in',
  routes: [TypedGoRoute<EmailSignInRoute>(path: 'email')],
)
class SignInRoute extends GoRouteData with $SignInRoute {
  const new({this.from});

  /// The link that opened the app, to follow once signed in.
  final String? from;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SignInPage(from: from);
}

/// Signing in with an address and a password, or creating such an account.
class EmailSignInRoute extends GoRouteData with $EmailSignInRoute {
  const new({this.from});

  /// The link that opened the app, to follow once signed in.
  final String? from;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EmailSignInPage();
}

/// The four tabs. `go` to a tab, `push` everything else: Back then returns
/// to where the user was, whichever tab it was.
@TypedStatefulShellRoute<AppShellRoute>(
  branches: [
    TypedStatefulShellBranch<HomeBranch>(
      routes: [
        TypedGoRoute<HomeRoute>(
          path: '/',
          routes: [TypedGoRoute<ActivityRoute>(path: 'activity')],
        ),
      ],
    ),
    TypedStatefulShellBranch<AccountsBranch>(
      routes: [
        TypedGoRoute<AccountsRoute>(
          path: '/accounts',
          routes: [
            TypedGoRoute<InstitutionsRoute>(path: 'link'),
            TypedGoRoute<ManualAccountRoute>(path: 'manual'),
            TypedGoRoute<ConsentRoute>(path: 'consent'),
            TypedGoRoute<AccountRoute>(
              path: ':accountId',
              routes: [TypedGoRoute<ImportRoute>(path: 'import')],
            ),
          ],
        ),
      ],
    ),
    TypedStatefulShellBranch<TransactionsBranch>(
      routes: [
        TypedGoRoute<TransactionsRoute>(
          path: '/transactions',
          routes: [
            TypedGoRoute<QuickSortRoute>(path: 'sort'),
            TypedGoRoute<CategoriesRoute>(path: 'categories'),
            TypedGoRoute<RulesRoute>(path: 'rules'),
            TypedGoRoute<SplitRoute>(path: 'split/:transactionId'),
          ],
        ),
      ],
    ),
    TypedStatefulShellBranch<BudgetsBranch>(
      routes: [
        TypedGoRoute<BudgetsRoute>(
          path: '/budgets',
          routes: [
            TypedGoRoute<CategorySpendingRoute>(path: 'category/:categoryId'),
            TypedGoRoute<MonthsRoute>(path: 'months'),
            TypedGoRoute<MonthSharesRoute>(path: 'shares'),
            TypedGoRoute<BudgetDetailRoute>(path: ':budgetId'),
          ],
        ),
      ],
    ),
  ],
)
class AppShellRoute extends StatefulShellRouteData {
  const new();

  @override
  Widget builder(
    BuildContext context,
    GoRouterState state,
    StatefulNavigationShell navigationShell,
  ) => AppShell(navigationShell: navigationShell);
}

class HomeBranch extends StatefulShellBranchData {
  const new();
}

class AccountsBranch extends StatefulShellBranchData {
  const new();
}

class TransactionsBranch extends StatefulShellBranchData {
  const new();
}

class BudgetsBranch extends StatefulShellBranchData {
  const new();
}

class HomeRoute extends GoRouteData with $HomeRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const HomePage();
}

/// What happened lately.
class ActivityRoute extends GoRouteData with $ActivityRoute {
  const new({this.open});

  /// The notification to open at once, as if the user had tapped its line.
  final String? open;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ActivityPage(open: open);
}

class AccountsRoute extends GoRouteData with $AccountsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AccountsPage();
}

/// An account with its operations.
class AccountRoute extends GoRouteData with $AccountRoute {
  const new({required this.accountId, this.$extra});

  final String accountId;

  /// The file that has just filled the account, if any.
  final PickedDocument? $extra;

  // The page may show another account since: the file leads back to this one.
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      AccountPage(key: ObjectKey($extra), accountId: accountId);
}

class ImportRoute extends GoRouteData with $ImportRoute {
  const new({required this.accountId});

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  /// The account that receives the operations of a file.
  final String accountId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ImportPage(accountId: accountId);
}

/// The way into the import from a file rather than from an account.
@TypedGoRoute<ImportFileRoute>(path: '/import')
class ImportFileRoute extends GoRouteData with $ImportFileRoute {
  const new({this.$extra});

  /// The file; without one, the phone asks for it.
  final PickedDocument? $extra;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      WhichAccountPage(file: $extra);
}

/// The import above the page that asked for the account: Back asks again.
@TypedGoRoute<ImportIntoRoute>(path: '/import/:accountId')
class ImportIntoRoute extends GoRouteData with $ImportIntoRoute {
  const new({required this.accountId, this.$extra});

  final String accountId;

  final PickedDocument? $extra;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ImportPage(accountId: accountId, file: $extra);
}

/// The same page above one that hides the tabs.
@TypedGoRoute<AccountAboveRoute>(path: '/account/:accountId')
class AccountAboveRoute extends GoRouteData with $AccountAboveRoute {
  const new({required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      AccountPage(accountId: accountId);
}

/// Whether the tabs show, or a page of one of them. Such a page cannot be
/// pushed above one that hides the tabs: they would exist twice.
bool _showsTabs(BuildContext context) =>
    GoRouter.of(context).routerDelegate.currentConfiguration.matches.last
        is ShellRouteMatch;

/// Opens [route], a page of a tab, above what is on the screen: Back returns
/// there. When another finger has just opened a page that hides the tabs, that
/// one stays.
Future<void> openInTab(BuildContext context, GoRouteData route) async {
  if (_showsTabs(context)) await route.push<void>(context);
}

/// Opens an account above what is on the screen: Back returns there.
Future<void> openAccount(BuildContext context, String accountId) =>
    _showsTabs(context)
    ? AccountRoute(accountId: accountId).push<void>(context)
    : AccountAboveRoute(accountId: accountId).push<void>(context);

/// Opens the form that [route] shows, unless nothing can be changed for now;
/// a form that makes a change of the kind [keeps] opens when the phone keeps
/// that kind without a connection.
Future<void> openForm(
  BuildContext context,
  GoRouteData route, {
  String? keeps,
}) async {
  if (!ReadOnly.refuses(context, keeps: keeps)) await route.push<void>(context);
}

class InstitutionsRoute extends GoRouteData with $InstitutionsRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InstitutionsPage();
}

class ManualAccountRoute extends GoRouteData with $ManualAccountRoute {
  const new({this.id});

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  /// The account to edit; `null` to create one.
  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ManualAccountPage(accountId: id);
}

class ConsentRoute extends GoRouteData with $ConsentRoute {
  const new({this.$extra, this.inBrowser = false});

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  /// The consent page of the bank. Never part of the location: a link that
  /// another app sends could otherwise show any page under the name of the
  /// bank.
  final Uri? $extra;

  /// Whether it opens in the browser rather than in the app.
  final bool inBrowser;

  @override
  String? redirect(BuildContext context, GoRouterState state) =>
      $extra == null ? const AccountsRoute().location : null;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ConsentPage(url: $extra!, inBrowser: inBrowser);
}

class TransactionsRoute extends GoRouteData with $TransactionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const TransactionsPage();
}

class QuickSortRoute extends GoRouteData with $QuickSortRoute {
  const new({this.month});

  /// A day of the calendar month that names the budget month to sort; `null`
  /// for everything.
  final DateTime? month;

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) => QuickSortPage(
    month: switch (month) {
      DateTime(:final year, :final month) => BudgetMonth(year, month),
      null => null,
    },
  );
}

class CategoriesRoute extends GoRouteData with $CategoriesRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CategoriesPage();
}

class RulesRoute extends GoRouteData with $RulesRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) => const RulesPage();
}

class SplitRoute extends GoRouteData with $SplitRoute {
  const new({required this.transactionId});

  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String transactionId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SplitPage(transactionId: transactionId);
}

class BudgetsRoute extends GoRouteData with $BudgetsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BudgetsPage();
}

/// A budget with the operations it counts.
class BudgetDetailRoute extends GoRouteData with $BudgetDetailRoute {
  const new({required this.budgetId});

  final String budgetId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      BudgetDetailPage(budgetId: budgetId);
}

/// The months side by side: what one costs, and where it goes.
class MonthsRoute extends GoRouteData with $MonthsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const MonthsPage();
}

/// Where the month shown went, one category at a time.
class MonthSharesRoute extends GoRouteData with $MonthSharesRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MonthSharesPage();
}

/// What is spent in a category, whether a budget limits it or not.
class CategorySpendingRoute extends GoRouteData with $CategorySpendingRoute {
  const new({required this.categoryId});

  final String categoryId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      BudgetDetailPage.ofCategory(categoryId: categoryId);
}

@TypedGoRoute<SettingsRoute>(
  path: '/settings',
  routes: [
    TypedGoRoute<AlertsRoute>(path: 'alerts'),
    TypedGoRoute<DeleteAccountRoute>(path: 'delete-account'),
    TypedGoRoute<ChangePasswordRoute>(path: 'password'),
  ],
)
class SettingsRoute extends GoRouteData with $SettingsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsPage();
}

/// What the user wants to be told.
class AlertsRoute extends GoRouteData with $AlertsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const AlertsPage();
}

/// What deleting the account takes away, before doing it.
class DeleteAccountRoute extends GoRouteData with $DeleteAccountRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const DeleteAccountPage();
}

/// The password of the account, replaced by who knows it.
class ChangePasswordRoute extends GoRouteData with $ChangePasswordRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ChangePasswordPage();
}

@TypedGoRoute<BudgetRoute>(path: '/budget')
class BudgetRoute extends GoRouteData with $BudgetRoute {
  const new({this.id, this.categoryId});

  /// The budget to edit; `null` to create one.
  final String? id;

  /// The category a new budget limits; `null` to choose it in the form.
  final String? categoryId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      BudgetPage(budgetId: id, categoryId: categoryId);
}

@TypedGoRoute<SavingsGoalRoute>(path: '/savings-goal')
class SavingsGoalRoute extends GoRouteData with $SavingsGoalRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SavingsGoalPage();
}

@TypedGoRoute<ProjectRoute>(path: '/project')
class ProjectRoute extends GoRouteData with $ProjectRoute {
  const new({this.id});

  /// The project to edit; `null` to create one.
  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ProjectPage(projectId: id);
}

@TypedGoRoute<ProvisionsRoute>(path: '/provisions')
class ProvisionsRoute extends GoRouteData with $ProvisionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ProvisionsPage();
}

@TypedGoRoute<ProvisionRoute>(path: '/provision')
class ProvisionRoute extends GoRouteData with $ProvisionRoute {
  const new({this.id});

  /// The provision to edit; `null` to create one.
  final String? id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ProvisionPage(provisionId: id);
}

@TypedGoRoute<SpaceRoute>(
  path: '/space',
  routes: [
    TypedGoRoute<BalanceRoute>(path: 'balance'),
    TypedGoRoute<ContributionsRoute>(
      path: 'contributions',
      routes: [TypedGoRoute<ContributionPlanRoute>(path: 'plan')],
    ),
  ],
)
class SpaceRoute extends GoRouteData with $SpaceRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const SpacePage();
}

class BalanceRoute extends GoRouteData with $BalanceRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BalancePage();
}

class ContributionsRoute extends GoRouteData with $ContributionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ContributionsPage();
}

class ContributionPlanRoute extends GoRouteData with $ContributionPlanRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ContributionPlanPage();
}

/// A page opened by a link, from a bank or from an invitation: it is already
/// there, instead of sliding over what the user had left, and nothing of it
/// remains below. The tabs can then come back at once.
class _LinkPage extends NoTransitionPage<void> {
  new(GoRouterState state, {required super.child}) : super(key: state.pageKey);
}

/// The App Link the bank returns to (prod flavor).
@TypedGoRoute<BankReturnRoute>(path: '/bank/return')
class BankReturnRoute extends GoRouteData with $BankReturnRoute {
  const new({this.code, this.state, this.error});

  final String? code;

  /// The consent `state` echoed by the bank (shadowed in [buildPage]).
  final String? state;
  final String? error;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _LinkPage(
    state,
    child: BankReturnPage(code: code, state: this.state, error: error),
  );
}

/// The App Link the bank returns to (dev flavor).
@TypedGoRoute<DevBankReturnRoute>(path: '/dev/bank/return')
class DevBankReturnRoute extends GoRouteData with $DevBankReturnRoute {
  const new({this.code, this.state, this.error});

  final String? code;

  /// The consent `state` echoed by the bank (shadowed in [buildPage]).
  final String? state;
  final String? error;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _LinkPage(
    state,
    child: BankReturnPage(code: code, state: this.state, error: error),
  );
}

/// The App Link of an invitation (prod flavor).
@TypedGoRoute<InviteRoute>(path: '/invite')
class InviteRoute extends GoRouteData with $InviteRoute {
  const new({this.t});

  /// The invitation token.
  final String? t;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _LinkPage(state, child: JoinPage(token: t));
}

/// The App Link of an invitation (dev flavor).
@TypedGoRoute<DevInviteRoute>(path: '/dev/invite')
class DevInviteRoute extends GoRouteData with $DevInviteRoute {
  const new({this.t});

  /// The invitation token.
  final String? t;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _LinkPage(state, child: JoinPage(token: t));
}

/// Where a mail is awaited and its code typed. No link leads there: the app
/// opens it once the mail is sent.
@TypedGoRoute<MailCodeRoute>(path: '/auth/code')
class MailCodeRoute extends GoRouteData with $MailCodeRoute {
  const new();

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _LinkPage(state, child: const MailCodePage());
}

/// The App Link of the mail that confirms an address (prod flavor).
///
/// Whatever the link says, only a [code] that this phone asked for opens a
/// session: someone else's link signs nobody in.
@TypedGoRoute<AuthConfirmRoute>(path: '/auth/confirm')
class AuthConfirmRoute extends GoRouteData with $AuthConfirmRoute {
  const new({this.code});

  /// What the server gives for the session, once it has checked the link.
  final String? code;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _LinkPage(
    state,
    child: AuthLinkPage(
      key: ValueKey(code),
      link: AuthLink.confirm,
      code: code,
    ),
  );
}

/// The App Link of the mail that confirms an address (dev flavor).
@TypedGoRoute<DevAuthConfirmRoute>(path: '/dev/auth/confirm')
class DevAuthConfirmRoute extends GoRouteData with $DevAuthConfirmRoute {
  const new({this.code});

  /// What the server gives for the session, once it has checked the link.
  final String? code;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _LinkPage(
    state,
    child: AuthLinkPage(
      key: ValueKey(code),
      link: AuthLink.confirm,
      code: code,
    ),
  );
}

/// The App Link of the mail that leads to a new password (prod flavor).
@TypedGoRoute<AuthResetRoute>(path: '/auth/reset')
class AuthResetRoute extends GoRouteData with $AuthResetRoute {
  const new({this.code});

  /// What the server gives for the session, once it has checked the link.
  final String? code;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _LinkPage(
    state,
    child: AuthLinkPage(key: ValueKey(code), link: AuthLink.reset, code: code),
  );
}

/// The App Link of the mail that leads to a new password (dev flavor).
@TypedGoRoute<DevAuthResetRoute>(path: '/dev/auth/reset')
class DevAuthResetRoute extends GoRouteData with $DevAuthResetRoute {
  const new({this.code});

  /// What the server gives for the session, once it has checked the link.
  final String? code;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) => _LinkPage(
    state,
    child: AuthLinkPage(key: ValueKey(code), link: AuthLink.reset, code: code),
  );
}
