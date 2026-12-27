import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../model/reminder.dart';
import 'firebase_options.dart';
import 'store.dart';

enum SyncState { off, working, synced, failed }

/// The optional account: backs up reminders and keeps phones in step.
class Cloud extends ChangeNotifier {
  Cloud(this.store);

  final Store store;
  StreamSubscription<Object?>? _listening;
  StreamSubscription<User?>? _signedIn;
  User? user;
  SyncState state = SyncState.off;

  Future<void> start() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      if (kDebugMode && const bool.fromEnvironment('EMULATOR')) {
        await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
        FirebaseFirestore.instance.useFirestoreEmulator('localhost', 8080);
      }
      _signedIn ??= FirebaseAuth.instance.authStateChanges().listen(_onUser);
      store.onLocalChange = _push;
    } catch (e) {
      // The app is complete without an account, so carry on.
      debugPrint('Accounts are unavailable: $e');
    }
  }

  CollectionReference<Map<String, dynamic>> get _reminders =>
      FirebaseFirestore.instance.collection('users').doc(user!.uid).collection('reminders');

  void _onUser(User? next) {
    if (next?.uid == user?.uid) return;
    user = next;
    _listening?.cancel();
    _listening = null;
    _set(next == null ? SyncState.off : SyncState.working);
    if (next == null) return;
    var first = true;
    // Without metadata changes, Firebase stays silent when the server confirms the saved copy was already right.
    _listening = _reminders.snapshots(includeMetadataChanges: true).listen((snapshot) {
      final remote = <Reminder>[];
      for (final change in snapshot.docChanges) {
        final data = change.doc.data();
        if (data == null || change.doc.metadata.hasPendingWrites) continue;
        try {
          remote.add(Reminder.fromJson(data));
        } catch (e) {
          debugPrint('Skipped an unreadable reminder: $e');
        }
      }
      final newer = store.merge(remote);
      // The phone's saved copy arrives first when offline. Wait for the real one before sending what it lacks.
      if (first && !snapshot.metadata.isFromCache) {
        first = false;
        final there = {for (final d in snapshot.docs) d.id};
        newer.addAll(store.all.where((r) => !there.contains(r.id)));
      }
      if (newer.isNotEmpty) _push(newer);
      if (!snapshot.metadata.isFromCache) _set(SyncState.synced);
    }, onError: (Object e) {
      debugPrint('Sync stopped: $e');
      _set(SyncState.failed);
    });
  }

  Future<void> _push(List<Reminder> changed) async {
    if (user == null) return;
    try {
      for (var i = 0; i < changed.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final r in changed.skip(i).take(400)) {
          batch.set(_reminders.doc(r.id), r.toJson());
        }
        await batch.commit();
      }
      _set(SyncState.synced);
    } catch (e) {
      debugPrint('Sending changes failed: $e');
      _set(SyncState.failed);
    }
  }

  void _set(SyncState next) {
    state = next;
    notifyListeners();
  }

  /// Each of these returns what went wrong in plain words, or null if it worked.
  Future<String?> signIn(String email, String password) =>
      _try(() => FirebaseAuth.instance.signInWithEmailAndPassword(email: email.trim(), password: password));

  Future<String?> signUp(String email, String password) =>
      _try(() => FirebaseAuth.instance.createUserWithEmailAndPassword(email: email.trim(), password: password));

  Future<String?> resetPassword(String email) => _try(() => FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim()));

  /// Whether everything on this phone has reached the account.
  Future<bool> get allSent async {
    if (state == SyncState.failed) return false;
    try {
      await FirebaseFirestore.instance.waitForPendingWrites().timeout(const Duration(seconds: 6));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Reminders leave this phone and stay in the account. [keep] leaves them here too, for when some couldn't be sent.
  Future<String?> signOut({required bool keep}) => _try(() async {
        await FirebaseAuth.instance.signOut();
        if (!keep) store.clear();
      });

  Future<String?> deleteAccount(String password) => _try(() async {
        final me = user!;
        await me.reauthenticateWithCredential(EmailAuthProvider.credential(email: me.email!, password: password));
        await _listening?.cancel();
        final docs = (await _reminders.get()).docs;
        for (var i = 0; i < docs.length; i += 400) {
          final batch = FirebaseFirestore.instance.batch();
          for (final d in docs.skip(i).take(400)) {
            batch.delete(d.reference);
          }
          await batch.commit();
        }
        await me.delete();
      });

  Future<String?> _try(Future<void> Function() work) async {
    try {
      await work();
      return null;
    } on FirebaseAuthException catch (e) {
      return switch (e.code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' => 'That email and password don\'t match an account.',
        'email-already-in-use' => 'There\'s already an account with that email. Sign in instead.',
        'weak-password' => 'Use at least 6 characters for the password.',
        'invalid-email' => 'Check the email address.',
        'network-request-failed' => 'No connection. Try again when you\'re online.',
        'too-many-requests' => 'Too many tries. Wait a few minutes.',
        _ => 'That didn\'t work (${e.code}). Try again.',
      };
    } catch (e) {
      debugPrint('$e');
      return 'That didn\'t work. Check your connection and try again.';
    }
  }

  @override
  void dispose() {
    _listening?.cancel();
    _signedIn?.cancel();
    super.dispose();
  }
}
