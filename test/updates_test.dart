// Item 126: the Windows app updates itself from Settings.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:task_blocks/updates.dart';
import 'package:task_blocks/widgets/update_box.dart';

const dl = 'https://github.com/Nichevo/task-app/releases/download/';

Map<String, Object?> rel(String tag, List<int> bytes, {String? notes, bool draft = false, bool pre = false, String? url, String? digest, String name = 'x-setup.exe'}) => {
      'tag_name': tag,
      'draft': draft,
      'prerelease': pre,
      'body': notes ?? 'Notes for $tag\n\nMore lines',
      'published_at': '2026-12-26T10:00:00Z',
      'assets': [
        {
          'name': name,
          'size': bytes.length,
          'digest': digest ?? 'sha256:${sha256.convert(bytes)}',
          'browser_download_url': url ?? '$dl$tag/TaskBlocks_${tag.substring(1)}_x64-setup.exe',
        }
      ],
    };

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('updates'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('versions compare as numbers', () {
    expect(compareVersions('1.10.0', '1.9.0'), 1);
    expect(compareVersions('1.9.9', '1.10.0'), -1);
    expect(compareVersions('2.0.0', '2.0.0+7'), 0);
    expect(compareVersions('1.15.1', '1.15.2'), -1);
  });

  test('odd releases are skipped, newest first', () {
    final good = [1, 2, 3];
    final list = parseReleases([
      rel('v1.9.0', good),
      rel('v1.10.0', good),
      rel('v2.0.0', good, draft: true),
      rel('v2.0.1', good, pre: true),
      rel('1.11.0', good),
      rel('v1.12', good),
      rel('v1.13.0', good, digest: ''),
      rel('v1.14.0', good, url: 'https://evil.example/TaskBlocks_1.14.0_x64-setup.exe'),
      rel('v1.15.0', good, name: 'TaskBlocks-windows.zip'),
      {'tag_name': 'v1.16.0', 'assets': []},
    ], allowed: dl);
    expect(list.map((r) => r.version), ['1.10.0', '1.9.0']);
    expect(list.first.notes, 'Notes for v1.10.0');
    expect(list.first.sha256, sha256.convert(good).toString());
  });

  test('the stand-in for GitHub is only taken on 127.0.0.1 with a port', () {
    expect(Updater.testApi({'TASKBLOCKS_UPDATE_URL': 'http://127.0.0.1:8765'}), isNotNull);
    expect(Updater.testApi({'TASKBLOCKS_UPDATE_URL': 'http://127.0.0.1'}), isNull);
    expect(Updater.testApi({'TASKBLOCKS_UPDATE_URL': 'http://evil.example:80'}), isNull);
    expect(Updater.testApi({'TASKBLOCKS_UPDATE_URL': 'https://127.0.0.1:443'}), isNull);
    expect(Updater.testInstall({'TASKBLOCKS_UPDATE_URL': 'http://evil.example:1', 'TASKBLOCKS_UPDATE_TEST': 'install'}), isFalse);
  });

  /// A GitHub stand-in that offers [bytes] as 1.16.0 and serves [served] when asked for it.
  (Updater, List<String>) make(List<int> bytes, {List<int>? served, String current = '1.15.2'}) {
    final asked = <String>[];
    final client = MockClient((req) async {
      asked.add(req.url.toString());
      if (req.url.path.endsWith('/releases')) {
        expect(req.url.queryParameters['per_page'], '50');
        expect(req.headers.containsKey('Authorization'), isFalse);
        return http.Response(jsonEncode([rel('v1.16.0', bytes, notes: 'Bigger buttons'), rel('v1.15.2', [9], notes: 'Old')]), 200);
      }
      return http.Response.bytes(served ?? bytes, 200);
    });
    final starts = <String>[];
    final u = Updater(
      dir: dir,
      current: current,
      client: client,
      startInstaller: (p, args) async {
        starts.add('$p ${args.join(' ')}');
        expect(File(p).readAsBytesSync(), bytes);
      },
    );
    return (u, starts);
  }

  test('a right download is saved, installed and the app closes', () async {
    final bytes = List.generate(5000, (i) => i % 251);
    final (u, starts) = make(bytes);
    var saved = 0, closed = 0;
    u.save = () async {
      saved++;
      return true;
    };
    u.close = () async => closed++;
    await u.load();
    expect(await u.check(), isTrue);
    expect(u.newer?.version, '1.16.0');
    expect(u.whatsNew.map((r) => r.notes), ['Bigger buttons']);
    await u.install();
    expect(u.problem, isNull);
    expect((saved, closed), (1, 1));
    expect(starts.single, endsWith('TaskBlocks_1.16.0_x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /UPDATE /RELAUNCH'));
    expect(Directory('${dir.path}/updates').listSync().map((f) => f.path.split(Platform.pathSeparator).last), ['TaskBlocks_1.16.0_x64-setup.exe']);
  });

  test('a file with one changed byte is refused, nothing of it stays, and the app carries on', () async {
    final bytes = List.generate(5000, (i) => i % 251);
    final bad = [...bytes]..[1234] ^= 1;
    final (u, starts) = make(bytes, served: bad);
    var saved = 0;
    u.save = () async {
      saved++;
      return true;
    };
    await u.load();
    await u.install();
    expect(u.problem, contains('didn\'t match'));
    expect(saved, 0);
    expect(starts, isEmpty);
    expect(u.busy, isFalse);
    expect(Directory('${dir.path}/updates').existsSync(), isFalse);
  });

  test('a failed save stops the update', () async {
    final (u, starts) = make([1, 2, 3]);
    u.save = () async => false;
    var closed = 0;
    u.close = () async => closed++;
    await u.load();
    await u.install();
    expect(u.problem, contains('couldn\'t be saved'));
    expect(starts, isEmpty);
    expect(closed, 0);
    expect(Directory('${dir.path}/updates').existsSync(), isFalse);
  });

  test('a new version is noticed once, and the updates folder is empty afterwards', () async {
    final first = Updater(dir: dir, current: '1.15.1', clock: () => DateTime(2026, 12, 1));
    await first.load();
    expect(first.justUpdated, isFalse); // The first start with this isn't an update.
    Directory('${dir.path}/updates').createSync();
    File('${dir.path}/updates/TaskBlocks_1.15.2_x64-setup.exe').writeAsStringSync('x');

    final second = Updater(dir: dir, current: '1.15.2', clock: () => DateTime(2026, 12, 26, 18, 2));
    await second.load();
    expect(second.justUpdated, isTrue);
    expect(second.previous, '1.15.1');
    expect(second.since, DateTime(2026, 12, 26, 18, 2));
    expect(Directory('${dir.path}/updates').existsSync(), isFalse);

    final third = Updater(dir: dir, current: '1.15.2');
    await third.load();
    expect(third.justUpdated, isFalse);
    expect(third.previous, '1.15.1');
    expect(third.since, DateTime(2026, 12, 26, 18, 2));
  });

  test('offline: quiet for the timed look, said after Look now', () async {
    final u = Updater(dir: dir, current: '1.15.2', client: MockClient((_) async => throw const SocketException('offline')));
    await u.load();
    expect(await u.check(quiet: true), isFalse);
    expect(u.problem, isNull);
    expect(await u.check(), isFalse);
    expect(u.problem, contains('couldn\'t be reached'));
  });

  test('rate limit in plain words', () async {
    final u = Updater(
        dir: dir,
        current: '1.15.2',
        client: MockClient((_) async => http.Response('', 403, headers: {'x-ratelimit-remaining': '0'})));
    await u.load();
    await u.check();
    expect(u.problem, contains('Try again in an hour'));
  });

  testWidgets('the box shows a new version, and the sidebar button', (tester) async {
    final u = Updater(dir: dir, current: '1.15.1');
    u.list = parseReleases([rel('v1.15.2', [1], notes: 'Update from Settings'), rel('v1.15.1', [2], notes: 'Dock views')], allowed: dl);
    u.checkedAt = DateTime(2026, 12, 26, 20);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(children: [
      UpdateBox(updater: u, now: DateTime(2026, 12, 26, 22)),
      UpdateButton(updater: u, onTap: () {}),
    ]))));
    expect(find.text('Version 1.15.2 is out'), findsOneWidget);
    expect(find.text('Update and restart'), findsOneWidget);
    expect(find.text('New version 1.15.2'), findsOneWidget);

    u.list = parseReleases([rel('v1.15.1', [2], notes: 'Dock views')], allowed: dl);
    u.setAuto(true);
    await tester.pump();
    expect(find.text('This is the newest, checked 2 hours ago'), findsOneWidget);
    expect(find.text('The last update brought: Dock views'), findsOneWidget);
    expect(find.text('New version 1.15.2'), findsNothing);
    u.dispose();
  });
}
