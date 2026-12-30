# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 30 December 2026.

## Blocking a feature

- [ ] **Push notifications**: create the key of the Firebase service account
  and set it as the secret `FCM_SERVICE_ACCOUNT` on the `zeni-dev` project.
  Without it no notification is sent. Steps: `docs/notifications.md`.
- [ ] **A mail server of your own (SMTP)**, before the testers can create an
  account by email: the one built into Supabase only writes to the members of
  the project's team, a few mails per hour. Until then, everyone else reads
  "The mail could not be sent" and has to use Google.
  1. Open an account at a mail service (Resend, Brevo, Postmark…) and follow
     its steps to prove that a domain name is yours.
  2. Copy the host, the port, the user name and the password it gives.
  3. Open <https://supabase.com/dashboard>, then the project `zeni-dev`, then
     *Authentication*, *Emails*, *SMTP Settings*, and turn *Enable custom
     SMTP* on.
  4. Type those four yourself, with the address and the name of the sender,
     then save. Never give them to Claude nor put them in the repository.
  5. In *Authentication*, *Rate Limits*, raise the number of mails per hour.
- [ ] **Sign-in by email and password**: set the Supabase project, in this
  order, before the testers get the version that has it.
  1. The migration `20261231130000_confirmed_passwords.sql` must be on the
     server before that version: ask Claude to deploy it. Without it, someone
     who signs up first with the address of another person keeps a password
     that opens their account.
  2. Open <https://supabase.com/dashboard>, then the project `zeni-dev`.
  3. In the menu on the left, open *Authentication*, then *Sign In /
     Providers*, then *Email*.
  4. Turn *Confirm email* on. Without it, anyone can open an account with the
     address of someone else.
  5. Set *Minimum password length* to `10`, then *Save*.
  6. Still under *Authentication*, open *URL Configuration*.
  7. Under *Redirect URLs*, choose *Add URL* and add these two, exactly as
     they are, then save:
     - `https://zeni-83bc3.web.app/dev/auth/confirm`
     - `https://zeni-83bc3.web.app/dev/auth/reset`
  8. Set *Site URL* to `https://zeni-83bc3.web.app`: a link that is not in
     the list leads there.
  9. The pages of those links must be online: ask Claude to deploy Hosting, or
     run `npx firebase-tools deploy --only hosting` from `hosting/`.
  10. Try it on the phone with a real address: create an account, open the
      link of the mail, choose a password, sign out, then "Forgot password?".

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

## For the coming milestones

- [ ] **iOS**, and Sign in with Apple with it: needs a Mac and an Apple
  developer account; not possible from this PC.
- [ ] **Production project**: create the production Supabase project, then
  `app/config/prod.json` from `prod.json.example`, and add the prod package to
  `hosting/public/.well-known/assetlinks.json`.
