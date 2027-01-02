# The app, from the inside

What to know before adding a screen: how the user moves, where the data comes
from, which building blocks exist, and how to test the whole app without a
phone or a server. The rules that apply everywhere are in `CLAUDE.md`.

## What the screens owe to the user

- One question per screen, and the answer at the top.
- Every figure opens what it is made of; every account opens its transactions.
- What waits for the user comes to them (*To do* on the first screen), with
  the button that settles it.
- The future shows like the past: due dates, end of the month.
- A way back rather than a question. `confirmAction` is for what cannot be
  undone.
- One visual language: the stroke of the ring is what is spent, its notch is
  today. Status colours always come with an icon or a word.

## Moving around

Four tabs (`AppShell`), and the routes of `lib/app/router/routes.dart`:

| To open | Use | Why |
| --- | --- | --- |
| a tab | `const XRoute().go(context)` | |
| a page of a tab | `openInTab(context, XRoute(...))` | Back returns to where the user was, whichever tab it was; the tabs stay |
| a page that covers the tabs | `XRoute(...).push(context)` | |
| a form | `openForm(context, XRoute(...))` | refuses, and tells why, without a connection |
| an account | `openAccount(context, id)` | works from every page |

- A route that needs the whole screen has `$parentNavigatorKey =
  rootNavigatorKey`, or stands at the top level.
- Never `push` a route of the tabs from a page that covers them: the tabs
  would exist twice and the app crashes. `go` there, or give it a second
  route above the tabs, as `openAccount` does. It also happens to two fingers
  that open two pages at once: the reason of `openInTab`, where the first one
  wins.
- Sheets go through `showSheet` (above the tabs, tells what failed inside the
  sheet). Its content must scroll, and leave room for the keyboard when it has
  a field. A sheet that starts something else closes first and returns a
  `PageAction`, that the page runs: its own context is gone.
- A sheet or a dialog goes away with the page it was opened on.
  `OrphanSheets` sees to it when another page was still leaving above: Flutter
  ties the sheet to that one, and would keep it for ever.
- The app draws behind the bars of the phone. A page that scrolls above the
  tabs ends its margin with `aboveNavigationBar(context)`, or its last button
  stays under those of the phone.
- App Links (`_LinkPage`) have no transition: they go to the tabs as soon as
  they are done. A link that opens the app before the sign-in is followed
  after it (`SignInRoute.from`).
- Another app can send any location to the app. What a route must not take
  from a stranger, as the address of the bank's page of `ConsentRoute`, goes
  in its `$extra`, which only the app can give; without it the route leads
  back to its tab.
- After an `await`, a page may be gone: a link replaces them all. What must
  happen anyway takes the router, the messenger or the `ProviderContainer`
  before the `await`; a controller takes the notifiers it needs, and checks
  `ref.mounted` before it tells how it went. What opens without a gesture asks
  `isInFront(context)` first: the user may be elsewhere by then.
- What closes once the server has answered uses `closePage(context)`, never the
  navigator: after an impatient Back, that one would close the page below, or
  end up on the first tab.
- `GoRouterState.of(context)` belongs in a `build`. For a page that is leaving
  its tab it never returns, and the app freezes.
- `KeyboardFocus` moves the focus of a keyboard: among what the page in front
  offers, and never out of sight. `LockGate` gives it to the lock, then back to
  what had it.

## Signing in

With Google, or with an address and a password (`EmailSignInPage`, whose steps
are one page). `hasPasswordProvider` tells the second kind apart: only it has
"Change password" in the settings.

- Each mail carries a link and a code of digits (`{{ .Token }}` in the
  templates of the project, `docs/TODO.md`). The link only works on the phone
  that asked for it; the code is typed in `MailCodePage`, where the app waits
  for the mail, and works wherever the mail is read: only who reads the
  mailbox knows it. The server takes one or the other, once, and only those of
  the last mail. "Send again" there always asks for the mail of a new
  password: its code works whether the address is confirmed or not, so also
  after the first link was opened on a computer.
- The mails that confirm an address or replace a password lead to a page of
  `hosting/public/auth/` (`dev/auth/` for the dev flavor), an App Link that
  opens `AuthLinkPage`. These addresses are in the redirect URLs of the
  project, or Supabase leads elsewhere. On another device the page says what to
  do.
- **PKCE only.** The link carries a `code` that is worth nothing without the
  proof kept by the phone that asked for it: a link sent by someone else cannot
  sign the reader in to the account of that someone. Do not accept a token from
  a link (`access_token`, `token_hash`), and leave `detectSessionInUri` off:
  Supabase would try the `code` of a bank return too.
- A link never replaces a session, nor does a code: signed in, `OpenAuthLink`
  and `OpenMailCode` refuse without trying. Only the page whose link or code
  has just opened the session offers a new password without the current one
  (`NewPasswordForm`).
- Only the last mail works: each one replaces the proof kept by the phone, and
  signing out forgets it.
- Passwords and codes only go through: never in a log, a provider that stays,
  the cache or a crash report.
- The app never says whether an address has an account: creating one twice or
  asking for a new password looks the same either way. The server is not that
  discreet: a second mail asked for within its minimum interval is refused
  (429) only when the address has an account that gets mails. Do not promise
  more.
- **A password only counts once the address is proven.** Supabase keeps the
  first one given to an address that is not confirmed yet, whoever gave it. So
  the trigger `on_auth_user_confirmed` forgets it when the address is
  confirmed (link of a mail, or Google), and the app does not ask for one to
  create an account: it sends a random one that nobody sees, and
  `AuthLinkPage` asks for the real one once the link has opened the session.
  Deploy that migration before a version of the app that creates accounts.
