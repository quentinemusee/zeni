# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 1 January 2027.

## Blocking a feature

- [ ] **The code in the mails**: the app asks for the code of the mail, so
  each of the two mails must show it. On the Supabase project `zeni-dev`
  (<https://supabase.com/dashboard>), open *Authentication*, *Emails*,
  *Templates*. The mails are in English.
  1. Open *Confirm signup*. Subject: `Your Zeni code`. Replace the body with:

     ```html
     <h2>Welcome to Zeni</h2>
     <p>Your code:</p>
     <p style="font-size:28px;letter-spacing:4px"><strong>{{ .Token }}</strong></p>
     <p>Type it in Zeni to confirm your address.</p>
     <p>On the phone where Zeni is installed, you can also
     <a href="{{ .ConfirmationURL }}">open this link</a>.</p>
     <p>Didn't ask for this? Ignore this email.</p>
     ```

  2. Save, then open *Reset password*. Subject: `Your Zeni code`. Body:

     ```html
     <h2>New Zeni password</h2>
     <p>Your code:</p>
     <p style="font-size:28px;letter-spacing:4px"><strong>{{ .Token }}</strong></p>
     <p>Type it in Zeni to choose your password.</p>
     <p>On the phone where Zeni is installed, you can also
     <a href="{{ .ConfirmationURL }}">open this link</a>.</p>
     <p>Didn't ask for this? Ignore this email: your password does not
     change.</p>
     ```

  3. Save. In *Sign In / Providers*, *Email*, set *Email OTP Length* to `8`:
     a longer code is harder to guess. The app takes 6 to 10 digits.
  4. Try it: create an account on the phone, read the mail on a computer,
     type the code in the app, choose a password. Then "Forgot password?".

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
