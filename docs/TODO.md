# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 30 December 2026.

## Blocking a feature

- [ ] **Push notifications**: create the key of the Firebase service account
  and set it as the secret `FCM_SERVICE_ACCOUNT` on the `zeni-dev` project.
  Without it no notification is sent. Steps: `docs/notifications.md`.

## To try on a real phone

- [ ] Import the real CSV file of a bank (Boursorama, Crédit Agricole, BNP) and
  check the lines it gives.
- [ ] Open "Month after month" from the Budget tab with real accounts. Known
  limit: the page disappears for about three months after an account is added.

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