- **An address does not change.** The app does not offer it, and the trigger
  `on_auth_user_email_change` refuses it: an account could otherwise ask for
  the address of someone else, and keep its password and its sessions once
  they open the mail.
- Whoever leaves before choosing one, or confirms on another device, has an
  account without a password: "Forgot password?" gives it one, and the texts
  say so. The app cannot tell such an account from another:
  `hasPasswordProvider` is true, and "Change password" explains to sign out
  and ask for a link. The same goes for a user created in the dashboard with a
  password: it is forgotten.
- A mail that the server cannot send is a `MailNotSentFailure`. While the
  project has no SMTP of its own, that is every address outside its team.
- A link is only called dead when the server refused it: without a network, or
  when the server is busy or down, the page offers to try again.
- `PasswordRule` and `minimum_password_length` (`supabase/config.jsonc`, and
  the dashboard of the remote project) say the same length.

## Where the data comes from

- Screens read drift, never an answer of the network. `AppSync` brings
  everything at once: when the app opens, comes back after five minutes, finds
  the network again, or when `LiveChanges` (Supabase Realtime) tells that a
  shared space or the inbox changed. Pull-to-refresh on the accounts and the
  transactions also asks the banks (`syncBanks`).
- A repository refreshes what a change touches. `TotalsRefresher` then asks
  the server for the totals of the space shown (`soon()`), and at each sync
  for those of the others.
- What the server refuses holds back nothing else: each part of a sync goes to
  the cache on its own, and a strip tells that one of them failed.
- The app may be newer than its server. What asks for a table that came later
  answers « nothing » to the code `PGRST205`, and what depends on it does not
  show. Never ask with `maybeSingle()`: it replaces that code by `404`.
- An empty cache is not an empty account: before saying that there is none, ask
  `accountsKnownProvider`.
- `WaitingForSync` shows until the first figures are there: only for what is
  sure to come, or it would wait for ever. `EditedItem` keeps what a form edits
  while a sync goes on. `ClosesWhenGone` leaves the page of something that no
  longer exists.
- Controllers expose where an action stands. `ActionProgress` shows a line at
  the top of the screen when it takes more than a moment, and `ActionFailures`
  tells that it failed, unless a sheet is open and tells it itself: a page
  handles neither. Add a new controller to the list of
  `lib/app/shell/action_failures.dart`.
- A change never waits for a full sync: the controller fetches what its page
  shows, in one round of requests, answers, and lets `AppSync.refresh` bring
  the rest behind (`unawaited`). A full sync is three rounds, and waits for
  the one that is going on.
- What Zeni expects in the coming weeks is either a yearly expense of the
  user, or a payment that `recurring_series` guessed: one a month for three
  months, about a month apart, for close amounts. The bank announces neither,
  and sends no code for the kind of an operation: only the first word of its
  label tells a direct debit or a transfer (`paymentMeansOf`). `UpcomingTile`
  then says "monthly direct debit" or "monthly transfer", and "guessed by
  Zeni" for the rest, card payments. Any of them can be dismissed
  (`ignore_recurring_series`, for the whole space, with Undo), and waits in
  "Dismissed payments" (`DismissedSeriesTile`, fed by the `ignored_series`
  table) at the end of "Coming up" and of the page of the yearly expenses,
  where "Put back" expects it again.
- "Coming up" (`UpcomingSection`) tells who says so, in two groups:
  "Announced by your bank", the pending operations (`isPending`, the only
  ones to come that a bank sends, their amount known), then "Expected by
  Zeni", the recurring payments and the yearly expenses. The pending ones
  also stay in the list of the operations.
- Categories: `categoryIcons` lists the icons, and `categoryIconLabel` (one
  message, a branch per icon) tells what each shows, for screen readers and
  for the search of `_IconSheet`; a new icon goes in both. The animals
  (`animal_*`) come from the Material Design Icons of the community
  (`material_design_icons_flutter`), as constants of our own so that the build
  keeps only their glyphs; `loadPhoneFonts` loads that font for the images.
  The colors of the
  groups come from the server (`private.default_categories.color`), and
  `update_category` carries a new color to the subcategories that had the old
  one. Beside the colors in sight, `_ColorSheet` gives any color, by three
  sliders or by its code. `createCategory` (the form) returns the id of what it creates: the
  picker (`showCategories`) offers it first, and closes on it.
  `move_category` changes the place of a category; the form calls it before
  `update_category` when the place changed.
- In a group, what waits for the agreement of the members shows where the
  user looks for it: `WaitingRequests` on the page it will change, a line of
  "To do" for what waits for the others (`requestsForOthersProvider`).
- Totals are computed by Postgres. The exceptions are series that only show
  (month of the ring, curve of a balance, bars of the last months): the domain
  computes them from the transactions, anchored on the figures of the server.
  They follow the rules of the server (`SpendingRules`).

### Several currencies

The server converts nothing but the net worth (migration `20270101100000_currencies.sql`,
`docs/SPECS.md`, "Several currencies").

- `spaces.main_currency` (ISO 4217) comes with the space, and
  `spaces.main_currency_chosen` tells whether a member chose it. While nobody
  did, and while the space has no budget, goal of the month, provision or
  contribution plan (`private.planned_currency` is `null`), triggers on
  `accounts` keep it on the currency of most current accounts of the space (a
  tie keeps the present one). The migration itself reads the same function: a
  space that had planned something took the currency of its plans, the others
  that of their accounts. `private.space_currency` reads it: budgets, the goal
  of the month, provisions, `contribution_need` and the `month_ended` push
  follow.
- `set_space_currency(p_space_id, p_currency)` chooses it; `null` gives the
  choice back to the accounts. A personal space changes at once. A shared
  space gets a request of kind `main_currency`, payload
  `{"currency": "CHF", "chosen": true}`, `previous` in the same shape.
  Undoing it gives back both exactly, whatever the accounts became since.
