# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 30 December 2026.

## To try on a real phone

- [ ] Receive a real notification (the secret `FCM_SERVICE_ACCOUNT` is set).
- [ ] Import the real CSV file of a bank (Boursorama, Crédit Agricole, BNP) and
  check the lines it gives.
- [ ] Open "Month after month" from the Budget tab with real accounts. After
  adding an account in use, the tab says which one it waits for.
- [ ] Reconnect one bank. The code the bank returns is now bound to its request,
  as the documentation of Enable Banking describes, which could not be tried
  without a real bank. If the bank is refused, tell Claude: the accounts already
  linked keep working meanwhile.
- [ ] In airplane mode, share an expense and note a repayment, then turn the
  network back on: both are saved, once.

## Once development is finished

- [ ] The official Claude Security scan, on the whole repository at medium
  effort. It is long and costs many tokens, so only you can start it, by typing:
  `/claude-security scan the whole repository at medium effort, I know it is long and costs many tokens`.

## Later

- [ ] **Sign-in by email and password**: written, set aside in the draft pull
  request 53, because it needs a mail server (SMTP) for the links it sends.
  Until then, turn *Authentication*, *Sign In / Providers*, *Email* off on
  `zeni-dev`. The steps to set it up are in `docs/TODO.md` of that branch.
- [ ] **iOS**, and signing in with Apple with it: needs a Mac and an Apple
  developer account; not possible from this PC.
- [ ] **Production project**: create the production Supabase project, then
  `app/config/prod.json` from `prod.json.example`, and add the prod package to
  `hosting/public/.well-known/assetlinks.json`.
