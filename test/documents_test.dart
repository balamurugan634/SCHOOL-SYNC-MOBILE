import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:schoolsync/core/design/design.dart';
import 'package:schoolsync/core/network/app_exception.dart';
import 'package:schoolsync/core/providers.dart';
import 'package:schoolsync/core/util/file_actions.dart';
import 'package:schoolsync/data/models/documents.dart';
import 'package:schoolsync/data/models/me.dart';
import 'package:schoolsync/data/repositories/documents_repository.dart';
import 'package:schoolsync/features/documents/document_request_screen.dart';
import 'package:schoolsync/features/documents/documents_screen.dart';

import 'support/fake_api.dart';
import 'support/feature_fixtures.dart';
import 'support/fonts.dart';
import 'support/learner_harness.dart';
import 'support/routed_harness.dart';

class _Opener implements FileOpener {
  final opened = <String>[];
  OpenOutcome outcome = OpenOutcome.opened;
  @override
  Future<OpenOutcome> open(String path, {String? mimeType}) async {
    opened.add(path);
    return outcome;
  }
}

class _Share implements ShareService {
  final texts = <String>[];
  final files = <String>[];
  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) async => texts.add(text);
  @override
  Future<void> shareFile(String path, {String? mimeType, String? name, String? subject, Rect? origin}) async => files.add(path);
}

/// The vertical list of the screen (a parent also has the child selector's horizontal strip above it).
final _list = find.descendant(of: find.byType(RefreshIndicator), matching: find.byType(Scrollable)).first;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Me _parentWithTwoChildren() {
  final raw = jsonDecode(File('test/fixtures/me_parent.json').readAsStringSync()) as Map<String, dynamic>;
  final kids = (raw['profile'] as Map)['children'] as List;
  kids.add({...(kids.first as Map).cast<String, dynamic>(), 'studentId': 'child-2', 'name': 'Diya Bose'});
  return Me.fromJson(raw);
}