- A change of `main_currency` gives its currency to the budgets, the goal of
  the month and the provisions of the space, amounts untouched. The
  contributions follow from the next budget month, with a new version of the
  plan: the months until this one keep the currency they were asked in, or
  what was paid would become missing. A project keeps its currency for good,
  even edited (`update_project`), unless it starts following an account.
- `budget_progress` did not change: it counts the expenses in the currency of
  the budgets. `uncounted_spending(p_space_id, p_month)` returns
  `(currency, spent_cents)` for the expenses of the budget month in every
  other currency, attached to a provision or not; no row when there is none.
- A contribution plan is written in the main currency of the day it is
  applied, not in the one its request was made in. Only a transfer in the
  currency of the plan of a month pays a part of it: `contribution_transfers`
  gives the others the status `uncounted`, with their sender and their own
  month, and `contribution_months` has a row for whoever sent nothing else.
- `match_transfers` and `match_provisions` only pair within one currency. No
  function pairs two transactions by hand: a member gives the "Internal transfer"
  category to each side. `link_provision` stays open to every currency.
- `notify_large_expenses` only compares an expense in the main currency of the
  space of its account with the ceiling.
- A server that does not have the migration yet has no `main_currency` column
  (a `select` that names it fails with `42703`), no `uncounted_spending` and
  no `set_space_currency` (`PGRST202`).

In the app, one rule: the main currency first, the others after it by code
(`mainFirst`, `lib/core/money/currencies.dart`), and never a sum of two.

- `Space.mainCurrency` is what the server gave, euros while an older server
  gives nothing (`Space.givenCurrency` is then `null`, and nothing offers to
  change it). A widget reads `mainCurrencyProvider`, the one of the space
  shown. `SpacesRemoteDataSource` asks again without the two columns after a
  `42703`.
- What takes one figure takes the one of the main currency: `mainHeader` (the
  ring of the home screen, the timeline, the widget), `MoneyFlow.of` and the
  bars of `MonthFlow`, `LargeExpenses` and its choices of a ceiling, and the
  forms of a budget, a goal, a provision. When nothing is in the main
  currency, `mainHeader` and `MoneyFlow` take the first currency there is
  rather than nothing; the ring then has no budget, as the budgets are in the
  main one.
- What can tell several does: `NetWorth` and its card give one total per
  currency (`currencies`, `total`, `line`), `MoneyFlow.each` one flow per
  currency (the period, the months and the days of the list of transactions),
  what is expected one total per currency, "Where does this amount come
  from?" one block per currency, the Budget tab one line of figures per
  currency (`BudgetOverview.currencies`, `summaryIn`).
- What is left out is said beside the figure: under the bars of the
  transactions, the currency of the bars and what moved in the others
  (`MonthFlow.leftOut`); under a member, what they paid in another currency
  than their part (`TransferOrigin.uncounted`), and on that transfer that it
  is not counted; above the past payments a yearly expense may start from,
  that only those in its currency are offered.
- The only conversion is the total under the net worth (`NetWorth.converted`,
  `ConvertedWorthSection`), off until the user asks for it. The server does it
  (`v_converted_net_worth`), with the rates that the Edge Function
  `exchange-rates` reads from the European Central Bank at 05:30 and 15:30 UTC
  (job `exchange-rates-daily`, same Vault secrets as the bank sync). No row,
  so no switch, when there is nothing to convert, no rate, or an older server.
- An amount in a search is looked for in the currency typed with it
  (`> 50 €`, `100 CHF`), and in every currency when there is none: its chip
  then shows the number alone (`AmountPart.currency`).
- "Not counted in the budgets" under the figures of the Budget tab, and under the
  detail of the ring, is `uncounted_spending`, kept in `UncountedSpendingTable`
  with the rest of the month (`BudgetOverview.uncounted`), so it is there
  offline and `TotalsRefresher` brings it again. An older server gives no row.
- The months side by side and how a month went tell one currency at a time:
  `figuresCurrencyProvider` (`figures_currency.dart`), the main one until
  `CurrencySwitch` chooses another. The switch only shows with two currencies
  or more, on the months page and above the recap of a month that is over; the
  limits of a recap are only those written in its currency. A month without
  figures in the currency chosen is told in the first it has
  (`shownMonthCurrencyProvider`). The page of a category follows the switch;
  that of a budget stays in the main currency.
- The income a member declares has no currency on the server: it stays in
  euros, and only what comes in regularly in euros is suggested for it.
- `MainCurrencyTile` (settings for the personal space, the page of a group)
  tells "Automatic: EUR" or the chosen code, and changes it: a choice among
  `offeredCurrencies`, a warning that the amounts are kept as they are, then
  `set_space_currency`. A group tells that the others must agree
  (`SpaceRequestKind.mainCurrency`).
- An account kept by hand chooses its currency when it is created, the main
  one first. As the accounts may change the main currency of a space, a change
  of an account reads the spaces again.
- Tests: `DemoHousehold.addSwissAccount()` gives Camille an account in
  francs with a year of transactions, and `addSwissContribution()` a transfer
  in francs to the group; the usual household stays in euros.
  `FakeSupabase.missing` takes `FakeSupabase.mainCurrency`,
  `set_space_currency` and `uncounted_spending` for an older server
  (`test/journeys/currencies_test.dart`).

### A month that is over

The budgets page tells how it went; `month_ended` and the tile of the home page
only lead there (`showBudgetMonth`).

- Its totals and its limits are those of the server. What a category usually
  costs and what changed only show and decide nothing: `MonthRecap` compares
  the month with up to three whole ones before it. A category of
  `MonthChanges` and the page it opens read the same `MonthRecap`, so they
  always agree; `SpendingMonth.usual`, that suggests a limit, counts
  differently.
