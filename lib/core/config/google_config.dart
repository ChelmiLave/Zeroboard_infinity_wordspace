/// OAuth client ID of type "Web application" created in Google Cloud Console.
/// On Android `google_sign_in` needs it as `serverClientId`; it is not a
/// secret. Override at build time with
/// `--dart-define=ZB_GOOGLE_SERVER_CLIENT_ID=...`.
const String googleServerClientId = String.fromEnvironment(
  'ZB_GOOGLE_SERVER_CLIENT_ID',
  defaultValue:
      '252878350872-8ejs95e40pchgaf3fnmv873qd8ec6r61.apps.googleusercontent.com',
);

/// Hidden, app-private folder of the user's Drive: other apps and the user's
/// own files stay out of reach.
const String driveAppDataScope = 'https://www.googleapis.com/auth/drive.appdata';
