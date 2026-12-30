-- No password outlives the confirmation of its address.
--
-- Supabase Auth keeps the first password given to an address that is not
-- confirmed yet: whoever signs up with the address of someone else would know
-- the password of the account once its owner has confirmed it, by the link of
-- a mail or by signing in with Google. Only a password chosen after the
-- address was proven counts, so the confirmation forgets the one before. The
-- app then asks for a password on the page the link leads to.
--
-- An account created in the dashboard with "Auto Confirm User" is confirmed
-- the same way: it needs "Forgot password?" too.

create function private.forget_unproven_password()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.encrypted_password := null;
  return new;
end;
$$;

comment on function private.forget_unproven_password() is
  'Forgets the password given before the address of the account was confirmed.';

revoke execute on function private.forget_unproven_password()
  from public, anon, authenticated;

create trigger on_auth_user_confirmed
before update on auth.users
for each row
when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
execute function private.forget_unproven_password();
