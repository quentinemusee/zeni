# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 30 December 2026.

## Blocking a feature

- [ ] **A mail server of your own (SMTP)**, before the testers can create an
  account by email: the one built into Supabase only writes to the members of
  the project's team, a few mails per hour. Until then, everyone else reads
  "The mail could not be sent" and has to use Google.
  1. During the tests, without a domain name: create a Gmail address only for
     Zeni, turn on its two-step verification, then create an app password at
     <https://myaccount.google.com/apppasswords>. Host `smtp.gmail.com`, port
     `587`, user name: that address, password: the app password.
     For a real product: a mail service (Resend, Brevo, Postmark…) and a domain
     name that is yours.
  2. Open <https://supabase.com/dashboard>, then the project `zeni-dev`, then
     *Authentication*, *Emails*, *SMTP Settings*, and turn *Enable custom
     SMTP* on.
  3. Type those four yourself, with the address and the name of the sender,
     then save. Never give them to Claude nor put them in the repository.
  4. In *Authentication*, *Rate Limits*, raise the number of mails per hour.
- [ ] **Sign-in by email and password**: set the Supabase project. The
  migration and the pages of the links are already online.
  1. Open <https://supabase.com/dashboard>, then the project `zeni-dev`.
  2. In the menu on the left, open *Authentication*, then *Sign In /
     Providers*, then *Email*.
  3. Turn *Confirm email* on. Without it, anyone can open an account with the
     address of someone else.
  4. Set *Minimum password length* to `10`, then *Save*.
  5. Still under *Authentication*, open *URL Configuration*.
  6. Set *Site URL* to `https://zeni-83bc3.web.app`: a link that is not in
     the list leads there.
  7. Under *Redirect URLs*, choose *Add URL* and add these two, exactly as
     they are, then save:
     - `https://zeni-83bc3.web.app/dev/auth/confirm`
     - `https://zeni-83bc3.web.app/dev/auth/reset`
  8. Try it on the phone with a real address: create an account, open the
     link of the mail, choose a password, sign out, then "Forgot password?".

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
