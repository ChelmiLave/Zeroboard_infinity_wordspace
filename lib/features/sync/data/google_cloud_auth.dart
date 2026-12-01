import 'package:google_sign_in/google_sign_in.dart';
import 'package:zeroboard/core/config/google_config.dart';
import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/sync/domain/sync_models.dart';
import 'package:zeroboard/features/sync/domain/sync_ports.dart';

/// [CloudAuth] backed by Google Sign-In. Only the `drive.appdata` scope is
/// requested, so ZeroBoard never sees the user's other Drive files.
class GoogleCloudAuth implements CloudAuth {
  /// Creates the auth; [serverClientId] is the Web OAuth client ID.
  GoogleCloudAuth({this.serverClientId = googleServerClientId});

  /// Web OAuth client ID (needed by Google Sign-In on Android).
  final String serverClientId;

  static const List<String> _scopes = [driveAppDataScope];

  bool _initialized = false;
  GoogleSignInAccount? _account;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(serverClientId: serverClientId);
    _initialized = true;
  }

  SyncAccount _toAccount(GoogleSignInAccount a) =>
      SyncAccount(email: a.email, displayName: a.displayName);

  @override
  Future<Result<SyncAccount?>> restore() async {
    try {
      await _ensureInitialized();
      final pending = GoogleSignIn.instance.attemptLightweightAuthentication();
      final account = pending == null ? null : await pending;
      _account = account;
      return Ok(account == null ? null : _toAccount(account));
    } on GoogleSignInException {
      // No previous session is a normal state, not an error.
      return const Ok(null);
    } on Exception {
      return const Err(SyncFailure('sync_auth'));
    }
  }

  @override
  Future<Result<SyncAccount>> signIn() async {
    try {
      await _ensureInitialized();
      final account = await GoogleSignIn.instance.authenticate(scopeHint: _scopes);
      _account = account;
      // Ask for the Drive scope now so the first sync does not interrupt.
      final client = account.authorizationClient;
      await client.authorizationForScopes(_scopes) ?? await client.authorizeScopes(_scopes);
      return Ok(_toAccount(account));
    } on GoogleSignInException catch (e) {
      return Err(SyncFailure(
        e.code == GoogleSignInExceptionCode.canceled ? 'sync_cancelled' : 'sync_auth',
      ));
    } on Exception {
      return const Err(SyncFailure('sync_auth'));
    }
  }

  @override
  Future<Result<void>> signOut() async {
    try {
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
      _account = null;
      return const Ok(null);
    } on Exception {
      return const Err(SyncFailure('sync_auth'));
    }
  }

  @override
  Future<Result<String>> accessToken() async {
    final account = _account;
    if (account == null) return const Err(SyncFailure('sync_not_signed_in'));
    try {
      final client = account.authorizationClient;
      final auth =
          await client.authorizationForScopes(_scopes) ?? await client.authorizeScopes(_scopes);
      return Ok(auth.accessToken);
    } on Exception {
      return const Err(SyncFailure('sync_auth'));
    }
  }
}
