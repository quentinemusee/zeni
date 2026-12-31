# Notifications

How Zeni tells its users that something happened, how to set the pushes up on
a Supabase project, and how to test them.

## How it works

```
bank-sync / bank-complete ──► evaluate_alerts ──► public.notifications ──► push
change in a shared space ──► triggers ──► public.notifications ──► pg_net ──► notify ──► push
pg_cron 07:00 UTC ──► reminders, purge ──► pg_net ──► notify ──► push

push ──► claim_notifications ──► FCM ──► the phones of the user
app  ──► public.notifications (select, Realtime): the inbox
```

- `public.notifications` is the inbox of the app and the outbox of the pushes:
  without Firebase, or when a push is lost, the notification is still in the
  app. Amounts are cents in the payload; the texts of the pushes are written
  in `supabase/functions/_shared/notifications/texts.ts`, in the language of
  each phone.
- A sync first answers the app, then evaluates its alerts in the background
  (`raiseAlerts`), once for all the banks it reached. A failure there is
  logged and never fails the sync. Evaluating twice tells nothing twice.
- Budgets are computed as each member (`private.budget_progress_as`): row
  level security applies, so a member gets the percentage their app shows and
  nothing from an account they can't see.
- The nightly sync writes its alerts but does not push them: they leave with
  the reminders of the morning, or with the first push before that.
- A notification is claimed before it is sent, so two runs never send it
  twice; a push that fails is not tried again. Only what is unread and less
  than 24 hours old is pushed.
- A run claims twenty notifications at a time and sends for a minute: past
  it, it gives back those it has not started (`release_notifications`) and
  the next run takes them. A user keeps ten phones, the ones seen last.
- The requests of one member ring the phone of another ten times an hour at
  most (`private.request_push_counts`). Past that, the notification is only in
  the inbox, and the request waits in the app as ever.
- A push about a transaction is not sent once its account is hidden from the
  person it was written for.
- With *discreet notifications*, a push holds no amount, not even those the
  banks write in their labels.
- The `data` of a push are `notification_id`, `kind` and `space_id` (left out
  when the notification is about no space). The Android channel is `alerts`,
  which the app creates.
- FCM is given what `register_device` received: the Firebase installation id
  of the app (`fid`), which replaces the registration tokens Google retires.
  Phones FCM no longer knows are deleted. Logs hold error codes only.

| Kind | Written | At most once per user and |
| --- | --- | --- |
| `budget_threshold` | after a sync: the highest threshold just reached | budget, threshold, month |
| `large_expense` | after a sync: a booked expense at or above the user's limit, except in the first import of a bank | transaction |
| `new_subscription` | after a sync: a recurring expense that just appeared, which takes three monthly payments | series |
| `consent_expiring` | by the job of the morning, the last 7 days of a consent | bank, day |
| `contribution_missing` | by the job of the morning, to the member whose transfer to the joint account did not come two working days after it was expected | space, month |
| `month_ended` | by the job of the morning, to each member of a space whose budget month ended in the last three days, if money came in or went out | space, month |
| `change_request` | as long as a request waits for the member's answer | request |
| `change_applied` | when a change did without a member who trusts all | request |

A kind turned off in `notification_settings` is not written at all. An unread
request or reminder that no longer makes sense is deleted; the rest is purged
after 90 days.

## On the phone

- `Pushes.kt` talks to the Firebase SDK, and `lib/core/platform/pushes.dart`
  to `Pushes.kt`. The app does without the `firebase_messaging` plugin, which
  writes the last notifications in clear in the preferences of the app and
  leaves them there after a sign-out.
