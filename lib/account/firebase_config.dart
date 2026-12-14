import 'package:firebase_core/firebase_core.dart';

/// The Firebase project MijWiz signs in to. The build fills these in from the
/// project's settings file (kept as a GitHub Actions secret, not in the code);
/// a build without them simply has no account features.
class FirebaseConfig {
  static const apiKey = String.fromEnvironment('FB_API_KEY');
  static const appId = String.fromEnvironment('FB_APP_ID');
  static const projectId = String.fromEnvironment('FB_PROJECT_ID');
  static const senderId = String.fromEnvironment('FB_SENDER_ID');
  static const bucket = String.fromEnvironment('FB_BUCKET');

  /// Google's "web" client of the project: Google sign-in needs it to hand
  /// Firebase a token.
  static const webClientId = String.fromEnvironment('FB_WEB_CLIENT_ID');

  static bool get ready => apiKey.isNotEmpty && appId.isNotEmpty && projectId.isNotEmpty && webClientId.isNotEmpty;

  static FirebaseOptions get options => FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
        storageBucket: bucket.isEmpty ? null : bucket,
      );
}