- `CategorySpendingRoute` is the page of any category, with or without a
  limit; `BudgetRoute(categoryId:)` starts its limit, and
  `QuickSortRoute(month:)` sorts what is left of one month.
- `MonthSeen` remembers, on the phone, that the story has been on the screen.
  The tabs behind the one shown are built too: `TickerMode` tells them apart.
- `AlertSettings.unsupported` holds what the server does not know yet: its
  alert does not show in the settings, and counts as wanted.

### The months side by side

`MonthsPage` tells what a month costs and whether it goes up; `MonthsTile`,
at the end of the summary of the budgets, says it on one line and leads there.

- The figures of each month are those of the server: `month_summaries` gives
  two years of them in one call, which `TotalsRefresher.now()` puts in the
  table of `month_summary`. A server that does not have it yet is asked month
  by month (`PGRST202`).
- `MonthsStory` makes the averages, and what the categories did from the
  transactions, as `MonthRecap` does. Only whole months count: over, and not
  before the one the accounts in use are known from. `wholeFrom` is that rule,
  for both: a month and the page always agree. Under three such months the
  page has nothing to tell, and the line of the budgets does not show.
- The last three whole months are compared with the same ones a year earlier,
  or with the three before while a year is not known (`TrendBase`).
- A bar opens its month in the budgets (`showBudgetMonth`), a category its
  page (`CategorySpendingRoute`).

### The spending by category

`MonthSharesPage` cuts the month shown in the budgets by main category: a
ring (`ShareRing`) in the colors of the categories, then each of them with
its amount and its part. `MonthSharesTile`, in the summary of the budgets,
names the heaviest one and leads there.

- `MonthShares` adds up the transactions of the month by the rules of
  `spentByCategoryProvider`, as `MonthRecap` does: it shows and decides
  nothing. A subcategory counts for its main one; a category that got back
  more than it spent weighs nothing; what is not sorted yet is a part too.
- It is about the space shown, personal or shared, in the currency of the
  month (`shownMonthCurrencyProvider`), and follows `BudgetMonthNavigator`.
- A category opens its page (`CategorySpendingRoute`).

### What the members of a group pay each month

`features/contributions/` tells who pays what into the joint account.
Postgres knows everything: what the group needs each month
(`contribution_need`), who sent each transfer and which month it pays
(`contribution_transfers`), who has paid and who is late
(`contribution_months`). The app only divides an amount between the members, to
show the parts while they are chosen: `splitNeed` follows the rounding of
`private.contribution_shares`, and `split_need_test.dart` has the examples of
`contributions.test.sql`.

- An income belongs to its owner: `UserProfile.income` always shows, while
  `SpaceMember.income` is `null` unless its owner shows it. Parts by income
  tell the incomes, so they need every member to show theirs.
- A part is only late on an account that is known since: read at the bank, or
  for one kept by hand up to its last transaction.
- A transfer that several members may have sent has no sender until someone
  tells it, on the page of the contributions or in its details. The next ones
  that look like it follow. `ContributionRow` shows in the details of every
  income of a joint account, with or without a plan: what the server did not
  recognize (`private.match_contributions`: what a member said of the same
  signature, the whole name of one member in the label, the same amount
  leaving a personal account the group sees, the only member who still owes
  that amount) is told there. When only an account the group does not see in full
  explains the transfer, its owner alone is asked.
- The same goes for the debts of a group: `settle_plan_payments` tells the user
  which of their own transfers may have paid one, the page of the balance shows
  its date under the debt, and they settle it by hand.

### Files

`features/files/` brings the CSV file of a bank into an account, and writes
what Zeni knows in CSV files.

- **Reading**: nothing in such a file tells how it is made, and no two banks
  agree. `FindLayout` finds the columns from their names and from what they
  hold, `ReadStatement` reads the operations. What they cannot tell, the page
  asks (`StatementLayout.missing`). When the file of a bank is not understood,
  first add one like it to `test/support/bank_files.dart`: every sample goes
  through all the tests.
- **No guess in silence**: a wrong amount is worse than a missing line. A row
  with a cell too many, a balance or a total is left out and told with its
  reason (`SkipReason`), and a balance that does not follow the operations is
  not offered. What the bank takes counts when the balances prove that it is
  paid on top of the amount.
- **Archives**: some banks give a ZIP file with the CSV file inside.
  `Documents.kt` reads the first one it holds, and Dart never knows. What
  comes before it is inflated to reach it: past 20 MB or a thousand files, the
  archive is too big. The export of everything is such an archive, and
  `Documents.save` keeps the order of its files so that the operations come
  first.
- **Damaged files**: any app may send anything, up to 5 MB. `readCells` cuts
  what is far longer than a statement, and no regular expression may go back
  over a long text: it would freeze the page for minutes.
- **Nothing twice**: Postgres compares the file with the account
  (`preview_import`): the same amount, four days apart at most, the most alike
  label first. A line only matches one transaction, so two coffees at the same
  price stay two. The app sends the decision of the user for each line, and
  `import_lines` compares again, as the bank may have come in between.
- **From another app**: a file that the browser or the file manager opens with
  Zeni, or shares with it, comes to `AppShell` through `Documents.opened()`.
  `WhichAccountPage` asks which account it is for, and `MatchAccounts` puts the
  one that already has the most of its operations first: it follows the rule of
  the server, in the cache, and decides nothing. The import opens above the
  question, so that Back asks again.
- **Lost answers**: the page chooses the id of the import, a new one for each
  comparison with the account. Asking twice for the same one adds nothing, and
  answers the same whatever the lines say: after an attempt that failed, the
  page compares again before anything else is sent. What the server took then
  shows as already known.
