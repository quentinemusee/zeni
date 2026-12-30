/// What the link of a mail is for.
enum AuthLink {
  /// Confirms the address of a new account, whose password is then chosen.
  confirm,

  /// Lets the owner of an account choose a new password.
  reset;

  /// The path of the page the link leads to, in the app as on the website;
  /// the [dev] flavor has its own, as it has its own app.
  String path({required bool dev}) => '${dev ? '/dev' : ''}/auth/$name';
}
