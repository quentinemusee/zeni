# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 31 December 2026.

## Blocking a feature

- [ ] **The code in the mails**: the app asks for the code of the mail, so
  each of the two mails must show it. On the Supabase project `zeni-dev`
  (<https://supabase.com/dashboard>), open *Authentication*, *Emails*,
  *Templates*. The texts are those of the product, in French.
  1. Open *Confirm signup*. Subject: `Votre code Zeni`. Replace the body with:

     ```html
     <h2>Bienvenue dans Zeni</h2>
     <p>Votre code :</p>
     <p style="font-size:28px;letter-spacing:4px"><strong>{{ .Token }}</strong></p>
     <p>Tapez-le dans Zeni pour confirmer votre adresse.</p>
     <p>Sur le téléphone où Zeni est installée, vous pouvez aussi
     <a href="{{ .ConfirmationURL }}">ouvrir ce lien</a>.</p>
     <p>Vous n'avez rien demandé ? Ignorez cet e-mail.</p>
     ```

  2. Save, then open *Reset password*. Subject: `Votre code Zeni`. Body:

     ```html
     <h2>Nouveau mot de passe Zeni</h2>
     <p>Votre code :</p>
     <p style="font-size:28px;letter-spacing:4px"><strong>{{ .Token }}</strong></p>
     <p>Tapez-le dans Zeni pour choisir votre mot de passe.</p>
     <p>Sur le téléphone où Zeni est installée, vous pouvez aussi
     <a href="{{ .ConfirmationURL }}">ouvrir ce lien</a>.</p>
     <p>Vous n'avez rien demandé ? Ignorez cet e-mail : votre mot de passe
     ne change pas.</p>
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
