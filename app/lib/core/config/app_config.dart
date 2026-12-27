/// Build-time configuration, injected with
/// `--dart-define-from-file=config/<flavor>.json`.
///
/// Every value here is public (it ships inside the APK): never put a secret
/// such as the Supabase `service_role` key in these files.
abstract final class AppConfig {
  /// `dev` or `prod`.
  static const flavor = String.fromEnvironment('FLAVOR', defaultValue: 'dev');

  /// The Supabase project URL.
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// The Supabase publishable (anon) key.
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// The OAuth client id of type "Web application" registered in Google Cloud
  /// and configured in the Supabase Google provider.
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  /// The host of the web pages: the App Links, the privacy policy and the
  /// terms of use.
  static const website = 'zeni-83bc3.web.app';

  /// The page of the privacy policy.
  static final Uri privacyPage = Uri.https(website, 'privacy');

  /// The page of the terms of use.
  static final Uri termsPage = Uri.https(website, 'terms');

  /// Whether this build talks to the test backend.
  static bool get isDev => flavor == 'dev';
}
