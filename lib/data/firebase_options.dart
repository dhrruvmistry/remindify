import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Which Firebase project holds the accounts. These values identify the project and aren't secret;
/// `firestore.rules` is what protects people's reminders.
abstract final class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      _ => throw UnsupportedError('Accounts are set up for iPhone, Android and web only.'),
    };
  }

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyDeL-CZSNeXUPB282wdLJUjGESI15qZxZo',
    appId: '1:827545996611:ios:099183feb9bcc1c4eab3f6',
    messagingSenderId: '827545996611',
    projectId: 'remindify-7159',
    storageBucket: 'remindify-7159.firebasestorage.app',
    iosBundleId: 'com.Remindify.app',
  );

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyA9gZFo18G-jxsm1ooPGeCstbcNwIu_wv4',
    appId: '1:827545996611:android:6b1ab5797b516f04eab3f6',
    messagingSenderId: '827545996611',
    projectId: 'remindify-7159',
    storageBucket: 'remindify-7159.firebasestorage.app',
  );

  static const web = FirebaseOptions(
    apiKey: 'AIzaSyDXmFEQhdphUbJZNxdlQgGlT_Wug_xQKbY',
    appId: '1:827545996611:web:2bd74259dad3c1ceeab3f6',
    messagingSenderId: '827545996611',
    projectId: 'remindify-7159',
    storageBucket: 'remindify-7159.firebasestorage.app',
    authDomain: 'remindify-7159.firebaseapp.com',
  );
}