- **Balance**: `ImportDraft` shows the one the account will have. The server
  moves it only by what is later than `counted_until`, the last day that the
  balance already counts. That balance dates from the last day of the file
  (`balance_at`), never from the day of the import: the contributions read
  there the day an account linked to a bank is known up to. A line later than
  a week from now is refused, here and in the app.
- **The bank after a file**: a sync starts some days before the last
  transaction that the bank itself gave (`lastBookedAt`), whatever a file
  brought since: what the file did not have is fetched, and the bank takes
  over its lines.
- **Undo**: only the last import of an account, whose balance comes back
  unless something else changed it since. Once the bank gives an imported
  transaction, it is no longer part of the import.
- **Writing**: `ExportBook` makes the tables, from the cache only: it works
  offline. A split transaction has a row for each part, so that every category
  adds up. `ReadStatement` knows these columns in both languages: Zeni reads
  back what it writes, and `export_test.dart` checks it.
- A label may start with `=`: `asTextCell` keeps a spreadsheet from running
  it, and `fromTextCell` takes the protection off.

### The cache

`CacheFile` encrypts it (SQLite3 Multiple Ciphers) with a key kept by the
Keystore. It belongs to one user, and disappears when they sign out.

It is only a cache: there are no migrations. When a table changes, add 1 to
`AppDatabase.version` and put the new fingerprint, given by the failing test,
in `test/core/database/app_database_test.dart`. The next launch starts a new
file.

`LocalFlags` keeps the yes or no answers that belong to the phone, not to the
account.

### Without a connection

The app shows what it knows, with its date (`SyncNotice`, below every page),
and changes nothing but the few kinds the phone keeps for later. What starts a
change calls `ReadOnly.refuses(context)` first, as `openForm` and `askText`
do: the user learns it before the effort. Buttons keep their look. A change
of a kind the phone keeps says so, `ReadOnly.refuses(context, keeps: 'sort')`
or `openForm(context, route, keeps: 'balance')`, and goes on when the server
listed that kind; the explanation then names what still works. In the development app, the strip adds what the server or the code said when a sync failed for another reason than the network, for the testers to report it.

#### What the phone keeps

`lib/features/late_changes/` (`### Offline` of the specification).

- **A kind the server takes late never waits for an answer.** A controller
  asks `LateChanges.make(change, attempt:)`. For a kind the server listed
  (`offlineKindsProvider`, remembered in `LocalFlags` for a launch without a
  connection), the change is *kept* and shown at once, online too: the sync
  that `make` starts sends it and brings what the server made of it
  (`Made.leaving`: nothing is told, the clock shows for a moment). What the
  server does not take comes back as a card, as after a time offline. Offline
  it waits for the network (`Made.kept`, told with Undo). For another kind,
  or a server that lists none, `attempt` is the call the app always made: it
  is waited for, what the server refuses is told at once, and the change is
  only kept when no answer came (marked `left`, nothing takes it back).
- **The categories are written in the cache as soon as the server took
  them** (`DriftTransactionsRepository._write` with `apply`): creating,
  changing, moving, hiding, ordering and deleting one do not wait for the
  refresh, which runs behind and brings what only the server knows.
- **The cache stays what the server said.** The changes that wait are laid
  over it when it is read (`domain/usecases/lay_over.dart`, in the
  repositories of the transactions, the accounts, the shared expenses and the
  alerts), so the row moves at once and nothing has to be put back when a
  change is taken back or refused. What leaves the app reads the cache alone:
  `savedTransactionsRepositoryProvider`, `savedAccountsRepositoryProvider` and
  `savedSharedExpensesRepositoryProvider` for the files and the widget.
- **No figure is guessed.** The totals come from the server, and the series
  drawn beside them read `savedTransactionsProvider` and
  `savedTransactionPartsProvider`. `FiguresWithout` says under them that they
  lack the latest changes, for the spaces these touch. The balance of a group
  and its plan are such figures; an expense shared with the split of its group
  shows no parts until the server has worked them out.
- **What the user sees**: `WaitingMark` (the clock beside a transaction or an
  account), `tellKept` (the message, with Undo while the change never left),
  the count in the strip and its sheet (`waiting_sheet.dart`).
- **`target` and `about`.** Two changes of one `target` replace each other;
  `about` is what the user sees them on, and changes about one thing are sent
  in their order. Sharing a transaction has a target of its own and is about
  the transaction, as sorting it is. A repayment `adds` something: it is never
  merged with another, nor made pointless by one.
- **Two changes of one target are one** while the first never left
  (`merge_change.dart`): seen first, chosen last, and nothing when the user
  comes back to what was seen. After it left, the second follows, made on what
  the first leaves. So it does when another change about the same thing came
  between the two.
- **Sending** has one door, `AppSync._run`: `LateChanges.send()` before the
  fetch, `settle()` after a fetch that brought everything (a change the server
  took stays above the cache until then). In order, one at a time
  (`send_waiting_changes.dart`): no network stops everything; a failure of the
  server holds the changes about the same thing only, and after three the
  change comes back. A change that waits for the network leaves the sync without a
  connection, whatever the fetch did.
- **Once a change may have reached the server**, what it holds no longer
  moves: a later choice follows it, an undo is refused
  (`replaceUnsent`, `removeUnsent`), and the answer only writes its state
  (`mark`). A change the server takes online settles everything that waited
  for the same target.
- **What comes back** is a card at the top of "To do" (`returned_cards.dart`),
  which stays until the user answers: put mine back (the change again, with
  nothing seen), keep theirs, sort again, try again. A sharing or a repayment
  put back goes through the kept changes even online: the functions of the
  server that take it once are its guard against a second one.
