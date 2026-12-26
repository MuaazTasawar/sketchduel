import 'package:sketchduel_app/core/constants/app_constants.dart';
import 'package:sketchduel_app/core/utils/supabase_client.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Signing up, in and out. Failures are [ApiException]s with a message for the player.
class AuthRepository {
  AuthRepository({ApiDatasource? publicApi, ApiDatasource? api})
    : _public = publicApi ?? ApiDatasource(),
      _api =
          api ?? ApiDatasource(tokenProvider: SupabaseClientHelper.accessToken);

  final ApiDatasource _public; // register works without a token
  final ApiDatasource _api;

  /// Returns true when the player has to confirm the e-mail address before signing in.
  Future<bool> register({
    required String email,
    required String password,
    required String username,
  }) async {
    final data = await _public.post(AppConstants.registerEndpoint, {
      'email': email.trim(),
      'password': password,
      'username': username.trim(),
    });
    return data['email_confirmation_required'] == true;
  }

  Future<void> signIn({required String email, required String password}) async {
    try {
      await SupabaseClientHelper.client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
    } on AuthException catch (error) {
      throw ApiException(
        int.tryParse(error.statusCode ?? '') ?? 0,
        signInMessage(error),
      );
    } catch (_) {
      throw const ApiException(0, unreachable);
    }
  }

  Future<void> signOut() => SupabaseClientHelper.signOut();

  /// Deletes the account for good, then forgets the local session.
  Future<void> deleteAccount() async {
    await _api.delete(AppConstants.accountEndpoint);
    try {
      await SupabaseClientHelper.signOut();
    } on AuthException catch (_) {
      // The server no longer knows this session; the local one is gone, which is what we want.
    }
  }

  static const unreachable =
      'Cannot reach the server. Check your connection and try again.';

  static String signInMessage(AuthException error) {
    if (error is AuthRetryableFetchException) return unreachable;
    return switch (error.code) {
      'invalid_credentials' => 'Wrong email or password.',
      'email_not_confirmed' =>
        'Please confirm your email first. Check your inbox.',
      'over_request_rate_limit' => 'Too many attempts. Please wait a moment.',
      _ => 'Could not log in. Please try again.',
    };
  }
}
