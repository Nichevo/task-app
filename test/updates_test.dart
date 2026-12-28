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
  (Updater, List<String>) make(List<int> bytes,
      {List<int>? served, String current = '1.15.2', bool logs = true, Object? fails, List<int>? stopped}) {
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
      exePath: '${dir.path}/app/task_blocks.exe',
      installerStartWait: const Duration(milliseconds: 600),
      isRunning: (_) async => true,
      stop: (pid) async => stopped?.add(pid),
      startInstaller: (p, args, env) async {
        if (fails != null) throw fails;
        // 1.20.1: the installer's own temporary files go in the updates folder.
        final tmp = Directory('${dir.path}/app/updates/tmp');
        expect(tmp.existsSync(), isTrue);
        expect(env, {'TMP': env['TMP'], 'TEMP': env['TMP']});
        expect(Directory(env['TMP']!).absolute.path.replaceAll('\\', '/'), tmp.absolute.path.replaceAll('\\', '/'));
        starts.add('$p ${args.join(' ')}');
        expect(File(p).readAsBytesSync(), bytes);
        final log = args.firstWhere((a) => a.startsWith('/LOG=')).substring(5);
        if (logs) File(log).writeAsStringSync('Setup version: Inno Setup 6\n');
        return 42;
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
    expect(starts.single, contains('TaskBlocks_1.16.0_x64-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /UPDATE /RELAUNCH /LOG='));
    expect(starts.single, contains(' /OLDEXE=${dir.path}/app/task_blocks.exe'));
    expect(starts.single, endsWith(' /DIR=${File('${dir.path}/app/task_blocks.exe').parent.path}'));
    expect(Directory('${dir.path}/app/updates').listSync().map((f) => f.path.split(Platform.pathSeparator).last).toSet(),
        {'TaskBlocks_1.16.0_x64-setup.exe', 'install.log', 'pending.json', 'tmp'});

    // Item 126 fix: the next start is the new version: nothing to say, and the folder is emptied.
    final next = Updater(dir: dir, current: '1.16.0', exePath: '${dir.path}/app/task_blocks.exe');
    await next.load();
    expect(next.problem, isNull);
    expect(next.justUpdated, isTrue);
    expect(Directory('${dir.path}/app/updates').existsSync(), isFalse);
  });

  test('item 126 fix: an installer that never really starts doesn\'t close the app', () async {
    final stopped = <int>[];
    final (u, starts) = make([1, 2, 3], logs: false, stopped: stopped);
    var closed = 0;
    u.save = () async => true;
    u.close = () async => closed++;
    await u.load();
    await u.install();
    expect(starts, hasLength(1));
    expect(stopped, [42]);
    expect(closed, 0);
    expect(u.problem, contains('Windows blocked the installer'));
    expect(u.busy, isFalse);
    expect(Directory('${dir.path}/app/updates').existsSync(), isFalse);
  });

  test('item 126 fix: a blocked installer (error 4551) in plain words', () async {
    final (u, _) = make([1, 2, 3], fails: const ProcessException('setup.exe', [], 'An Application Control policy has blocked this file.', 4551));
    var closed = 0;
    u.save = () async => true;
    u.close = () async => closed++;
    await u.load();
    await u.install();
    expect(closed, 0);
    expect(u.problem, startsWith('Windows blocked the installer'));
  });

  test('item 126 fix: an update that didn\'t go through says so on the next start', () async {
    final folder = Directory('${dir.path}/updates')..createSync();
    File('${folder.path}/pending.json').writeAsStringSync(jsonEncode({'to': '1.16.0'}));
    File('${folder.path}/install.log').writeAsStringSync('2026-12-27 12:50:01.123   Log opened.\n'
        '2026-12-27 12:51:01.456   Task Blocks did not close; nothing was installed.\n');
    final u = Updater(dir: dir, exePath: '', current: '1.15.2');
    await u.load();
    expect(u.problem, 'The update to 1.16.0 didn\'t go through, so this is still 1.15.2. '
        'The installer waited for the app to close, but it didn\'t, so nothing was installed.');
    expect(folder.existsSync(), isFalse);
    expect(Updater.installerReason(''), contains('didn\'t get going'));
    expect(Updater.installerReason('2026-12-27 12:50:01.123   Exception message:\n2026-12-27 12:50:01.124   Error 5: Access is denied.\n'),
        'The installer stopped with: Error 5: Access is denied.');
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
    expect(Directory('${dir.path}/app/updates').existsSync(), isFalse);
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
    expect(Directory('${dir.path}/app/updates').existsSync(), isFalse);
  });

  test('a new version is noticed once, and the updates folder is empty afterwards', () async {
    final first = Updater(dir: dir, exePath: '', current: '1.15.1', clock: () => DateTime(2026, 12, 1));
    await first.load();
    expect(first.justUpdated, isFalse); // The first start with this isn't an update.
    Directory('${dir.path}/updates').createSync();
    File('${dir.path}/updates/TaskBlocks_1.15.2_x64-setup.exe').writeAsStringSync('x');

    final second = Updater(dir: dir, exePath: '', current: '1.15.2', clock: () => DateTime(2026, 12, 26, 18, 2));
    await second.load();
    expect(second.justUpdated, isTrue);
    expect(second.previous, '1.15.1');
    expect(second.since, DateTime(2026, 12, 26, 18, 2));
    expect(Directory('${dir.path}/updates').existsSync(), isFalse);

    final third = Updater(dir: dir, exePath: '', current: '1.15.2');
    await third.load();
    expect(third.justUpdated, isFalse);
    expect(third.previous, '1.15.1');
    expect(third.since, DateTime(2026, 12, 26, 18, 2));
  });

  test('1.20.1: the updates folder is next to the app; one left with the data is still read and removed', () async {
    final old = Directory('${dir.path}/updates')..createSync();
    File('${old.path}/pending.json').writeAsStringSync(jsonEncode({'to': '1.20.0'}));
    final u = Updater(dir: dir, exePath: '${dir.path}/app/task_blocks.exe', current: '1.19.1');
    await u.load();
    expect(u.problem, startsWith('The update to 1.20.0 didn\'t go through'));
    expect(old.existsSync(), isFalse);
    expect(Directory('${dir.path}/app/updates').existsSync(), isFalse); // Emptied until an update.
  });

  test('offline: quiet for the timed look, said after Look now', () async {
    final u = Updater(dir: dir, exePath: '', current: '1.15.2', client: MockClient((_) async => throw const SocketException('offline')));
    await u.load();
    expect(await u.check(quiet: true), isFalse);
    expect(u.problem, isNull);
    expect(await u.check(), isFalse);
    expect(u.problem, contains('couldn\'t be reached'));
  });

  test('rate limit in plain words', () async {
    final u = Updater(
        dir: dir,
        exePath: '',
        current: '1.15.2',
        client: MockClient((_) async => http.Response('', 403, headers: {'x-ratelimit-remaining': '0'})));
    await u.load();
    await u.check();
    expect(u.problem, contains('Try again in an hour'));
  });

  testWidgets('the box shows a new version, and the sidebar button', (tester) async {
    final u = Updater(dir: dir, exePath: '', current: '1.15.1');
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