- **The file** (`WaitingFile`, `WaitingDatabase`) is not the cache: nothing
  else knows what it holds. It has its own key, bound to the user, and
  **migrations** (`drift_schemas/waiting/`): never throw it away for a new
  version. It only exists while something waits. Beside it, a file names its
  owner: the file of someone else is deleted unread, and nobody else is told
  of a loss. One whose key is gone, or no longer opens it, is lost work, and
  a card tells its owner. A Keystore that fails to answer is not a missing
  key: the file is left alone, nothing is kept during that launch, and the
  next one tries again. It
  stays when the server closes the session, and goes when the user signs out
  or deletes the account, after a question that tells how many changes go
  with it.
- **A new kind**: its function on the server and its name in
  `offline_kinds()`, a `Change` (with its JSON, read back or `LostChanges`),
  its lay-over, its call in `SupabaseChangeSender`, its line in the sheet and
  its cards, the same function in `fake_late_changes.dart`.

#### What the server takes late

A few changes may be kept on the phone and sent when the network is back
(`### Offline` of the specification). The server side is
`20261230100000_offline_changes.sql` and
`20270102100000_offline_shared_expenses.sql`; the app must do without either on
a server that does not have it yet.

- **`offline_kinds()`** returns the kinds the server takes late, today
  `{sort, split, balance, read, share, settle}`. An app that does not know a
  kind ignores it. A server without the migration answers
  `PGRST202`: the app then keeps nothing, as before. A kind is offered only
  when listed, and a change kept is never sent through the functions used
  online.
- **One function per kind**, each with the id the phone made for the change
  (`p_operation_id`) and the user who made it (`p_made_by`):
  `sort_transaction_once`, `split_transaction_once`,
  `set_manual_balance_once`, `share_expense_once`, `record_settlement_once`.
  `read` is `mark_notifications_read(p_until)`, which is already safe late or
  twice.
- **They answer a word** and raise nothing for what the user must be told:
  `applied`; `kept` (a choice made by hand elsewhere stays);
  `gone_transaction` (missing, replaced by the bank, moved, hidden: the same
  word, so that nothing leaks); `gone_category`; `gone_account`;
  `gone_space` (the group is gone, hidden, or the caller left it);
  `gone_member` (someone the shares or the repayment name left); `refused`
  (fully shared meanwhile, parts that no longer add up, account now linked to
  a bank, another currency, a group that shares no expense any more);
  `not_yours` (`p_made_by` is not the caller: nothing done, nothing stored).
  Any error is a defect or a call that never ran: nothing is stored, the same
  id can be sent again.
- **Once.** `applied_changes` keeps the word given to each
  `(user, operation id)`, in the transaction of the effect. The same id again
  answers the stored word and writes nothing, whatever the row became since.
  Nobody reads the table but these functions (RLS, no policy, no grant), and
  it is never purged. An id used for another kind raises `22023`.
- **Values, never clocks.** `p_seen` is what the phone showed when the user
  chose: `[{category_id, amount_cents}]` (the parts of the transaction in the
  space of its account; `amount_cents` may be left out to compare categories
  alone), `p_seen_cents` for a balance. When the row no longer matches
  `p_seen` *and* holds a part chosen by hand, the answer is `kept`; what a
  rule or the bank sorted gives way. `null` forces the change: that is the
  "put mine back" button. A value already there (by hand) is `applied`
  without a write, so a lost answer does not count a rule twice.
- **Sharing is one state.** `share_expense_once` takes how the expense is to be
  shared, `{space_id, amount_cents, currency, shares}`, `{}` for not at all,
  and `p_seen` the same way: sharing, stopping and dividing again are one kind,
  so that only the last one is sent. Without `shares`, the split of the group
  applies. Left out of `p_seen`, they are not compared.
- **A repayment adds something**, so its id is not enough: the other member may
  have noted the same payment, or `private.match_settlements` recognised it
  from a transfer. `p_seen` lists the repayments from the one to the other the
  phone showed. Another one the server has, in that currency, is taken for the
  same payment: `applied` when the caller noted it with the same amount (an
  answer that was lost), `kept` otherwise, and the user decides. "Record it
  too" sends the repayments the phone shows by then: a third one is noticed
  again. The row of the space is locked meanwhile, so that two phones take
  turns.
- **A transaction to sort is not empty**: it holds one `auto` part in the
  `uncategorized` category. Send it as seen, or `[]`: both lose to a choice
  made by hand and win over anything else.
- **Every rule of the online path holds**: the functions call
  `set_transaction_category` (the rule is learnt, `p_apply_to_past` as online)
  and `split_transaction`. Only the balance has its own write, because
  `update_manual_account` would also rewrite the name and the kind with what
  the phone remembers: the balance alone changes, dated `p_seen_at` (the
  moment the user noted it, never later than now, always after the balance it
  replaces, so that undoing an import leaves it alone).
- **Tests**: `supabase/tests/database/offline_changes.test.sql` and
  `offline_shared_expenses.test.sql`, a scenario per word and per kind. A new
  kind needs its function, its name in `offline_kinds()` and its value in the
  check of `applied_changes.kind`.

## What the phone offers

Every feature of Android is behind a small class of `lib/core/platform/`,
given by a provider: `ExternalLinks`, `DeviceAuth`, `Network`,
`Pushes`, `CrashReports`, `HomeWidget`, `Documents`, `appVersion`. A plugin called from a
screen works on a phone, and breaks the tests of the whole app.