FakeApi _api({List<Map<String, dynamic>>? docs, List<Map<String, dynamic>>? requests}) => FakeApi()
  ..on('GET /documents', pagedOf(docs ?? [document(), document(id: 'd2', type: 'transfer_certificate', label: 'Transfer certificate', serial: 'GVS/TC/2026/000007', status: 'revoked', revokedAt: '2026-11-06T09:00:00.000Z', purpose: null)]))
  ..on('GET /documents/requests', pagedOf(requests ?? [docRequest(), docRequest(id: 'r2', status: 'rejected', note: 'Please bring the fee receipt.'), docRequest(id: 'r3', status: 'issued', issuedId: 'd9', serial: 'GVS/BF/2026/000033')]))
  ..on('GET /documents/types', documentTypes())
  ..on('GET /documents/d1/file', {'pdf': 'bytes'})
  ..on('GET /documents/d2/file', {'pdf': 'bytes'})
  ..on('GET /documents/d9/file', {'pdf': 'bytes'})
  ..on('POST /documents/requests', docRequest(id: 'r-new'), status: 201);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  group('document models', () {
    test('an issued document parses, with its verify link and code', () {
      final d = IssuedDocument.fromJson(document());
      expect(d.serial, 'GVS/BF/2026/000012');
      expect(d.docTypeLabel, 'Bonafide certificate');
      expect(d.revoked, isFalse);
      expect(d.verifyUrl, 'https://greenvalley.schoolsync.app/verify/K7M2Q9XW4P8TB3NA');
      expect(d.verifyCode, 'K7M2-Q9XW-4P8T-B3NA');
      expect(d.issuedOn, DateTime(2026, 11, 6));
      expect(d.date, DateTime(2026, 11, 6));
    });

    test('revoked documents say so', () {
      final d = IssuedDocument.fromJson(document(status: 'revoked', revokedAt: '2026-11-06T09:00:00.000Z'));
      expect(d.revoked, isTrue);
      expect(d.revokedAt, isNotNull);
    });

    test('missing or odd fields never crash; the label falls back to the type', () {
      final d = IssuedDocument.fromJson({'id': 5, 'docType': 'character', 'sizeBytes': 'big', 'status': null, 'verifyUrl': '  ', 'isDuplicate': 'yes'});
      expect(d.id, '5');
      expect(d.docTypeLabel, 'Character certificate');
      expect(d.status, 'issued');
      expect(d.sizeBytes, isNull);
      expect(d.verifyUrl, isNull);
      expect(d.isDuplicate, isFalse);
      expect(IssuedDocument.fromJson(<String, dynamic>{}).docTypeLabel, 'Document');
      expect(IssuedDocument.fromJson({'docType': 'something_new'}).docTypeLabel, 'something new');
    });

    test('requests: status, decision note and the issued document', () {
      final r = DocumentRequest.fromJson(docRequest(id: 'r3', status: 'issued', issuedId: 'd9', serial: 'GVS/BF/2026/000033', note: 'Done'));
      expect(r.issued, isTrue);
      expect(r.issuedDocumentId, 'd9');
      expect(r.decisionNote, 'Done');
      expect(DocumentRequest.fromJson(docRequest()).pending, isTrue);
      expect(DocumentRequest.fromJson({'id': 'x', 'status': 'issued'}).issued, isFalse, reason: 'issued without a document id cannot be opened');
      expect(DocumentRequest.fromJson(<String, dynamic>{}).status, 'pending');
    });

    test('types: only requestable ones are offered, and a fallback list exists', () {
      final all = (documentTypes()['data'] as List).map((e) => DocumentTypeInfo.fromJson((e as Map).cast<String, dynamic>())).toList();
      expect(all.where((t) => t.requestable).map((t) => t.docType), ['bonafide', 'transfer_certificate']);
      expect(fallbackDocumentTypes.map((t) => t.docType), isNot(contains('report_card')));
      expect(fallbackDocumentTypes.length, 5);
    });
  });

  group('documents repository', () {
    test('the vault asks for the child; students send nothing', () async {
      final api = _api();
      final repo = DocumentsRepository(clientFor(api));
      final p = await repo.documents(studentId: childId);
      expect(p.items.length, 2);
      expect(api.requests.last.query, {'page': 1, 'pageSize': 50, 'studentId': childId});
      await repo.documents();
      expect(api.requests.last.query.containsKey('studentId'), isFalse);
    });

    test('requests: list for a child and create', () async {
      final api = _api();
      final repo = DocumentsRepository(clientFor(api));
      expect((await repo.requests(studentId: childId)).items.length, 3);
      expect(api.requests.last.query['studentId'], childId);
      final r = await repo.createRequest(studentId: childId, docType: 'bonafide', purpose: 'Passport', note: '  ');
      expect(r.id, 'r-new');
      expect(api.requests.last.body, {'studentId': childId, 'docType': 'bonafide', 'purpose': 'Passport'}, reason: 'a blank note is not sent');
      await repo.createRequest(studentId: childId, docType: 'bonafide', purpose: 'Passport', note: 'Urgent');
      expect((api.requests.last.body as Map)['note'], 'Urgent');
    });

    test('the catalogue lists the types', () async {
      final api = _api();
      expect((await DocumentsRepository(clientFor(api)).types()).length, 3);
    });

    test('download saves the PDF under a safe file name', () async {
      final api = _api();
      final dir = Directory.systemTemp.createTempSync('docs_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = await DocumentsRepository(clientFor(api), tempDir: () async => dir).downloadPdf('d1', name: 'GVS/BF/2026/000012');
      expect(path.endsWith('GVS-BF-2026-000012.pdf'), isTrue);
      expect(File(path).existsSync(), isTrue);
      expect(File(path).lengthSync(), greaterThan(0));
      expect(api.find('GET', '/documents/d1/file'), isNotNull);
    });

    test('problems keep their code (a request that is already pending)', () async {
      final api = _api()..on('POST /documents/requests', {'title': 'Already asked', 'code': 'REQUEST_ALREADY_PENDING', 'status': 409}, status: 409);
      await expectLater(DocumentsRepository(clientFor(api)).createRequest(studentId: childId, docType: 'bonafide', purpose: 'Passport'), throwsA(isA<AppException>().having((e) => e.code, 'code', 'REQUEST_ALREADY_PENDING')));
    });
  });

  group('My documents screen', () {
    late Directory dir;
    late _Opener opener;
    late _Share share;
    final written = <String, int>{};

    setUp(() {
      dir = Directory.systemTemp.createTempSync('docs_screen');
      opener = _Opener();
      share = _Share();
      written.clear();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<Widget> app(FakeApi api, Me me, Widget screen, {double scale = 1, Brightness brightness = Brightness.light, List<RouteBase> routes = const []}) {
      final overrides = [
        fileOpenerProvider.overrideWithValue(opener),
        shareServiceProvider.overrideWithValue(share),
        // real file IO never completes under the widget tester's fake clock, so the "disk" is a list
        documentsRepositoryProvider.overrideWith((ref) => DocumentsRepository(ref.watch(apiClientProvider), tempDir: () async => dir, writeFile: (path, bytes) async => written[path] = bytes.length)),
      ];
      return appAround(api, me, screen, textScale: scale, brightness: brightness, overrides: overrides);
    }

    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        for (final role in ['parent', 'student']) {
          testWidgets('$role: lists documents with serial, status and a Revoked banner at ${(scale * 100).round()}% text${dark ? ' in dark' : ''}', (tester) async {
            _phone(tester);
            final api = _api();
            await tester.pumpWidget(await app(api, loadMe(role), const DocumentsScreen(), scale: scale, brightness: dark ? Brightness.dark : Brightness.light));
            await _settle(tester);
            expect(find.text('Bonafide certificate'), findsOneWidget);
            expect(find.text('GVS/BF/2026/000012'), findsOneWidget);
            expect(find.text('Valid'), findsOneWidget);
            await tester.scrollUntilVisible(find.textContaining('no longer valid'), 300, scrollable: _list);
            expect(find.text('Revoked'), findsWidgets);
            expect(find.textContaining('no longer valid'), findsOneWidget);
            expect(find.byType(ErrorState), findsNothing);
            expect(tester.takeException(), isNull);
            if (role == 'student') expect(api.find('GET', '/documents')!.query.containsKey('studentId'), isFalse);
            await _leave(tester);
          });
        }
      }
    }

    testWidgets('a parent sees the selected child\'s documents and the list follows the child selector', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await app(api, _parentWithTwoChildren(), const DocumentsScreen()));
      await _settle(tester);
      expect(api.find('GET', '/documents')!.query['studentId'], childId);
      await tester.tap(find.text('Diya'));
      await _settle(tester);
      expect(api.find('GET', '/documents')!.query['studentId'], 'child-2');
      await _leave(tester);
    });

    testWidgets('Open PDF downloads with the bearer client and hands the file to the viewer', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      await tester.tap(find.text('Open PDF').first);
      await _settle(tester);
      expect(api.count('GET', '/documents/d1/file'), 1);
      expect(opener.opened.single, endsWith('GVS-BF-2026-000012.pdf'));
      expect(written[opener.opened.single], greaterThan(0), reason: 'the downloaded bytes were saved before opening');
      await _leave(tester);
    });

    testWidgets('no PDF viewer on the phone: a clear message with a Share action', (tester) async {
      _phone(tester);
      opener.outcome = OpenOutcome.noApp;
      final api = _api();
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      await tester.tap(find.text('Open PDF').first);
      await _settle(tester);
      expect(find.textContaining('No app on this phone can open PDF files'), findsOneWidget);
      await tester.tap(find.text('Share'));
      await _settle(tester);
      expect(share.files.single, endsWith('.pdf'));
      await _leave(tester);
    });

    testWidgets('Share link hands the verify URL to the share sheet', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      await tester.tap(find.text('Share link').first);
      await _settle(tester);
      expect(share.texts.single, contains('https://greenvalley.schoolsync.app/verify/K7M2Q9XW4P8TB3NA'));
      expect(share.texts.single, contains('GVS/BF/2026/000012'));
      await _leave(tester);
    });

    testWidgets('the menu shares the PDF and copies the verification code', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      await tester.tap(find.byTooltip('More for Bonafide certificate'));
      await _settle(tester);
      await tester.tap(find.text('Share the PDF'));
      await _settle(tester);
      expect(share.files.length, 1);
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.tap(find.byTooltip('More for Bonafide certificate'));
      await _settle(tester);
      await tester.tap(find.text('Copy verification code'));
      await _settle(tester);
      expect(copied, ['K7M2-Q9XW-4P8T-B3NA']);
      await _leave(tester);
    });

    testWidgets('a download that fails says why and leaves the screen working', (tester) async {
      _phone(tester);
      final api = _api()..on('GET /documents/d1/file', {'title': 'x', 'code': 'NOT_FOUND', 'status': 404}, status: 404);
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      await tester.tap(find.text('Open PDF').first);
      await _settle(tester);
      expect(find.textContaining('outside your access'), findsOneWidget);
      expect(opener.opened, isEmpty);
      await _leave(tester);
    });

    testWidgets('empty vault: a friendly message and a way to ask', (tester) async {
      _phone(tester);
      final api = _api(docs: const []);
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      expect(find.text('No documents yet'), findsOneWidget);
      expect(find.text('Request a document'), findsWidgets);
      await _leave(tester);
    });

    testWidgets('offline then Try again', (tester) async {
      _phone(tester);
      final api = _api();
      api.offline = true;
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen()));
      await _settle(tester);
      expect(find.text('You are offline'), findsOneWidget);
      api.offline = false;
      await tester.tap(find.text('Try again'));
      await _settle(tester);
      expect(find.text('Bonafide certificate'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('requests tab: status of each request, the school\'s note, and the PDF once issued', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await app(api, loadMe('parent'), const DocumentsScreen(initialRequests: true), scale: 2));
      await _settle(tester);
      expect(find.text('Waiting for the school'), findsOneWidget);
      expect(find.text('Not approved'), findsOneWidget);
      expect(find.textContaining('Please bring the fee receipt.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Open PDF'), 300, scrollable: _list);
      expect(find.text('Issued'), findsOneWidget);
      await tester.ensureVisible(find.text('Open PDF'));
      await _settle(tester);
      await tester.tap(find.text('Open PDF'));
      await _settle(tester);
      expect(api.count('GET', '/documents/d9/file'), 1);
      expect(opener.opened.single, endsWith('GVS-BF-2026-000033.pdf'));
      await _leave(tester);
    });

    testWidgets('staff (teacher) are pointed to the web; nothing is requested', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await app(api, loadMe('teacher'), const DocumentsScreen()));
      await _settle(tester);
      expect(find.text('Use SchoolSync on the web'), findsOneWidget);
      expect(api.count('GET', '/documents'), 0);
      await _leave(tester);
    });

    testWidgets('the Request a document button opens the form', (tester) async {
      _phone(tester);
      final api = _api();
      late GoRouter router;
      await tester.pumpWidget(await routedApp(api, loadMe('parent'), routes: [GoRoute(path: '/screen', builder: (_, _) => const DocumentsScreen()), stubRoute('/documents/request')], onRouter: (r) => router = r));
      unawaited(router.push<void>('/screen'));
      await _settle(tester);
      await tester.tap(find.byTooltip('Request a document'));
      await _settle(tester);
      expect(find.text('at /documents/request'), findsOneWidget);
      await _leave(tester);
    });
  });

  group('Request a document', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('type and purpose are required, then the request is posted ($scale)', (tester) async {
        _phone(tester);
        final api = _api();
        late GoRouter router;
        await tester.pumpWidget(await routedApp(api, loadMe('parent'), textScale: scale, routes: [GoRoute(path: '/screen', builder: (_, _) => const DocumentRequestScreen())], onRouter: (r) => router = r));
        unawaited(router.push<void>('/screen'));
        await _settle(tester);
        FilledButton send() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send request'));
        expect(send().onPressed, isNull);
        // only requestable types are offered
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await _settle(tester);
        expect(find.text('Report card'), findsNothing);
        expect(find.text('Transfer certificate'), findsWidgets);
        await tester.tap(find.text('Bonafide certificate').last);
        await _settle(tester);
        expect(send().onPressed, isNull, reason: 'the purpose is still missing');
        await tester.enterText(find.widgetWithText(TextField, 'What do you need it for?'), 'Pa');
        await tester.pump();
        expect(send().onPressed, isNull, reason: 'at least three characters');
        await tester.enterText(find.widgetWithText(TextField, 'What do you need it for?'), 'Passport application');
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Send request'));
        await _settle(tester);
        expect(api.find('POST', '/documents/requests')!.body, {'studentId': childId, 'docType': 'bonafide', 'purpose': 'Passport application'});
        expect(find.textContaining('Request sent'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      });
    }

    testWidgets('a second request for the same document is explained in plain words', (tester) async {
      _phone(tester);
      final api = _api()..on('POST /documents/requests', {'title': 'Already', 'code': 'REQUEST_ALREADY_PENDING', 'status': 409}, status: 409);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const DocumentRequestScreen()));
      await _settle(tester);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await _settle(tester);
      await tester.tap(find.text('Bonafide certificate').last);
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'What do you need it for?'), 'Passport application');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send request'));
      await _settle(tester);
      expect(find.textContaining('already asked for this document'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('a student requests for themselves', (tester) async {
      _phone(tester);
      final api = _api();
      await tester.pumpWidget(await appAround(api, loadMe('student'), const DocumentRequestScreen()));
      await _settle(tester);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await _settle(tester);
      await tester.tap(find.text('Transfer certificate').last);
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'What do you need it for?'), 'Moving to another city');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Send request'));
      await _settle(tester);
      expect((api.find('POST', '/documents/requests')!.body as Map)['studentId'], '01a15f30-0fbd-744b-ad80-6a39209c98d9');
      await _leave(tester);
    });

    testWidgets('if the catalogue cannot be loaded the standard certificates are offered', (tester) async {
      _phone(tester);
      final api = _api()..on('GET /documents/types', {'title': 'x', 'code': 'INTERNAL', 'status': 500}, status: 500);
      await tester.pumpWidget(await appAround(api, loadMe('parent'), const DocumentRequestScreen()));
      await _settle(tester);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await _settle(tester);
      expect(find.text('Character certificate'), findsWidgets);
      await _leave(tester);
    });
  });
}
