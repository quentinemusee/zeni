# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 31 December 2026.

## Blocking a feature

- [ ] **Sign-in by email and password**: the mail server is set. Remaining on
  the Supabase project `zeni-dev` (<https://supabase.com/dashboard>), in
  *Authentication*:
  1. *Sign In / Providers*, *Email*: *Confirm email* stays on, and *Minimum
     password length* is `10`.
  2. *URL Configuration*: *Site URL* is `https://zeni-83bc3.web.app`, and
     *Redirect URLs* holds these two, exactly as they are:
     - `https://zeni-83bc3.web.app/dev/auth/confirm`
     - `https://zeni-83bc3.web.app/dev/auth/reset`
  3. *Rate Limits*: raise the number of mails per hour.
  4. Try it on the phone with a real address: create an account, open the link
     of the mail, choose a password, sign out, then "Forgot password?".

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

- [ ] **iOS**, and signing in with Apple with it: needs a Mac and an Apple
  developer account; not possible from this PC.
- [ ] **Production project**: create the production Supabase project, then
  `app/config/prod.json` from `prod.json.example`, and add the prod package to
  `hosting/public/.well-known/assetlinks.json`.
