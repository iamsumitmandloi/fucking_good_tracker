import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// Firebase options for `starting-again-tracker` (Web, Android, iOS).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDdAUUsa8BZIR9ixiy5W2X5oeSgLvy4S6w',
    appId: '1:282380210680:web:cd724a36fe9f99fa22060d',
    messagingSenderId: '282380210680',
    projectId: 'starting-again-tracker',
    authDomain: 'starting-again-tracker.firebaseapp.com',
    storageBucket: 'starting-again-tracker.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyADkNwVWxIEPKKWvqj9CHj3dUHG79kgQxQ',
    appId: '1:282380210680:android:5093171aba9383cb22060d',
    messagingSenderId: '282380210680',
    projectId: 'starting-again-tracker',
    storageBucket: 'starting-again-tracker.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDIWAEekVkX-hw-_iu1veMhBp264E7gsZE',
    appId: '1:282380210680:ios:aad6f6edbfb55cdb22060d',
    messagingSenderId: '282380210680',
    projectId: 'starting-again-tracker',
    storageBucket: 'starting-again-tracker.firebasestorage.app',
    iosBundleId: 'com.sumitmandloi.startingAgain',
  );
}