- **Lock**: `LockGate` hides the pages, that go on behind it. Nothing moves
  there, though: a page that leaves does so once the app is open. `DeviceAuth`
  must only ask while the app is in front, or the answer never comes. The
  activity has to stay a `FlutterFragmentActivity` with an AppCompat theme.
  - The lock is on unless its owner turned it off (`AppLock.offFlag`): a
    phone that never chose locks. One without a screen lock cannot, and the
    lock turns itself off there.
  - The pages are hidden as soon as the app leaves the screen (`away`), and
    the owner is asked each time it shows again, however short it was away,
    before it has the focus: nothing of them is drawn first, nor beside
    another app in a split screen. The question itself only covers the app,
    and does not count as leaving.
  - What it does not hold against: the lock is a choice kept on the phone, so
    clearing the storage of the app in the settings of Android, or installing
    it again, removes it with the session, and Google then signs the account
    of the phone in again with one tap. Android offers nothing that survives
    both. Closing it means asking `DeviceAuth` before every sign-in, or
    keeping the choice with the account on the server: a product decision,
    not taken.
- **Clipboard**: a link that opens something to who holds it (an invitation)
  is copied with `ExternalLinks.copySecret`, that marks it as sensitive:
  Android keeps it out of the preview of what was copied. Never
  `Clipboard.setData` for those. Other apps in front can still read it, like
  everything on the clipboard.
- **Launch**: `LockGate` keeps the launch image until it is known whether the
  app is locked: no empty page in between.
- **Bars**: `PhoneBars` around the app keeps their icons readable, and
  `values/styles.xml` does before Flutter starts. A page has nothing to do; a
  bar of the app at the bottom of the screen tells its colour
  (`behindButtons`).
- **Recent apps**: prod hides the screens everywhere (`FLAG_SECURE`); dev only
  in the recent apps, and from Android 13 on, so that testers can send
  screenshots (`values/bools.xml`).
- **Notifications**: see [notifications.md](notifications.md).
- **Files**: `Documents` opens the file picker of Android, that needs no
  permission: the app only sees the file that the user picks, and only writes
  where they say. Leaving for it locks the app: the file is read once it is
  open again.
  `OpenFileActivity` receives the files of other apps, and hands them over to
  the one Zeni that runs: it would otherwise open a second one in the task of
  the other app. Its intent carries a word that only this run of Zeni knows:
  any app can send the same action to `MainActivity`, which then ignores it.
  Each file is read on a thread of its own: an app that never answers holds
  back no other file. A CSV file has no type of its own on Android, hence the
  list of the manifest.
