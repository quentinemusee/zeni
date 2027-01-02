# To do on the owner's side

What Claude cannot do in the owner's place. Kept up to date at each
milestone; tick or delete a line once it is done.

Last update: 2 January 2027.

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
- [ ] With a second phone, in a shared space: change a limit ("Sent to the
  other members"), see the request under "Waiting for everyone's agreement" in
  the Budget tab and in "To do" on the home page, then delete an expense of the
  group: the answer is fast and no empty menu stays.
- [ ] Net worth with two currencies: the total is converted at the rate of the
  day of the ECB.
- [ ] The widget of the home screen: its main amount is the one of the app.
- [ ] In airplane mode, share an expense and note a repayment, then turn the
  network back on: both are saved, once.

## Once development is finished

- [ ] The official Claude Security scan, on the whole repository at medium
  effort. It is long and costs many tokens, so only you can start it, by typing:
  `/claude-security scan the whole repository at medium effort, I know it is long and costs many tokens`.

## Later

- [ ] **Reloading, with the redesign**: let the user reach everything while
  the accounts reload, and say clearly that it is going on, for instance with
  a message laid over the bottom of the screen. To discuss with the designer
  of the new look.

- [ ] **Instant changes, the rest**: sorting, splitting, sharing, repaying,
  noting a balance and the categories no longer wait for the server. Limits,
  yearly expenses, goals and the settings of a group still do: their figures
  and their votes are computed by the server, each needs its own way of
  showing a change that is not saved yet.

- [ ] **iOS**, and signing in with Apple with it: needs a Mac and an Apple
  developer account; not possible from this PC.
- [ ] **Production project**: create the production Supabase project, then
  `app/config/prod.json` from `prod.json.example`, and add the prod package to
  `hosting/public/.well-known/assetlinks.json`.
