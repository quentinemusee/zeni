# Specification – Shared budget app

Dec 10, 2026 · @Quentin

## Vision and scope

Zeni is an Android budget tracking app, usable alone or with others, that syncs bank accounts automatically and helps keep shared and personal monthly goals.

**Users of V1:** two people, on a Google Pixel 10a and a Pixel 11 Pro. Banks: Boursorama (joint account and personal accounts), Crédit Agricole, BNP Paribas.

**Ambition:** to be able to become a product. So from V1 the code is written for several users, several shared spaces, several languages and several bank providers, without using them all.

### Principles

- **Solo first.** The app is complete for one person alone; sharing is a feature you turn on.
- **Private by default.** A personal account is hidden until its owner decides to show it. The database applies these rules, not only the interface.
- **Unanimous agreement for everything shared.** A combined view or a split of the contributions is only active if all the members concerned accept it; each one can withdraw their agreement, or give a global authorization so as not to have to confirm any more.
- **Savings are never budget.** Savings accounts, life insurance, PEA… count in the net worth, never in the money available for the month.
- **Simple on screen, flexible underneath.** Goals combine freely, but each screen only shows what is useful.
- **Clean design**: Material 3, one accent color, a lot of space, figures readable at a glance.

## Users, spaces and visibility

Each user has a personal space; a shared space brings N members together around joint accounts and shared budgets.

### User accounts