- **Crash reports**: see [below](#crash-reports).
- **Widget**: see [below](#the-widget).

## Crash reports

What goes wrong on a phone is read in the Firebase console, *Crashlytics*, for
the 90 days Google keeps it. `CrashReports.kt` talks to Crashlytics, and
`lib/core/platform/crash_reports.dart` to `CrashReports.kt`.

- **What is told**: what nothing catches, in Dart or in Kotlin, and what stops
  answering. A mistake in the code (an `Error`) that something catches is told
  too: `guardRemote` and `MistakeObserver` do so with `reportMistake`, which
  also makes the journeys fail. Of a native library that crashes, only the fact
  and the signal.
- **What a report holds**: the type of the error, its place in the code, and the
  state of the phone. **Never the text of the error**, which may quote a label
  or an amount: `CrashReports.record` leaves it out in Dart, `ReportedError` in
  Kotlin. No name, no address, no key taken from the data, no log, and no copy
  of the memory (`refuseMemoryCopies`, and no `firebase-crashlytics-ndk`).
  `ZeniApplication` sees to it before anything else runs, whatever starts the
  app: a screen or a notification.
- **Who decides**: the user. Nothing leaves the phone before that, and Firebase
  knows nothing of it. The question comes on the first screen the day there is
  a report to send, once; the settings change the answer at any time.
- **Without `google-services.json`**, there is no Gradle plugin of Crashlytics
  either: `values/crashlytics.xml` lets the app start without the number it
  gives to each build, `raw/keep.xml` keeps that value in a release app (CI
  checks it: without it the app stops at launch), and `proguard-rules.pro` keeps
  the names and the lines, so that a report reads as the code does.
- **prod** has no Firebase app yet: nothing is asked there, and the settings do
  not offer it. It needs the same `values/firebase.xml` as dev.

To try it on a phone: `adb shell setprop log.tag.FirebaseCrashlytics DEBUG`,
then `adb shell am crash io.github.quentinemusee.zeni.dev`, start the app again
and answer *Send*.

## The widget

On the home screen of the phone: what is available, and the budgets to watch,
for the space chosen on each widget. Kotlin draws it (`zeni/widget/`), Dart
writes what it says (`lib/features/home_widget/`).

- **What it shows**: one text, written by `HomeWidgetReader` and read by
  `WidgetContent.kt`. Either a sentence, or a page for each day until the end of
  the month (`readWidgetMonths`): the amount a day stays right on a phone that
  is offline, and the label tells which day the figures are from. A test keeps
  both sides together: after a change, `flutter test --update-goldens
  test/contract`, then the Kotlin tests.
- **What it hides**: whatever the app hides. Hidden amounts are hidden there
  too. When the app locks, the widget says so and nothing else, unless its user
  agreed to show the amounts (`WidgetAmounts`): the first screen asks once, the
  settings change the answer, and touching a widget that hides them asks again
  (`AppShell._offerWidgetAmounts`, once the lock is answered): it is the only
  thing that widget can do. Kotlin only ever knows the last text, and keeps
  it encrypted (`WidgetStore`): what the app no longer shows is gone from the
  phone. From Android 16 on, `xml-v36/` keeps the widget off the lock screen.
- **When it changes**: while the app runs, as soon as a figure, the lock or a
  choice does (`HomeWidgetUpdates`). While it is closed, every few hours:
  `WidgetRefresh` starts Dart without a screen (`refreshHomeWidget` of
  `main.dart`), which fetches what the widget needs and nothing else. Its cache
  stays in memory, and it leaves as soon as the app opens: the encrypted file
  and the session have one owner. Turning the page at midnight takes no Dart.
- **Where it leads**: to its space, or to the budget that is touched.
- **How it looks**: `WidgetPicturesTest` compares every size, light and dark,
  with `src/test/pictures/`, and draws what the list of widgets shows before
  Android 12. Its comment tells how to take them again.
- The name of the class `HomeWidgetProvider` must never change: the launcher
  would drop the widgets already there.

## Building blocks

| For | Use |
| --- | --- |
| a list line that ends with a button or an amount | `ActionTile`: it stacks when the letters are large |
| the title of a section, an empty page | `SectionHeader`, `EmptyState` |
| a text, a number, one choice among a few | `askText`, `chooseOne` |
| the end of a form | `SaveButton`: it tells that it is saving, and sends it once |
| a button that sends at once | an action that does nothing while `state.isLoading`: the second of two quick taps comes before the button turns grey |
| a category to choose, search or create | `pickCategory`, `showCategories` |
| the icon of a category | `CategoryAvatar`: `visibleOn` makes it show in any colour |
| an amount | `context.money`; `context.shortMoney` in a summary (to the cent, without `.00`); `context.roundMoney` only for an estimate that says so (`≈`, an average). The user can hide them |
| a page that fetches | `RefreshPlaceholders` around what scrolls: a block stands for each text meanwhile (`LoadingPlaceholders`), but those of a `KeepWhileLoading`; `PlaceholderBlock` where there is no text yet |
| a budget | `BudgetTile`, `BudgetHero`, `BudgetPace` |
| charts | `BalanceCurve`, `MonthBars`, `MonthRing`, `ShareRing` |
| a gradient | `fillWithGradient`: some phones without Vulkan leave any other one out |
| status colours | `context.zeniColors`, never on a tint of their own above 10 % |

- A keyboard must reach whatever a finger taps, and tell it to a screen
  reader: an `InkWell` rather than a `GestureDetector`, and `ExcludeSemantics`
  around its content rather than `excludeSemantics` above it.
- In `ThemeData`, the styles given to the themes of the components must come
  from `base.typography.englishLike.merge(base.textTheme)`: those of
  `base.textTheme` alone have no size.
- French punctuation keeps a non-breaking space before `: ; ? ! % »` and after
  `«`, and every number of a text has a `format`, which keeps its thousands
  apart; a test checks both.
- The mark of the app is the path of `values/mark.xml`, shared by the launcher
  icon, the splash screen and the notifications; `BrushRing` draws it in the
  app.

## Testing without a phone

`test/journeys/` plays what a user does in the real app, from the sign-in to
the database: only the network and the phone are fake.

```dart
testWidgets('a budget opens its transactions', (tester) async {
  final zeni = await ZeniTester.start(tester);
  await zeni.openTab('Budget');
  await zeni.tap('Restaurants');
  await zeni.see('Le Comptoir');
});
```

- `ZeniTester` (`test/support/`) also loses the network (`loseNetwork`),
  leaves the app for a while (`leaveFor`), closes and opens it again
  (`relaunch`), follows a link (`openLink`), picks a file (`documents.put`),
  gets one from another app (`documents.open`).
  Use its `settle()`, not `pumpAndSettle()`, and its `turn()` for a single
  frame: drift needs real turns of the event loop.
- `FakeSupabase` answers like PostgREST, the RPCs, the Edge Functions and
  Auth, from the data of `DemoHousehold`. It can fail (`failures`), be slow
  (`latency`), do the work and lose the answer (`lostAnswers`), or be older
  than the app (`missing`; `sinceTheTesters` is what the server of the testers
  lacks). Its `functions` let a test do what someone else did meanwhile. It refuses what it does not know, and a
  test that made it refuse something fails. So does a test that met an
  `UnexpectedFailure`, even one that no screen it looked at tells, unless it
  asked for `failures`. It keeps the mails it sends (`mails`): `openLink` with
  the `appLink` of one does what its reader does.
- **Contract**: `test/contract/` writes what the fake server believes, tables,
  columns and parameters, into `supabase/tests/database/app_contract.test.sql`,
  which runs against the real schema. After a change of `FakeSupabase`:
  `flutter test --update-goldens test/contract`.
- **Screens**: `screens_test.dart` compares each screen with an image. After a
  change that is wanted, `flutter test --update-goldens
  test/journeys/screens_test.dart`, then look at every image that moved. When
  CI fails, its `screenshots` artifact holds the differences. The time of a
  demo row must be a local one: CI runs in UTC.
- **Accessibility**: `accessibility_test.dart` visits the screens, light, dark
  and with letters twice as large, and checks contrasts, labels, sizes,
  overflows, what a keyboard does not reach, and what stays under the buttons
  of the phone at the end of a page. Add a new screen to a visit.
- **Monkeys**: `test/journeys/monkey/` taps, types, presses keys and goes back
  at random, with a network that comes and goes, one file for each kind of
  phone: they run together. Those in a `hurry` tap twice, and wait neither for
  a page nor for the server. A failure tells its story; keep the bug it found
  as a journey (`hurry_test.dart` has those of the hurried ones). To send them
  where they have never been: `flutter test --dart-define=MONKEY=100
  test/journeys/monkey`, with any number. `monkey.dart` tells which two
  failures come from Flutter itself, and only for a hurried one: try without
  them after an update of Flutter.

Run one `flutter test` at a time: two of them fight over the SQLite library.

### On a phone, without a server

```sh
flutter run --flavor dev --dart-define-from-file=config/dev.json \
  -t test/support/demo.dart
```

opens the app on the household of the tests. The phone does its part for
real: the encrypted cache, the lock, the network (try the airplane mode) and
the notifications. Good for a demonstration, and to check what no test sees.
