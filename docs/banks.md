# Banks

How Zeni reaches the banks, how to set it up on a Supabase project, and what
each bank actually returns (milestone 2 check).

## How it works

```
app ──► bank-institutions / bank-link ──► Enable Banking /auth ──► bank consent page
bank ──► https://zeni-83bc3.web.app[/dev]/bank/return?code&state  (App Link)
app ──► bank-complete ──► POST /sessions, accounts stored, first sync (longest history)
pg_cron 04:00 UTC ──► bank-sync (x-cron-secret) ──► balances + transactions
app (pull to refresh) ──► bank-sync (user JWT)
```

- Provider code: `supabase/functions/_shared/bank/` (`BankDataProvider`,
  `EnableBankingProvider`). No provider type leaves the adapter.
- The provider session id is stored in Vault
  (`private.bank_connection_sessions`), never in a table the app can read, and
  never in the logs: a failed revoke is logged by its error code
  (`consent.ts`), not by its text, which quotes the address of the request.
- `bank-complete` only keeps a session of the bank that the consumed request
  asked for (`redeemCode`): a code issued for another bank is refused and its
  session closed. A session that cannot be saved is closed too.
- A code is bound to its request: `bank-link` sends the state as `psu_id`, the
  provider answers with its hash (`psu_id_hash`), stored with the request
  (`session_mark`), and `bank-complete` refuses a session that does not carry
  the same one. A request without a mark, from a provider that gives none, is
  only checked by its bank.
- A revoke that fails keeps the session handle in Vault, listed in
  `private.bank_sessions_to_close` (`service_role` only). `bank-sync` tries
  again every night: seven times, twelve hours apart at least, then the handle
  is forgotten and the consent ends by itself.
- Many banks allow four data fetches a day without the user (PSD2
  unattended access). Only the nightly job is unattended: it is limited to
  four runs per connection per UTC day (`bank_begin_sync`). Syncs the user
  starts (link, pull to refresh) send the PSU headers (`psu.ts`: client IP,
  user agent...) so the bank does not count them; if a bank needs headers we
  cannot give (`PSU_HEADER_NOT_PROVIDED`), the fetch is retried unattended.
  `attended` in the sync report says which one the bank saw.
- Each sync stores a report in `bank_sync_runs.report`: balance types,
  chosen balance, number of transactions, pending ones, oldest and newest
  dates, and, right after a consent, the cash account type and product.
- The balance shown is the first available of `CLBD, ITBD, XPCD, ITAV, CLAV,
  …` (`BALANCE_PRIORITY` in `mapping.ts`). Adjust it if a bank's figure
  differs from its own app.
- When the bank also gives an expected balance (`XPCD`: booked plus the
  day's and not yet booked operations), it is stored next to the booked one
  and shown under it as "Upcoming", for accounts, groups and the net worth.

## Setting up a Supabase project

Never commit any of these values. Set them in the Supabase dashboard
(*Edge Functions → Secrets*) or with `supabase secrets set`.

| Edge Function secret | Value |
| --- | --- |
| `ENABLE_BANKING_APP_ID` | Application id from the Enable Banking control panel |
| `ENABLE_BANKING_PRIVATE_KEY` | Content of the application's `.pem` private key |
| `BANK_REDIRECT_URL` | `https://zeni-83bc3.web.app/dev/bank/return` (dev) or `…/bank/return` (prod) |
| `BANK_SYNC_CRON_SECRET` | Random string, also stored in Vault (below) |

Vault secrets read by the daily job (SQL editor):

```sql
select vault.create_secret('https://<ref>.supabase.co', 'project_url');
select vault.create_secret('<same random string>', 'bank_sync_cron_secret');
```

The Enable Banking application must list the same redirect URL. Sandbox
applications only reach mock banks; real banks need a *Production*
application, active in restricted mode once your own accounts are linked to
it in the control panel (free, limited to those accounts).

Deploy: `supabase db push --remote --skip-vault --yes` (with `--dry-run`
first), then `supabase functions deploy --remote=<ref>` (`--use-api` on a
machine without Docker; config in
`supabase/config.jsonc`: the functions verify callers themselves), then
`firebase deploy --only hosting` from `hosting/`.

App Links: `hosting/public/.well-known/assetlinks.json` lists the SHA-256 of
every key that signs an installed build (PC debug key, CI key; the
`distribute` workflow prints the CI one).

## When a bank cannot be linked

Its website still gives the operations in a CSV file, often over several
years: "Import a file", in the options of any account, reads it and leaves out
what the account already has. See [app.md](app.md#files). When the access to
the bank comes back, what it gives takes over the imported operations and
keeps their categories.

## What each bank provides

Filled in from `bank_sync_runs.report` after linking the real accounts.

| Bank | Accounts returned | Kinds | Balance types | Balance matches the bank app | History on first link | Pending transactions | Stable transaction ids |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Boursorama | 2 current accounts (`CACC`, IBAN) + 3 cards (`CARD`, no IBAN) | checking; cards hidden | `CLBD`, `XPCD` (cards: `OTHR`) | yes | ~24 months (Dec 2024) | none | yes (all) |
| Crédit Agricole (Provence Côtes d'Azur) | 1 current account (`CACC`, IBAN) | checking | `CLBD` | yes | ~13 months (Nov 2025) | none | yes (all) |
| BNP Paribas | 1 current account (`CACC`, IBAN) | checking | `CLBD`, `XPCD` | booked yes; the day's operations only in `XPCD` | ~12 months (Dec 2025) | none | yes (all) |

Notes:

- No bank returned savings accounts (Livret A, LDDS...): PSD2 only covers
  payment accounts. They, life insurance and PEA are kept as manual accounts.
- Boursorama reports its accounts in currency `XXX` (none). No currency is
  ever assumed: an account takes the currency of its balance, else the one
  shared by all its fetched transactions; until then it stays unknown and is
  neither shown nor counted.
- Boursorama exposes each payment card as an account (cash account type
  `CARD`). Cards are stored with `is_card` for their transactions (detail of
  deferred-debit payments) and shown nowhere as accounts: not in the list,
  the net worth, the filters nor the number of accounts, and they have no
  page. An operation paid by card names its bank. PSD2 gives no link between a
  card and its current account.
- Bank apps can claim the bank's web links (Android App Links) and take
  over the consent page. Some finish the consent (Crédit Agricole), others
  close without finishing (Boursorama). Zeni runs the provider's pages in a
  web view and asks, before each consent, where to approve the access:
  - bank app: the first page outside the provider's host goes to Android,
    which opens it in the app claiming it (or the browser). The waiting
    screen offers to open the same page in the browser if the app fails;
  - browser: the page goes to the default browser explicitly, so no app can
    take it over. Android only shows Zeni the apps its manifest `<queries>`
    list, so the claiming app is usually unseen; when it is seen, Zeni names
    it with a shortcut to its "Open by default" settings.
- Boursorama: its strong authentication times
  out now and then ("service momentanément indisponible"): retry.