- Sign-in with Google (Supabase Auth, Google provider, through Android's Credential Manager), or with an email address and a password. Sign in with Apple comes with iOS.
- An account with an address opens once that address is confirmed by the link of a mail; its password is chosen then, never before, so that nobody can prepare one for the address of someone else. A forgotten password is replaced through such a link; a known one in the settings, by who types the current one. At least 10 characters. The app itself never says whether an address has an account.
- Profile: display name, avatar, language, declared monthly income (optional, used for the split of the contributions).

### Shared spaces

- A user creates a shared space and invites other members with a link or a QR code.
- A bank account belongs either to one person (personal account) or to a shared space (joint account). The joint account is visible in detail to all the members of the space.
- Budgets and goals exist in the personal space or in a shared space.
- A member can leave the space; their personal accounts then immediately stop being visible to the others.

### Visibility of personal accounts

Each owner chooses, account by account and space by space, what the other members see. Default value: hidden.

| Level | What the other members see |
| --- | --- |
| Hidden (default) | Nothing: the account does not exist for them |
| Balance only | Name of the account, bank, balance, progress of the linked personal goals |
| Full detail | Everything, including the transactions |

**Totals are always shown under the plain label "Total"**, with no badge and no mention of a hidden account. So each one sees the total of what is visible to them, and nobody can deduce that another member hides an account.

### Combined view (shared + personal)

- By default, shared and personal budgets are shown separately.
- The combined view turns on in a shared space only when **all** the members have accepted it. Each one can withdraw their agreement at any time; the view becomes separate again for everybody, immediately.
- Even in the combined view, a hidden personal account stays hidden: the combined view only adds up what each one has made visible.

### Personal transactions marked "shared"

A personal expense marked as shared (see the section Shared expenses) becomes visible to the members of the space, that one alone, even if its account is hidden. The interface says so when it is marked: "This expense will be visible to the members of \<space>".

### Agreements between members and global authorization

Every shared setting that needs everyone's agreement (combined view, split of the contributions, mode of the shared expenses, main currency, two common accounts that are the same one, shared budgets and provisions, categorization rules of the space) goes through a request that each member accepts or refuses.

- Each member can **give their authorization for everything** in a shared space: the changes proposed by the other members then apply immediately, without waiting for their confirmation.
- If all the members except the author of the change have given this authorization, the change applies as soon as it is made.
- The member is still told by a notification ("Léa changed a budget"); they find the detail (€400 → €450) in the history of the space and can undo the change there. Accounts that became one are the exception: they do not come apart.
- The authorization is off by default and can be withdrawn at any time.
- It never covers what belongs to one person alone: the visibility of their personal accounts, their declared income, their personal categories. Only their owner changes them.

## Accounts and bank synchronization

V1 syncs the accounts through the Enable Banking API, in the free restricted mode, behind an internal interface that allows changing provider without touching the rest of the code.

### Enable Banking in restricted mode

- Free, but limited to the accounts linked to the application in the Enable Banking portal ([Enable Banking doc](https://enablebanking.com/docs/api/linked-accounts/)). The two users link their accounts through the application registered by the developer.
- For a product open to the public, a contract will be needed: production pricing is on quote.
- The calls are made **on the server side only** (Supabase Edge Functions): the API requires a JWT signature with a private key that must never be in the app.

### `BankDataProvider` interface

An interface on the server side, implemented by `EnableBankingProvider` in V1:

- `listInstitutions(country)`
- `startAuthorization(institution, redirectUrl)` → consent URL
- `completeAuthorization(code)` → session and accounts
- `fetchBalances(account)` and `fetchTransactions(account, since)`
- `consentExpiry(session)`

The data received is converted into the internal model (amount in cents, currency, booking date, value date, raw label, bank identifier) before being stored. No type of the provider leaves the adapter.

### Connecting the banks ourselves (product option)

Technically feasible, but regulated: querying the PSD2 APIs of the banks on behalf of third parties means being registered with the ACPR as an account information service provider (AISP, PSIC in French), with professional liability insurance and eIDAS certificates (QWAC) ([ACPR, PSIC registration](https://acpr.banque-france.fr/sites/default/files/media/2024/11/20/20241120_instruction_2019-i-22.pdf)). Each bank must also be integrated one by one (STET standard in France). It is a decision to make the day the product exists; the `BankDataProvider` interface makes this change possible without rewriting the app.

### Account types

| Type | Examples | Counts in the budget | Counts in the net worth |
| --- | --- | --- | --- |
| Current | Joint account, personal accounts | Yes | Yes |
| Savings | Livret A, LDDS, LEP, savings accounts | No | Yes |
| Investment | Life insurance, PEA, securities account, PER | No | Yes |

PSD2 covers payment accounts: savings accounts and above all investments will probably not all be retrievable through the API. So the app allows creating a **manual account** (balance entered by hand, with the date of the update shown) for everything the synchronization does not cover. To be checked bank by bank during milestone 2.

A transfer from a current account to a savings account is not an expense: it is filed under "Savings" and feeds the savings goal of the month.

### Synchronization

- One automatic synchronization a day (a `pg_cron` scheduled task that calls an Edge Function), plus a synchronization on demand by pulling the screen down. PSD2 limits accesses without the user to four a day per account.
- Deduplication by bank identifier, otherwise by fingerprint (account, date, amount, label).
- "Pending" transactions are shown as such, then replaced by the booked version.
- History fetched at the first link: the most the bank accepts.

### Importing a bank's file

A bank's website goes back further than the synchronization, and still works when it stops. In the options of an account, "Import a file" adds the transactions of a CSV file, whether the account is linked to a bank or kept by hand.

- **From the browser**: the file that the bank's website has just given opens with Zeni, or is shared with it. Zeni asks "Which account is it for?" and first offers the one that already has the most transactions of the file. An account Zeni does not know yet is created along the way.
- **No setting**: Zeni finds the columns, the format of the dates and of the amounts on its own. If it is missing an answer, it only asks that one ("Which column holds the amounts?"). "How Zeni reads this file" allows correcting it.
- **Nothing twice**: what the account already knows is recognized, even dated a few days apart or written differently. The page shows what is new, what is already known and the ignored lines, with their reason; a tap on a line changes its fate.
- **The balance**: that of the file if it is more recent, otherwise that of the account with the new transactions, or an amount entered. It is shown before adding.
- **No risk**: "Undo" takes everything back; afterwards, the options of the account allow removing the last imported file.
- **The bank has the last word**: when it in turn gives an imported transaction, it replaces it, keeping its category.

The file stays on the phone: only its transactions go to the server.

### Consent expiry

Each bank link expires (about 180 days, depending on the bank). The app shows the expiry date on each account and sends a reminder every day during the 7 days before it, with a "Reconnect" button that restarts the consent flow.

## Budgets, goals and provisions

Three kinds of goals combine freely in each space, and yearly expenses are smoothed into monthly provisions.

### The budget month

By default from the 1st to the last day of the month. Each space can choose another start day (for example the 25th, payday).

### The three kinds of goals

| Kind | Rule | Example | Display |
| --- | --- | --- | --- |
| Category budget | Spending ceiling per month, on a category or subcategory | Groceries: €400 | Bar that fills up, green then orange then red |
| Savings goal | Minimum amount to put aside in the month | €800 a month | Bar that fills up towards the target |
| Dated project | Target amount at a date; the app computes the remaining monthly effort | Trip: €3,000 in August | Amount put aside, advised monthly amount, date |

- One space can have budgets, a savings goal and several projects at the same time.
- A project can be attached to a savings account: its progress then follows the balance of the account.
- Budgets carry over from one month to the next; a changed budget only changes the current month and the following ones.
- Option per budget: carry-over of the unspent remainder (or of the overrun) to the next month. Off by default.
- Categories without a budget count in the total of the month with no ceiling.

The creation screen starts with a question — "What do you want to do? Limit a spending / Save every month / Prepare a project" — instead of exposing the three models at the same time.

### Provisions for yearly expenses

A provision turns a one-off expense (insurance, property tax, Christmas presents) into a monthly charge, without counting it twice.

- **Definition:** name, amount, category, due date(s) (one or several dates a year), space (personal or shared), matching rule (label containing…, approximate amount).
- **Each month:** the monthly share (remaining amount ÷ months remaining before the due date) appears as a planned expense in the budget of the month and is added to the reserved amount.
- **At the due date:** the real transaction is attached to the provision, automatically by the rule or by hand. It consumes the reserved amount and does not count a second time in the budget of the month.
- **Provision created late:** the monthly share is recomputed over the remaining months; if the expense falls before the reserve is complete, the shortfall is shown plainly.
- **Different real amount:** the gap is shown and the app offers to adjust the amount of the following year.

### The balance header

At the center of the home of each space, the **Available**; a tap on it shows the computation:

- **Balance**: sum of the visible current accounts (the "Total").
- **Reserved**: accumulated amount of the provisions not spent yet.
- **Available** = Balance − Reserved − expenses planned until the end of the month (detected recurring debits).
- **A recurring debit** is detected when one transaction of the same name came in each of the last three months, 24 to 37 days apart, the largest amount at most one and a half times the smallest. The bank does not announce it. When the bank made it as a direct debit or a transfer, the app says so ("monthly direct debit", "monthly transfer"); for the rest, card payments, it says that it guessed it. It always tells why, and any member can tell that it is wrong ("Stop expecting it"), for the whole space. What was dismissed stays in a list, "Dismissed payments", from which any member puts it back. "Coming up" keeps apart what the bank announced (its pending operations, under "Announced by your bank") and what Zeni works out (under "Expected by Zeni").
- **Figures are exact**: an amount shows to the cent, and only loses its cents when it has none. Only an estimate is rounded, and says so ("≈ €4 a day", an average).

Savings and investments are shown apart, in the Net worth of the Accounts tab.

### Several currencies

A space can hold accounts in several currencies. **Nothing is converted unless a user asks for it**, and then only the total of the net worth: no other amount in one currency is ever added to an amount in another.

- **Main currency.** Each space has one. It is the currency of most of its current accounts (EUR without any; when two currencies have as many accounts, it does not move) until a member chooses another one, or until the space plans something: a budget, a goal of the month, a provision or contributions never change currency by themselves, only by a member's choice. A chosen currency no longer follows the accounts, unless the member asks for the automatic choice again. In a shared space the choice is a shared setting: it goes through a request, like a budget, and can be undone from the history: undoing gives back the previous currency and the way it was set, whatever the accounts became since.
- **What is planned is in the main currency**: budgets, the savings goal of the month, provisions, contributions. Changing the main currency keeps every amount and changes its currency (a €400 budget becomes a CHF 400 budget); the app says so before the change. Contributions change from the next month: the months already asked keep their currency, so that nobody who paid becomes late. A project starts in the main currency, or in that of the account it follows, and keeps it whatever the space chooses.
- **Totals are given per currency**: balance header, summary of the month, net worth, balance of the shared expenses. One line per currency, never a sum of them.
- **"Not counted".** Budgets and the ring only count the expenses in the main currency. What was spent in another currency during the budget month is shown beside them, per currency, as "not counted", instead of being left out silently. An expense in another currency attached to a provision is listed too. In the same way, a contribution is paid in the currency of the plan only: a transfer in another currency pays no part, and is shown beside the member who sent it as "not counted". Bars that compare months are in one currency, and tell what they leave out.
- **Search.** An amount typed with a currency only finds that currency; typed without one, it finds all of them.
- **Transfers.** Two transactions are recognized as the two sides of a transfer only when they have the same currency and opposite amounts. A transfer between two currencies never has equal amounts and is not guessed: the member gives each side the "Internal transfer" category by hand, which takes both out of the income and of the expenses. In the same way, a transaction pays a provision by itself only in the currency of the provision; a member can still attach one in another currency by hand. A provision only starts from a past payment in its own currency.
- **Alerts.** The ceiling of the large expenses is an amount in the main currency of the space of the account: an expense in another currency is not compared with it. Budget alerts follow the budgets. The summary of a finished month speaks of the main currency.
- **Converted net worth.** Under the totals per currency of the net worth, a switch, off by default and remembered on the phone, adds an approximate total in the main currency, at the daily reference rates of the European Central Bank. The day of the rates is always shown, and a currency without a rate is said to be "not counted". The switch only shows when there is something to convert. No budget, alert or balance between members uses a rate.

## Categories and categorization

Categories have two levels, are freely customizable, and each correction by the user becomes a rule reused for the following transactions.

### Categories

- Two levels: category and subcategory (Housing > Rent, Food > Restaurants).
- A default list, translated into French and English, is provided when the account is created. It stays editable: rename, hide, reorder.
- Everyone can create their categories and subcategories, with an optional icon (Material Symbols library) and color.
- A group reads at a glance: each default main category has a color, which its subcategories share. When the color of a main category changes, its subcategories that had the same one follow.
- A new category asks its name, where it goes (a main one, or under one), its icon (a list of about two hundred, searched by what they show) and its color. The list of the categories, wherever one is chosen, starts with "New category".
- A category moves: a subcategory into another main one or out of it, a main one without subcategories into another.
- A limit changes category from its form: the new one is set, the old one goes.
- The categories are managed from the menu of the transactions and from the settings.
- Special categories that cannot be edited: Income, Savings, Internal transfer, Uncategorized. A transfer between two known accounts is detected and filed under "Internal transfer": it counts neither as an expense nor as income.

### Scope and sharing

| Scope | Created in | Usable by |
| --- | --- | --- |
| Default | Provided by the app | Everybody |
| Personal | The personal space | Its creator |
| Shared | A shared space | All the members, on the transactions of this space |

- When a member categorizes a transaction of the joint account, the list shows the shared categories of the space, with the name of their creator ("Created by Léa").
- A member can copy a shared category into their personal categories in one gesture ("Add to my categories"). The copy is independent of the original.

### Labels

The bank's label is kept as received and is what the rules read; the screens show a name people recognize. The backslashes some banks put between shop, town and country go, and a name the bank cut at 24 characters on a transfer gets its end back when the other labels all give the same one.

### Automatic categorization

Order of application for each new transaction:

1. **Rule of the user or of the space**: normalized label already categorized by hand, or explicit rule (label contains "CARREFOUR" → Groceries).
2. **Default rules** provided with the app (common retailers in France).
3. Otherwise "Uncategorized", with a counter on the home to invite sorting.

- **Normalization of the label** before comparison: upper case, removal of dates, card numbers, references and cities ("CB CARREFOUR 12/03 PARIS 15" → "CARREFOUR").
- **Learning**: correcting a category creates or updates the rule for this normalized label, and offers to apply the correction to the identical past transactions.
- The rules of the shared space apply to the joint accounts; the personal rules to the personal accounts.
- A transaction can be split into several categories (for example a hypermarket receipt: €80 of groceries, €40 of home goods).

## Shared expenses and contributions

A shared expense paid with a personal account counts in the shared budget and creates a debt between members; the transfers to the joint account follow a split that all the members have accepted.

### Shared expense paid with a personal account

Setting of the shared space, chosen by mutual agreement:

| Mode | Effect | Default |
| --- | --- | --- |
| Shared + balance | Counts in the shared budget; the app computes who owes how much to whom | Yes |
| Shared without balance | Counts in the shared budget, with no debt | No |
| Ignore | Only the joint accounts feed the shared budget | No |

- Marking from the detail of a personal transaction: "Shared expense", with the default split of the space (50/50, pro rata, or free amounts).
- The transaction then counts in the shared budget and leaves the personal budget.
- A settlement (transfer between members, or repayment from the joint account) is matched with the debt and settles it. It can also be settled by hand.
- Only a transfer on an account the space sees in full settles a debt by itself. One on a hidden account, or on an account that shows its balance only, is told to its owner alone, who records the settlement if it is one. The transfer behind a settlement is only given to the members who can read it.
- The "Balance" screen shows the net balance between members and the list of the expenses that make it up, simplifying crossed debts when there are more than two members.

### Contributions to the joint account

- Each member declares their monthly income (optional, visible to the other members only if they accept).
- The app proposes a split: equal, or pro rata to incomes. Example: €2,400 and €1,600 of income, €1,000 of shared need → €600 and €400.
- The monthly shared need is computed from the shared budgets + shared provisions + regular expenses without a budget (subscriptions, bills) + shared savings goal, and can be entered by hand. What the group already pays in each month is offered too.
- The members can change the proposal. A split only comes into force when all have accepted it or have given their global authorization; a change restarts the agreement.
- A new split starts this month if the planned day has not passed, otherwise the following month.
- The monthly transfers to the joint account are recognized automatically and tick the contribution of the month. An additional transfer is recorded as an exceptional contribution. If several members may have sent it, the app asks who it comes from, and remembers. A transfer the app did not recognize at all is given to a member from its details ("Contribution"), and the next ones with the same label follow. A transfer that only a hidden account of a member explains is asked to that member alone.
- A reminder is sent if the contribution of the month has not arrived two working days after the planned date, to the member concerned only. An account the bank does not read is only late according to the transactions entered.

## Alerts and notifications

Budget alerts are percentage thresholds, as many as wanted; two are created by default, at 80% and 100%.

### Budget alerts

- Each budget (of a category or total of the month) carries a list of percentage thresholds, from 1% to 999%.
- When the account is created, a default template holds two thresholds: 80% and 100%. It applies to each new budget and stays editable in the settings (add, remove, change).
- Each budget can keep the template or have its own thresholds.
- An alert goes out only once per threshold and per month, at the synchronization that crosses the threshold. If one synchronization crosses several, only the highest is announced.
- In a shared space, each member chooses whether they receive the alerts of the shared budgets.

### Other notifications

| Notification | Trigger | Default |
| --- | --- | --- |
| Bank reconnection | Every day during the 7 days before the consent expires | On |
| Agreement request | A member proposes a change of a shared setting | On |
| Change applied | A change applies thanks to the global authorization | On |
| Missing contribution | The transfer to the joint account has not arrived on the planned date | On |
| Monthly recap | The first morning of the following budget month, if money came in or went out | On |
| Large expense | Transaction above a chosen amount | Off |
| New subscription detected | A recurring debit appears | On |

Notifications stay available in the app for 90 days. Sent by Firebase Cloud Messaging, triggered on the server side: after a synchronization requested in the app, as soon as a shared change is proposed or applied, and in the morning for the reminders and the alerts of the night's synchronization. No amount appears on the lock screen if the user turns on the "Discreet notifications" option.

## Screens and navigation

The app first answers "how much can I still spend?", and each figure opens onto what makes it up.

### Principles of use

- One question per screen, the answer first.
- What awaits the user comes to them, with the button that settles it.
- The future is as visible as the past: upcoming due dates, end-of-month balance.
- Undo rather than confirm; confirmation is reserved for what is final.

### The four tabs

| Tab | Content |
| --- | --- |
| Home | The ring of the month: the available amount at the center, the expenses on the stroke, a marker to turn to see each day again or to see the end of the month. Then "To do" (agreements, reconnections, repayments, transactions to sort), the accounts, the upcoming due dates and the budgets to watch. |
| Accounts | The net worth, an "All transactions" button, then the accounts by type. An account opens onto its transactions and the curve of its balance; you go from one to the other without going back to the list. |
| Transactions | Those of all the accounts, mixed. A single search bar understands a name, an amount or a date ("Lidl, > €50, November"), with filters by account and by direction. |
| Budget | The budgets, goals and provisions of the month. A budget opens onto its transactions and its last months. A finished month starts with its review. "Month after month" compares the months with one another. |

- Spaces are chips at the top of the home; the one waiting for an answer carries a dot.
- The avatar opens the settings, the bell the activity (the notifications of the last 90 days).
- **Quick sort** presents the transactions without a category one by one, with suggestions drawn from the history; those with the same label are filed together.
- Amounts are hidden in one gesture, to open the app in public.

### The review of a finished month

The monthly recap is not a separate screen: a past month of the Budget tab tells how it ended, and all past months do.

- **What is left of it**, in one sentence: "You kept €821", or by how much the expenses exceeded the income. Then the gap with the usual, and whether the limits held.
- **What changed**: the categories that cost more or less than the average of the three previous months, five at most, on the same scale. Each opens onto its transactions and its last months, with a button to set it a limit.
- **Unusual expenses**: those worth at least twice all the others of their category over these three months, three at most.
- **What is left to sort** for that month, with quick sort limited to that month: a review is only right once the transactions are sorted.

A gap stays silent under €5 or 2% of a usual month, an unusual expense under €20 or 5%. A month is only compared with months known in full: neither the one where the bank's history starts, nor those before the addition of an account used since.

The notification of the first morning opens it. On the home, "December is over" offers it for seven days, until it has been seen.

### Spending by category

From the budgets, a ring cuts what the month shown cost by main category, in the colors of the categories, for the space shown (personal, or a group with what it sees). Under it, each category with its amount and its part; one leads to its transactions. The arrows show the months around. What is not sorted yet is a part of its own.

### Month after month

Statistics are not a dashboard: a page of the Budget tab answers "how much does a month cost us, and is it going up?", and each figure leads to the month or the category it sums up.

- **A month, in one sentence**: "A month costs you €2,340", then the trend ("the last three months: €140 more a month than a year ago") and what is left ("€310 left each month, 9 months out of 12"). The Budget tab already says it on one line, which opens the page.
- **Spent, income, saved**: the three figures of a month, on average. A tap on one makes it the subject of the page: the sentence and the bars follow it.
- **One bar per month**, up to two years, with the level of a usual month. The current month is shown, without counting in the averages. A tap on a month gives its figure and opens it in the Budget tab, with its review.
- **What changed**: the categories that cost more or less over the last three months than in the same months a year earlier, or than over the three before when the history is shorter; five at most. Each opens onto its transactions and its last months.
- **Where the money goes**: the categories that weigh the most in a usual month, with their share.
- **When the history is short**, the page says so ("your accounts are known since September") and offers to import the bank's file.

The totals of each month are those of the server, the same as in the Budget tab. As for the review, an average only counts months known in full, and a gap stays silent under €5 or 2%. A new account whose spending stays under that gap does not count against the older months; one that spends more does, and the Budget tab then says which account is waited for. In a shared space, the page shows what the shared budget already shows, nothing more: no detail per member, no personal account.

### The widget of the phone's home screen

"How much can I still spend?", without opening the app.

- **What it shows**: the ring of the month, the available amount, what is left per day, then the budgets to watch, exceeded or going faster than the month. It adapts to its size, from a single tall cell to the large format.
- **One space per widget**: a chip switches from the personal space to that of the household; two widgets can each show their own.
- **Where it leads**: to the home of this space, or to the budget tapped.
- **Up to date without the app**: it follows the app when it is open, renews itself every few hours when it is closed, and turns its page at midnight. Without a network, it says which day its figures date from: "Available on Dec 16".
- **What the app hides, it hides**: hidden amounts stay hidden, and a locked app only lets one sentence be seen. Whoever locks the app can choose to show their amounts there anyway: the home asks once, the settings allow changing one's mind. It never goes on the lock screen.

The app offers it in its settings and adds it in one gesture, if the phone's launcher allows it.

## Other features and roadmap

V1 covers daily use by two; V1.1 adds comfort; V2 prepares the product.

| Feature | Version | Why at that time |
| --- | --- | --- |
| Bank synchronization, manual accounts, separate savings | V1 | Foundation of everything else |
| Shared spaces, visibility, agreements and global authorization | V1 | The heart of use by two |
| Categories, subcategories, learned rules, splitting of a transaction | V1 | Without reliable categories, no budget makes sense |
| Budgets, savings goal, dated projects, provisions | V1 | The original request |
| Budget alerts and reconnection reminder | V1 | Without a reminder, the sync stops silently |
| Shared expenses and balance | V1 | Useful from the first month by two |
| Detection of recurring debits and subscriptions | V1 | Needed to compute the "Available" |
| Balance expected at the end of the month | V1 | Deduced from the recurring ones, low cost |
| Fingerprint lock | V1 | Bank data on the phone |
| Read-only offline mode | V1 | Requested, and the local cache also serves speed |
| Contributions pro rata to incomes | V1.1 | The manual setting is enough at first |
| Monthly recap | V1.1 | A month of data is needed |
| Android widget (Available, budgets close to the ceiling) | V1.1 | Comfort, once the screens are stable |
| CSV export and import | V1.1 | Backup, external analysis, and fallback if access to a bank stops |
| Everyday offline changes (sorting, splitting, balance of a manual account, reading the alerts), saved when the network is back | V2 | Conflict handling deserves its own milestone |
| Offline shared expenses and repayments | V2 | Same mechanism, with a safeguard: a repayment noted twice, by both members or by the bank, counts once |
| Offline votes, creations, budgets, provisions and settings | Out of scope | An agreement given on a stale screen would apply to something other than what was read |
| Sign-in by email and password | V2 | For who has no Google account, or does not want to use it |
| Several currencies without conversion (main currency per space, totals per currency, "not counted" expenses) | V2 | One of the two may be paid or spend in another currency |
| Net worth converted at the rates of the ECB, for who asks for it | V2 | One figure for several currencies, without mixing them anywhere else |
| Sign in with Apple, iOS | V2, afterwards | Useful for a product, not for the two of you |
| Statistics over several months (trends, comparisons) | V2 | Several months of history are needed |

## Technical architecture

A Flutter app that reads everything from a local database, synced with Supabase; the server alone talks to the banks and computes budgets and alerts.

&#91;embedded content: architecture · phone, Supabase, external services\]

The app only talks to Supabase; the Edge Functions, triggered every day by pg\_cron, query Enable Banking and send the notifications.

### Technical choices

| Layer | Choice | Role |
| --- | --- | --- |
| App | Flutter (Dart 3), Material 3 | Interface, Android first |
| State | Riverpod 3 with code generation | Dependency injection and reactive state |
| Navigation | go\_router | Typed routes, deep links (return from the bank consent, invitations) |
| Models | freezed, json\_serializable | Immutable classes, sealed unions |
| Local database | drift (SQLite) | Cache, offline, single source for the interface |
| Backend | Supabase: Postgres, Auth, Realtime, Edge Functions (TypeScript/Deno), pg\_cron, Vault | Data, rights, banks, scheduled tasks, secrets |
| Sign-in | google\_sign\_in + Supabase's `signInWithIdToken`; Supabase Auth with a password, PKCE for the links of the mails | Google sign-in, email and password |
| Notifications | Firebase Cloud Messaging | Alerts sent by the server |
| Local security | local\_auth, flutter\_secure\_storage | Fingerprint, tokens |
| Charts | fl\_chart | Budget bars, trends |
| Translation | gen-l10n, fr and en ARB files | Localized texts, numbers and dates |

### Architecture principles

- **By feature**, each in three layers: `presentation` (widgets, Riverpod controllers), `domain` (entities, use cases, repository interfaces, in pure Dart), `data` (repositories, drift tables, Supabase client).
- **The interface only reads the local database.** The repositories fetch the data from Supabase, write it into drift, and the screens update through streams. Supabase Realtime pushes the changes of one member to the other.
- **Calculations in one place only.** Budget consumption, provisions, available amount, balance and alert thresholds are computed in Postgres (SQL views and functions), so that the app and the server alerts always give the same figures. The app caches the results. Only display series (ring of the month, curve of a balance, last months) are computed on the phone, from the transactions and anchored on the figures of the server.
- **Money in integer cents** (`int` on the Dart side, `bigint` on the Postgres side), never floating point; a `Money` type (amount + currency) in `core`.
- **Typed errors**: the repositories return a `Result<T, Failure>` (sealed union), no exception crossing the layers.

### Repository structure (monorepo)

```
budget/
  app/                      Flutter
    lib/
      app/                  bootstrap, router, theme
      core/                 Money, dates, Result, network, l10n
      features/
        auth/  spaces/  accounts/  transactions/
        categories/  budgets/  provisions/  sharing/
        alerts/  settings/
    l10n/                   app_fr.arb, app_en.arb
    test/  integration_test/
  supabase/
    migrations/             SQL schema, RLS, views, functions
    functions/
      _shared/bank/         BankDataProvider + EnableBankingProvider
      _shared/notifications/ texts and sending of the notifications
      bank-link/            starts the consent
      bank-callback/        finishes the consent
      bank-sync/            scheduled and on-demand sync
      notify/               sending of the pending notifications
      exchange-rates/       daily rates of the European Central Bank
      delete-account/       deletion of the account
    tests/                  pgTAP (access rules)
  .github/workflows/        CI
```

### Flow of connecting a bank

1. The app calls `bank-link`, which asks Enable Banking for a consent URL.
2. The user authenticates in the app or the website of their bank.
3. The bank sends back to `bank-callback` (HTTPS URL), which records the session and the accounts, then redirects to the app through an Android App Link.
4. `bank-sync` fetches the history; the app shows the accounts as soon as Realtime pushes them.

## Data model

Everything is attached to a space (`space`): a user's personal space is a space with a single member, which gives a single model for solo and shared.

| Table | Main columns | Notes |
| --- | --- | --- |
| `profiles` | id (= auth.users), display\_name, avatar\_url, locale, monthly\_income\_cents, income\_visible | Created at the first sign-in |
| `spaces` | id, kind (personal, shared), name, budget\_month\_start\_day, shared\_expense\_mode, combined\_view | `combined_view` computed from the agreements |
| `space_members` | space\_id, user\_id, role (owner, member), trust\_all, joined\_at | `trust_all` = global authorization |
| `space_invitations` | id, space\_id, token, expires\_at, created\_by | Link or QR code |
| `bank_connections` | id, owner\_id, provider, provider\_session\_id, institution, consent\_expires\_at, status | Identifiers of the provider encrypted in Vault |
| `accounts` | id, connection\_id (null if manual), owner\_space\_id, kind (checking, savings, investment), name, iban\_masked, currency, balance\_cents, balance\_at | Joint account = attached to a shared space |
| `account_visibility` | account\_id, space\_id, level (hidden, balance, full) | No row = hidden |
| `transactions` | id, account\_id, provider\_tx\_id, fingerprint, booked\_at, value\_at, amount\_cents, currency, raw\_label, normalized\_label, status (pending, booked), transfer\_pair\_id, import\_id | Uniqueness on (account\_id, provider\_tx\_id) then fingerprint |
| `transaction_splits` | id, transaction\_id, category\_id, amount\_cents, space\_id, provision\_id | One row by default; several if split; different `space_id` = shared expense |
| `account_imports` | id, account\_id, imported\_by, first\_on, last\_on, added\_count, old\_balance\_cents | Imported files; keeps what is needed to undo the last one |
| `categories` | id, space\_id (null = default), parent\_id, name\_key or name, icon, color, created\_by, system\_kind | `system_kind`: income, savings, transfer, uncategorized |
| `categorization_rules` | id, space\_id, match\_kind (exact, contains), pattern, category\_id, created\_by, hits | A correction creates or updates a rule |
| `budgets` | id, space\_id, category\_id (null = total), amount\_cents, rollover, valid\_from, valid\_to | Versioned by validity period |
| `savings_goals` | id, space\_id, kind (monthly, project), target\_cents, due\_on, account\_id | Savings goal or dated project |
| `provisions` | id, space\_id, name, amount\_cents, category\_id, due\_months, match\_pattern, starts\_on | Monthly share and reserved amount computed by a view |
| `alert_thresholds` | user\_id, budget\_id (null = default template of the user), percents | 80 and 100 created at sign-up; a budget without a row follows the template |
| `alert_events` | budget\_id, user\_id, percent, month | Guarantees a single alert per threshold and per month |
| `settlements` | id, space\_id, from\_user, to\_user, amount\_cents | Settlements between members |
| `settlement_transfers` | settlement\_id, transaction\_id | The transfer behind a settlement; readable by those who can read the transaction |
| `contribution_plans` | space\_id, valid\_from, mode (equal, income\_ratio, custom), need\_cents, computed\_cents, due\_day, shares | Written when all have accepted it; versioned by budget month; no mode = nothing is asked any more |
| `contributions` | transaction\_id, space\_id, user\_id, source (auto, manual, rejected) | Who each transfer to the joint account comes from |
| `change_requests` | id, space\_id, author\_id, kind, payload, status, applied\_at | Agreement requests and history of the changes |
| `change_approvals` | request\_id, user\_id, decision, via\_trust\_all | Records who accepted, and how |
| `notification_settings` | user\_id, discreet, one column per type of notification, large\_expense\_cents | Settings of each one, created at sign-up |
| `space_alert_mutes` | user\_id, space\_id | Member who does not want the alerts of a space |
| `notifications` | id, user\_id, space\_id, kind, payload, created\_at, read\_at, pushed\_at | Inbox of the app and sending queue |
| `devices` | token, user\_id, locale | Phones to notify; unreadable from the app |

**SQL views and functions**: `v_budget_progress` (consumption per budget and per month), `v_provision_status` (monthly share, reserved amount, shortfall), `v_space_header` (Balance, Reserved, Available), `v_balances_between_members` (balance). All apply the visibility rules of the user who queries them.

## Security and privacy

The visibility rules are applied by Postgres (Row Level Security) and tested automatically; no bank secret is ever on a phone.

### Access rights in the database

- RLS enabled on all the tables, without exception. A `can_see_account(account_id)` function centralizes the rule: owner, member of the space of the joint account, or visibility level "balance" or "full" granted to a space one is a member of.
- The transactions of an account at the "balance" level are never returned; only a transaction split towards a shared space is visible to its members.
- The views use `security_invoker` to inherit the rules of the user who queries them.
- Sensitive writes (change of a shared setting, agreement, global authorization) go through RPC functions that check the rights and record the history, never through a direct `update`.
- Each rule is covered by a pgTAP test: one scenario per visibility level, per role and per case of leaving a space.

### Secrets

- Enable Banking private key and bank session identifiers: only in Supabase Vault, read by the Edge Functions.
- The `service_role` key never leaves the server; the app only uses the public key and the token of the user.
- The Edge Functions check the token of the user and the owner of the bank connection before each call.

### On the phone

- Fingerprint, face or device code lock, on opening and each time the app comes back to the screen. On from the first day; the settings turn it off.
- Encrypted drift database (SQLite3 Multiple Ciphers), key in the Android Keystore through flutter\_secure\_storage. It belongs to the session: signing out, or losing one's session, erases it, and it goes into no backup.
- Screens hidden in the list of recent applications and screenshots refused (`FLAG_SECURE`). The `dev` flavor only hides the list, and from Android 13 on, so that the testers can send screenshots.
- "Discreet notifications" option: no amount on the lock screen.
- The widget only receives what it displays, and keeps it encrypted; signing out, locking or hiding the amounts immediately erases what it was showing.

### Personal data

- Account deletion from the app: accounts, transactions, rules and bank connections erased; consents revoked at the provider. The person first leaves their shared spaces, then their expenses disappear from the history there without changing what the other members owe one another.
- Export of one's data, in the settings and before deleting one's account: a CSV file for the transactions, the accounts, the budgets, the goals, the regular payments, the rules and the repayments, gathered in a zip. The transactions of an account or of a search can also be exported alone. Everything works without a network; Zeni can read its own files back.
- Supabase project hosted in a region of the European Union.

## Offline, translation, distribution and quality

The app opens without a network showing the last data, exists in French and English from V1, and is distributed through Firebase App Distribution during the tests.

### Offline

Without a network, Zeni shows your last data and keeps the everyday gestures on the phone, which it saves by itself as soon as the connection is back.

- **Banner.** At the bottom of each screen: "No connection — data from \<date and time>, it may not reflect the current state of your finances." It disappears at the first successful refresh.
- **What works without a network.** Sorting a transaction (also with quick sort), splitting it between several categories, noting the balance of a manual account, reading one's alerts, sharing an expense with a group, changing its split or stopping to share it, noting a repayment.
- **What waits.** Everything else says in one sentence that it waits for the connection: creating anything, voting, changing a budget, changing the category of a shared expense in the group, deleting a repayment. Entering a transaction by hand does not exist yet: the balance of the account serves for cash.
- **What you see.** The line changes at once, with a small clock "Not saved yet" and an Undo button. The banner counts the changes kept; a tap lists them. A repayment that waits stands in the list of the group, and its debt cannot be settled a second time meanwhile.
- **Totals guess nothing.** Budgets, available amount, net worth and the balance of a group keep the last sure figures, with the mention "Without your latest changes".
- **With a network, the same gestures do not wait.** They show at once and are saved behind, without a message; the clock only stays for the moment it takes. If the server does not take one, it comes back in "To do" as after a time without a network.
- **When the network is back.** Nothing to do, no message: the clocks go away and the totals are recomputed.
- **If something changed meanwhile.** The server compares what the phone was showing with what it has now, never times. A choice made elsewhere by hand stays (a category, a split, a balance, a sharing); what a rule or the bank sorted meanwhile gives way. A card at the top of "To do" says so, with the button that puts your choice back in one tap.
- **A repayment is never counted twice.** The phone tells the server which repayments between these two people it was showing. If there is another one by now, noted by the other member or recognised from a bank transfer, yours is not counted: a card says so, with a button to record it anyway if it is a different one.
- **What can no longer be saved.** The transaction is no longer there (the bank replaced a pending transaction, the account changed space, you left the space), the category was deleted, the manual account disappeared or is now linked to a bank, the expense became entirely shared, you or a member concerned left the group: the change comes back in "To do" with what is left to do. A hidden transaction answers like a transaction that does not exist.
- **Never twice, never silently.** Each change carries a number made by the phone: the server saves it only once and gives the same answer again if the phone asks again, even months later. If it cannot be saved, it comes back in "To do".
- **The rules stay those of the network.** A change sent later goes through the same checks as online: one must be a member of the space of the account, and a change kept by another person on the same phone is never sent.
- **Signing out.** If there are still kept changes, the app warns that they will be lost before signing you out.

### Translation

- French and English from the start (ARB files, `gen-l10n`), no hardcoded text in the widgets (lint rule).
- Amounts, dates and percentages formatted according to the language (`intl`).
- Default categories stored by translation key (`name_key`), created categories stored as entered.
- Language of the app = language of the phone, editable in the settings.

### Distribution

- During the tests: Firebase App Distribution (free). Each version is sent by the CI; you receive an email and install it from the Firebase App Tester app.
- Later: Google Play Console, internal test track, then publication. Crashes are tracked by Firebase Crashlytics, with no financial data in the reports: the type of the error and its place in the code, never its text. Consent is asked the first time there is a report to send, not before, and can be changed in the settings; until then, nothing leaves the phone. The return from the bank consent and the App Links go through a free Firebase Hosting address (.web.app), replaceable by an own domain (VPS planned in 2027).
- Two build flavors (`dev` on a test Supabase project with the Enable Banking sandbox, `prod` on the real project), installable side by side.

### Code quality

- Strict lint (`very_good_analysis`), enforced formatting, no warning accepted in CI.
- 100% coverage required on the domain layer, blocking in CI. Unit tests on `domain` and the repositories (mocktail), widget tests on the key screens. The users' journeys are played in the whole app, on a fake server whose assumptions are checked against the real schema: screenshots compared, accessibility, random gestures (see `docs/app.md`).
- pgTAP SQL tests on the access rules and the calculation views (provisions, available amount, balance).
- GitHub Actions CI: analysis, tests, Supabase migrations applied on an ephemeral database, build of the APK, upload to App Distribution.
- A `CLAUDE.md` file at the root describes the conventions, so that Claude Code follows them.

## Delivery milestones

Eight milestones, each installed on your two phones and usable before moving on to the next; each milestone corresponds to one or several Claude Code sessions.

1. **Foundation** — monorepo, Flutter project, dev/prod flavors, lint, CI, Firebase App Distribution, Supabase project (EU region), Google sign-in, profile, personal space created automatically, French/English, theme.
   - Done when: you both sign in on an app installed through App Distribution.
2. **Banks** — `BankDataProvider`, linking and synchronization Edge Functions, daily task, manual accounts, account types, Accounts and Net worth screen, consent expiry date.
   - Done when: all your accounts (Boursorama, Crédit Agricole, BNP Paribas) are linked and their balances right; the list of what each bank provides is checked.
3. **Transactions and categories** — list and detail of the transactions, deduplication, internal transfers, categories and subcategories, icons, default and learned rules, splitting.
   - Done when: a month of transactions is categorized at more than 90% without intervention after a week of corrections.
4. **Budgets** — category budgets, savings goal, dated projects, budget month, SQL calculation views, home screen.
   - Done when: the amounts of the home match a computation made by hand on a real month.
5. **Provisions and recurring** — provisions, matching at the due date, detection of recurring debits and subscriptions, Balance / Reserved / Available header, balance expected at the end of the month.
   - Done when: a test provision goes through a due date without being counted twice.
6. **Sharing** — shared spaces, invitations, joint account, three-level visibility, "Total", combined view, agreement requests, global authorization, history, Realtime, complete pgTAP tests.
   - Done when: all the access tests pass and a hidden account stays invisible from the other phone.
7. **Shared expenses** — marking, split, balance, settlements, adjustable mode of the space.
   - Done when: the balance of a real month is right.
8. **Alerts and V1 finishing touches** — configurable thresholds (80% and 100% by default), reconnection reminders, notifications, fingerprint, encrypted database, offline mode with banner, account deletion.
   - Done when: a full month of real use without a blocking issue.

Afterwards, V1.1: pro rata contributions, monthly recap, widget, CSV export and import.

Then, V2:

9. **Offline changes** — sorting, splitting, noting the balance of a manual account and reading one's alerts without a network; sent when the connection is back, only once, with an answer from the server for each case (saved, choice made elsewhere kept, transaction, category or account gone, refused).
   - Done when: a change made in the subway arrives only once, and a choice made meanwhile on the other phone is never overwritten without saying so.
10. **Offline shared expenses and repayments** — sharing an expense, changing its split, stopping to share it and noting a repayment without a network, through the same mechanism.
    - Done when: a repayment noted by both members, one of them without a connection, counts once, or twice only if the user says so.
11. **Several months and several currencies** — the months side by side; a main currency per space, nothing converted without being asked, nothing left out silently.
    - Done when: no total mixes two currencies, except the converted net worth one asks for, and an expense that a budget does not count says so.

The milestones of V1, V1.1 and V2 above are developed. What remains is marked "afterwards" in the roadmap, and the trials on a real phone are in `docs/TODO.md`.

### Getting started in Claude Code

Copy this specification into `docs/SPECS.md` of the repository, then ask for milestone 1 quoting the relevant section. One milestone per session, with review and installation before the next.

## Tooling and identity

The code lives in a private GitHub repository; Claude Code runs in the developer's terminal, with Flutter, the emulator and a Pixel on USB.

### Claude Code plugins to install

| Plugin | Publisher | Contribution |
| --- | --- | --- |
| Dart and Flutter | Flutter team (official) | Dart MCP server: analysis, tests, launch and reload of the app; skills for tests, routing, localization |
| supabase | Supabase (official) | Supabase MCP (migrations, logs, Edge Functions) and Postgres best practices |
| Flutter Skills | Community | Skills aligned with this stack: Riverpod 3, drift, money as value objects, typed results, i18n, CI |
| firebase | Google (official) | Configuration of FCM, Crashlytics, App Distribution, Hosting |
| github | GitHub (official) | Issues, pull requests, CI tracking |
| feature-dev | Anthropic | Exploration, design, review sequence for each milestone |
| code-review | Anthropic | Automatic review of each pull request |

Ruled out: Very Good AI Flutter Plugin, centered on BLoC, whose conventions would conflict with Riverpod. To add before the public V1: a security review (Spec Security Review plugin or equivalent).

### Useful claude.ai connectors

- **Supabase**: look at the schema and the test data from a conversation.
- **Figma**, the day the mockups exist.

### Name and identifier

- **Name: Zeni.** Zeni (銭) means "money" in Japanese, and the word contains "zen".
- **Android identifier: io.github.quentinemusee.zeni**; development flavor io.github.quentinemusee.zeni.dev, installable alongside. It follows the reverse domain convention with a domain the developer already owns (quentinemusee.github.io). It becomes final from the first publication on the Play Store: to be replaced before that publication if a domain dedicated to Zeni is bought.

## Risks and open points

The main risk is the dependence on a free bank access whose conditions can change, as GoCardless did by closing its sign-ups.

| Risk | Effect | Mitigation |
| --- | --- | --- |
| Enable Banking changes or removes the free restricted mode | No more synchronization | `BankDataProvider` interface; import of the bank's CSV file |
| A bank does not provide an account type (savings accounts, investments) through PSD2 | Missing balance | Manual accounts; check bank by bank at milestone 2 |
| History limited at the first link (often a few months) | No old history | Import of the bank's CSV file |
| Consent expired without reconnection | Data frozen without knowing it | Daily reminders 7 days before; "syncing has stopped" banner |
| Free Supabase project paused after 7 days of inactivity | App unreachable | The daily sync generates activity; watching for the warning email |
| Error in an RLS rule | Leak of a hidden account to the other member | Mandatory pgTAP tests in CI on each rule |
| Public product | Paid Enable Banking contract, or PSIC registration with the ACPR | Decision postponed to the launch of the product |

### Points to settle during development

- Exact list of the default categories and rules (proposal to validate at milestone 3).

Settled since: the brand color is a jade green, and the icon a brush stroke in a ring, that of the home; the lock, on by default, asks each time the app comes back (first: after 5 minutes, and off by default).

### Sources

- [Enable Banking – linked accounts in restricted mode](https://enablebanking.com/docs/api/linked-accounts/)
- [Firefly III – free restricted mode of Enable Banking](https://docs.firefly-iii.org/tutorials/data-importer/eb/)
- [Firefly III – closing of the GoCardless sign-ups](https://docs.firefly-iii.org/how-to/data-importer/import/gocardless/)
- [Supabase – pausing of free projects](https://supabase.com/docs/guides/platform/project-pausing)
- [ACPR – instruction on the registration of PSICs](https://acpr.banque-france.fr/sites/default/files/media/2024/11/20/20241120_instruction_2019-i-22.pdf)
