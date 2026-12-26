import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sketchduel_app/core/theme/app_theme.dart';
import 'package:sketchduel_app/data/datasources/api_datasource.dart';
import 'package:sketchduel_app/data/models/game_model.dart';
import 'package:sketchduel_app/data/repositories/auth_repository.dart';
import 'package:sketchduel_app/data/repositories/game_repository.dart';
import 'package:sketchduel_app/features/auth/screens/login_screen.dart';
import 'package:sketchduel_app/features/auth/screens/register_screen.dart';
import 'package:sketchduel_app/features/auth/validators.dart';
import 'package:sketchduel_app/features/history/screens/history_screen.dart';
import 'package:sketchduel_app/features/leaderboard/screens/leaderboard_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import 'fixtures.dart';

/// Shows [screen] with the real theme; other routes are plain pages named after their path.
Future<void> show(WidgetTester tester, Widget screen) async {
  GoRoute page(String path) => GoRoute(
    path: path,
    builder: (context, state) => Scaffold(body: Text('page $path')),
  );
  await tester.pumpWidget(
    MaterialApp.router(
      theme: AppTheme.darkTheme,
      routerConfig: GoRouter(
        routes: [
          GoRoute(path: '/', builder: (context, state) => screen),
          for (final path in ['/login', '/register', '/home', '/lobby'])
            page(path),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

GameRepository repository(http.Response Function() answer) => GameRepository(
  api: ApiDatasource(
    client: MockClient((_) async => answer()),
    baseUrl: 'http://test',
  ),
);

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

class FakeAuth extends AuthRepository {
  FakeAuth({this.mustConfirm = false, this.registerError, this.signInError})
    : super(publicApi: ApiDatasource(), api: ApiDatasource());

  final bool mustConfirm;
  final ApiException? registerError;
  final ApiException? signInError;
  final calls = <String>[];

  @override
  Future<bool> register({
    required String email,
    required String password,
    required String username,
  }) async {
    calls.add('register $username $email');
    if (registerError != null) throw registerError!;
    return mustConfirm;
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    calls.add('signIn $email');
    if (signInError != null) throw signInError!;
  }
}

Finder field(String label) => find.widgetWithText(TextFormField, label);

void main() {
  group('Validators', () {
    test('email', () {
      expect(Validators.email(' a@b.co '), isNull);
      for (final bad in [null, '', 'a', 'a@b', 'a b@c.de']) {
        expect(Validators.email(bad), isNotNull, reason: '$bad');
      }
    });

    test('username follows the server rules', () {
      expect(Validators.username('Bob_99'), isNull);
      for (final bad in ['ab', 'a' * 21, 'no spaces', 'emoji😀']) {
        expect(Validators.username(bad), isNotNull, reason: bad);
      }
    });

    test('a new password needs 8 characters, an existing one just some', () {
      expect(Validators.newPassword('1234567'), isNotNull);
      expect(Validators.newPassword('12345678'), isNull);
      expect(Validators.newPassword('x' * 73), isNotNull);
      expect(Validators.existingPassword('123456'), isNull);
      expect(Validators.existingPassword(''), isNotNull);
    });
  });

  test('sign-in errors are readable', () {
    String message(String code) => AuthRepository.signInMessage(
      AuthException('technical', statusCode: '400', code: code),
    );
    expect(message('invalid_credentials'), 'Wrong email or password.');
    expect(message('email_not_confirmed'), contains('confirm'));
    expect(message('something_new'), isNot(contains('technical')));
  });

  group('LoginScreen', () {
    testWidgets('does not send an incomplete form', (tester) async {
      final auth = FakeAuth();
      await show(tester, LoginScreen(repository: auth));
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
      expect(auth.calls, isEmpty);
    });

    testWidgets('a wrong password shows a message and stays', (tester) async {
      final auth = FakeAuth(
        signInError: const ApiException(400, 'Wrong email or password.'),
      );
      await show(tester, LoginScreen(repository: auth));
      await tester.enterText(field('Email'), 'a@b.co');
      await tester.enterText(field('Password'), 'nope');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Wrong email or password.'), findsOneWidget);
      expect(find.text('Log in'), findsOneWidget);
    });

    testWidgets('success goes home', (tester) async {
      await show(tester, LoginScreen(repository: FakeAuth()));
      await tester.enterText(field('Email'), 'a@b.co');
      await tester.enterText(field('Password'), 'secret');
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(find.text('page /home'), findsOneWidget);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, LoginScreen(repository: FakeAuth()));
      expect(tester.takeException(), isNull);
    });
  });

  group('RegisterScreen', () {
    Future<void> fill(WidgetTester tester) async {
      await tester.enterText(field('Username'), 'dave');
      await tester.enterText(field('Email'), 'dave@example.com');
      await tester.enterText(field('Password'), 'long-enough');
      final button = find.widgetWithText(ElevatedButton, 'Create account');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('signs in right away when no e-mail has to be confirmed', (
      tester,
    ) async {
      final auth = FakeAuth();
      await show(tester, RegisterScreen(repository: auth));
      await fill(tester);
      expect(auth.calls, [
        'register dave dave@example.com',
        'signIn dave@example.com',
      ]);
      expect(find.text('page /home'), findsOneWidget);
    });

    testWidgets('otherwise says so and goes to the log-in page', (
      tester,
    ) async {
      final auth = FakeAuth(mustConfirm: true);
      await show(tester, RegisterScreen(repository: auth));
      await fill(tester);
      expect(auth.calls, hasLength(1));
      expect(find.text('page /login'), findsOneWidget);
    });

    testWidgets('a taken name keeps the form', (tester) async {
      final auth = FakeAuth(
        registerError: const ApiException(409, 'Username is already taken'),
      );
      await show(tester, RegisterScreen(repository: auth));
      await fill(tester);
      expect(find.text('Username is already taken'), findsOneWidget);
      expect(find.text('dave'), findsOneWidget);
    });
  });

  group('HistoryScreen', () {
    Map<String, dynamic> game(String result, String? opponent) => {
      'game_id': gameId,
      'room_code': 'TQXRMV',
      'prompt': 'cloud',
      'result': result,
      'your_score': 80.25,
      'opponent_score': 12.0,
      'opponent_username': opponent,
      'finished_at': '2026-10-24T07:18:56.071278+00:00',
    };

    testWidgets('lists games, also against deleted players', (tester) async {
      final games = [game('win', 'bob'), game('loss', null)];
      await show(
        tester,
        HistoryScreen(repository: repository(() => json(games))),
      );
      expect(find.text('Won'), findsOneWidget);
      expect(find.text('Lost'), findsOneWidget);
      expect(find.textContaining('vs bob'), findsOneWidget);
      expect(find.textContaining('a deleted player'), findsOneWidget);
      expect(find.text('80.3 : 12.0'), findsNWidgets(2));
    });

    testWidgets('invites a new player to a first match', (tester) async {
      await show(
        tester,
        HistoryScreen(repository: repository(() => json(<Object>[]))),
      );
      await tester.tap(find.text('Create a room'));
      await tester.pumpAndSettle();
      expect(find.text('page /lobby'), findsOneWidget);
    });
  });

  group('LeaderboardScreen', () {
    testWidgets('an error can be retried', (tester) async {
      var attempts = 0;
      await show(
        tester,
        LeaderboardScreen(
          repository: repository(
            () => attempts++ == 0
                ? json({'detail': 'Service temporarily unavailable'}, 503)
                : json(asList(leaderboardJson)),
          ),
        ),
      );
      expect(find.text('Service temporarily unavailable'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('🥇'), findsOneWidget);
      expect(find.text('alice'), findsOneWidget);
    });

    testWidgets('says so when it is empty', (tester) async {
      await show(
        tester,
        LeaderboardScreen(repository: repository(() => json(<Object>[]))),
      );
      expect(find.textContaining('Be the first'), findsOneWidget);
    });

    testWidgets('leaving while it loads is fine', (tester) async {
      final answer = Completer<http.Response>();
      final slow = GameRepository(
        api: ApiDatasource(
          client: MockClient((_) => answer.future),
          baseUrl: 'http://test',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: LeaderboardScreen(repository: slow)),
      );
      await tester.pumpWidget(const SizedBox());
      answer.complete(json(<Object>[]));
      await tester.pump(const Duration(seconds: 30));
      expect(tester.takeException(), isNull);
    });
  });

  test('a loss stays a loss when the winner has deleted the account', () {
    final room = GameRoom.fromJson({
      'id': gameId,
      'room_code': 'TQXRMV',
      'prompt': 'cloud',
      'status': 'finished',
      'winner_id': null,
      'is_draw': false,
    });
    expect(room.outcomeFor(bobId), GameOutcome.loss);
  });

  test('DELETE sends the token and accepts an empty answer', () async {
    late http.Request seen;
    final api = ApiDatasource(
      client: MockClient((request) async {
        seen = request;
        return http.Response('', 204);
      }),
      baseUrl: 'http://test',
      tokenProvider: ({bool forceRefresh = false}) async => 'tok',
    );
    await api.delete('/auth/me');
    expect(seen.method, 'DELETE');
    expect(seen.headers['Authorization'], 'Bearer tok');
  });
}