- Firebase knows nothing of a phone until its user is signed in and lets the
  notifications show, or agrees to send the [crash reports](app.md#crash-reports):
  nothing registers by itself (`auto_init` is off in the manifest). `PhoneAlerts` then registers it, tells the server the address and
  the language, and undoes both when the user signs out or turns the
  notifications off in Android. What fails without a network is tried again
  when it comes back, at the next sync and at the next launch. Who signs out
  without a network may never open the app again: `ForgetPhone.kt`, a job of
  Android that waits for a network, then has Firebase forget the phone
  without the app. The row of the server stays until then, and after: it needs
  the session that is gone, and nothing shows on the phone any more. A phone
  restarted before it found a network loses the job, not the retry at the next
  launch.
- The permission is asked where it makes sense: a tile of the first screen
  offers it once, and the alerts page as long as the notifications are off.
  When Android does not ask any more, both open its settings.
- Android shows what arrives while the app is closed or behind. In front, the
  app shows nothing more: Realtime starts a sync and the bell counts.
- A tap opens the activity page, which opens the notification as a tap on its
  line would, once the sync that brings it is over. It waits behind the lock,
  and for a user who has to sign in first.
- The Firebase values of the dev flavor are in
  `app/android/app/src/dev/res/values/firebase.xml`: they are public, every
  APK holds them. The prod flavor has none yet and does without pushes; it
  needs its own Android app in the Firebase console, and the same file in
  `src/prod`.

## Setting up a Supabase project

Never commit any of these values. Without them nothing is pushed and nothing
fails.

| Edge Function secret | Value |
| --- | --- |
| `FCM_SERVICE_ACCOUNT` | Content of the JSON key of a Google service account (below) |
| `BANK_SYNC_CRON_SECRET` | The one of the daily sync, see `docs/banks.md` |

The database calls `notify` with the two Vault secrets of the daily sync,
`project_url` and `bank_sync_cron_secret`: nothing to add once the banks are
set up.

The service account belongs to the Firebase project of the app
(`zeni-83bc3`):

1. Google Cloud console, *IAM & Admin → Service accounts → Create service
   account*, with the single role *Firebase Cloud Messaging API Admin*
   (`roles/firebasecloudmessaging.admin`).
2. In this account, *Keys → Add key → Create new key → JSON*.
3. Paste the whole content of the file as `FCM_SERVICE_ACCOUNT` in the
   Supabase dashboard (*Edge Functions → Secrets*; a shell easily breaks a
   value of several lines), then delete the file.

The key offered by the Firebase console (*Project settings → Service
accounts*) works too, but gives access to the whole Firebase project.

Deploy the database first, the functions call its new RPCs:
`supabase db push --remote --skip-vault --yes` (with `--dry-run` first), then
`supabase functions deploy --remote=<ref>` (`--use-api` on a machine without
Docker), then the app. Alerts written
before `notify` exists are pushed later if they are less than a day old.

The migrations create the jobs (`select * from cron.job`):

| Job | Time | What it does |
| --- | --- | --- |
| `bank-sync-daily` | 04:00 UTC | syncs every bank, writes the alerts |
| `notify-daily` | 07:00 UTC, 8 or 9 in the morning in Paris | consent reminders, purge, pushes |
| `exchange-rates-daily` | 05:30 and 15:30 UTC | rates of the European Central Bank, for the converted net worth |

## Testing a push

1. Sign in on a phone, accept the notifications, and check in the SQL editor
   that it is known: `select user_id, locale, updated_at from private.devices`.
2. From another member's phone, change a budget of a shared space: the push
   arrives within seconds. With one phone, write a notification about your
   last transaction instead, and ask for the push:

   ```sql
   insert into public.notifications (user_id, space_id, kind, payload)
   select s.personal_owner_id, s.id, 'large_expense', jsonb_build_object(
     'transaction_id', t.id, 'account_id', a.id, 'label', t.raw_label,
     'amount_cents', t.amount_cents, 'currency', t.currency,
     'booked_on', t.booked_at)
   from public.transactions t
   join public.accounts a on a.id = t.account_id
   join public.spaces s on s.id = a.owner_space_id
   where s.personal_owner_id = '<user id>'
   order by t.booked_at desc
   limit 1
   on conflict (transaction_id, user_id, kind) do update
   set created_at = now(), read_at = null, pushed_at = null;

   select private.request_push();
   ```

3. Read the answer of `notify`:
   `select status_code, content, error_msg from net._http_response order by created desc limit 1`.
   - `{"sent":1,"failed":0}`: FCM has it. If nothing shows, look at the
     permission and at the `alerts` channel on the phone.
   - `{"sent":0,"failed":0}`: no secret, no phone, or nothing left to push.
   - `failed` above 0, or status 500: the reason is in the logs of `notify`.
     `SERVICE_DISABLED`: enable the *Firebase Cloud Messaging API* in Google
     Cloud. `IAM_PERMISSION_DENIED`: the role is missing. `SENDER_ID_MISMATCH`:
     the app and the service account belong to two Firebase projects.
   - No row: the Vault secrets are missing. Status 401: the two copies of the
     cron secret differ.

To try only what a tap opens, on a phone plugged to the computer (the ids are
those of `public.notifications`):

```sh
adb shell am start --es notification_id <id> \
  -n io.github.quentinemusee.zeni.dev/io.github.quentinemusee.zeni.MainActivity
```

Without a project, `node supabase/tests/local/run.mjs` runs the pgTAP tests of
the database (see `supabase/tests/local/README.md`), and `deno test` from
`supabase/functions/` those of the functions, with a fake FCM.
