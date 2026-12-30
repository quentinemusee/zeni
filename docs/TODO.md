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

## To decide

- [ ] `.mcp.json` (the supabase and firebase MCP servers were added) and the
  `.claude/` folder are changed locally: commit them or add them to
  `.gitignore`.
- [ ] The official Claude Security scan: to launch yourself, since it asks for
  an explicit agreement on its time and token cost. Example:
  `/claude-security scan the whole repository, I know it is long and costs many tokens`.
- [ ] Sign-up by email and password: check in the Supabase console
  (Authentication, Providers) whether it is open on `zeni-dev` beside Google,
  and close it if it is not wanted.

## Decided by default, say so if you want otherwise

- [ ] **Several currencies**: built without conversion. Each space has a main
  currency (the one of most current accounts, changeable); budgets and the
  ring are in it; every total is given per currency; what is in another
  currency is shown as "not counted" instead of being left out silently. A
  transfer between two currencies is only paired by hand. A converted net
  worth at the daily rate of the ECB can come later if wanted.

## For the coming milestones

- [ ] **Other sign-in methods**: choose which ones (email, Apple…), then set
  Auth and the SMTP of the remote project (credentials to type yourself).
- [ ] **iOS**: needs a Mac and an Apple developer account; not possible from
  this PC.
- [ ] **Production project**: create the production Supabase project, then
  `app/config/prod.json` from `prod.json.example`, and add the prod package to
  `hosting/public/.well-known/assetlinks.json`.
