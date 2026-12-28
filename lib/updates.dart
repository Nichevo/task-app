import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'changelog.dart' show releases;

/// Item 126: the Windows app updates itself from Settings.
///
/// Every merge into main that passes the checks becomes a GitHub release with an installer
/// (`TaskBlocks_1.2.3_x64-setup.exe`, .github/workflows/build.yml). This looks for those a few
/// times a day, and on a click fetches the newest, checks it against the SHA-256 GitHub gives,
/// saves, starts the installer and closes. The installer (windows/installer/task_blocks.iss) waits
/// for the app to close, replaces it and opens it again. Nothing installs without a click.
///
/// Only two kinds of request are made: the list of versions and the installer. Nothing about the
/// person is sent. Its own file is `updates.json` in the app's folder, and downloads go to its own
/// `updates` folder.
class Updater extends ChangeNotifier {
  Updater({
    required this.dir,
    String? current,
    http.Client? client,
    Uri? api,
    this.clock = DateTime.now,
    this.startInstaller = _startDetached,
    this.isRunning = _isRunning,
    this.stop = _stop,
    String? exePath,
    this.installerStartWait = const Duration(seconds: 20),
  })  : current = current ?? releases.first.version,
        _client = client ?? http.Client(),
        api = api ?? testApi() ?? Uri.parse(repoApi),
        exePath = exePath ?? (kIsWeb ? '' : Platform.resolvedExecutable);

  /// The repository's API address; the installers must come from this repository.
  static const repoApi = 'https://api.github.com/repos/Nichevo/task-app';
  static const releasesPage = 'https://github.com/Nichevo/task-app/releases';
  static const _downloads = 'https://github.com/Nichevo/task-app/releases/download/';

  /// Only the Windows app updates itself; Android, the Mac and the iPad get builds another way.
  static bool get supported => !kIsWeb && Platform.isWindows;

  /// For the test on a real Windows machine (tool/update_check.ps1): a stand-in for GitHub on the
  /// same PC. Only `http://127.0.0.1:<port>` is accepted.
  static Uri? testApi([Map<String, String>? env]) {
    final v = (env ?? (kIsWeb ? const {} : Platform.environment))['TASKBLOCKS_UPDATE_URL'];
    if (v == null) return null;
    final u = Uri.tryParse(v);
    if (u == null || u.scheme != 'http' || u.host != '127.0.0.1' || !u.hasPort) return null;
    return u;
  }

  /// With the stand-in only: start the update by itself once one is found, as a click would.
  static bool testInstall([Map<String, String>? env]) =>
      testApi(env) != null && (env ?? Platform.environment)['TASKBLOCKS_UPDATE_TEST'] == 'install';

  static const every = Duration(hours: 6);
  static const afterFailure = Duration(minutes: 30);

  final Directory dir;
  final String current;
  final Uri api;
  final http.Client _client;
  final DateTime Function() clock;
  /// Starts the installer on its own; gives its process id.
  /// [environment] is added to the app's own.
  final Future<int> Function(String path, List<String> args, Map<String, String> environment) startInstaller;
  final Future<bool> Function(int pid) isRunning;
  final Future<void> Function(int pid) stop;

  /// This app's own exe, which the installer opens again if the update doesn't go through.
  final String exePath;

  /// How long the installer has to show it really runs (it starts its log) before the app gives up.
  final Duration installerStartWait;

  /// The installable versions as last fetched, newest first.
  List<AppRelease> list = [];
  DateTime? checkedAt;
  DateTime? _failedAt;

  /// Look for new versions a few times a day (on to begin with).
  bool auto = true;

  /// The version that ran before this one, and since when this one runs.
  String? previous;
  DateTime? since;

  /// Set at start when this is a new version since last time ("This is now version 1.2.3").
  bool justUpdated = false;

  bool checking = false;

  /// While fetching: 0 to 1. Null when not fetching.
  double? progress;

  /// Saved, the installer started, the app is closing.
  bool closing = false;

  /// What went wrong last, in plain words; null when fine.
  String? problem;

  /// The newest version, if it is newer than this one.
  AppRelease? get newer {
    final n = list.firstOrNull;
    return n != null && compareVersions(n.version, current) > 0 ? n : null;
  }

  /// The versions after this one, newest first.
  List<AppRelease> get whatsNew => [for (final r in list) if (compareVersions(r.version, current) > 0) r];

  /// This version's own release, for "what the last update brought".
  AppRelease? get thisOne => list.where((r) => r.version == current).firstOrNull;

  bool get busy => progress != null || closing;

  File get _file => File('${dir.path}/updates.json');
  /// 1.20.1: downloads, the installer's log and its temporary files go in an `updates` folder
  /// next to the app's exe (for the owner, under D:\TaskBlocks-windows), not among the tasks in
  /// %APPDATA%. Only if that folder can't be written to does it fall back to the app's data folder.
  Directory get _folder => _updates ?? _legacy;
  Directory? _updates;
  Directory get _legacy => Directory('${dir.path}/updates');

  Future<Directory> _pickFolder() async {
    if (exePath.isEmpty) return _legacy;
    final d = Directory('${File(exePath).parent.path}/updates');
    try {
      await d.create(recursive: true);
      final probe = File('${d.path}/.write-test');
      await probe.writeAsString('');
      await probe.delete();
      return d;
    } catch (_) {
      return _legacy;
    }
  }

  Timer? _timer;

  /// Reads what it knew, notes a new version, and starts looking (shortly, then every 6 hours).
  /// Never holds up starting the app.
  Future<void> start({Duration first = const Duration(seconds: 20)}) async {
    await load();
    if (auto) _schedule(first);
  }

  Future<void> load() async {
    Map<String, dynamic> j = const {};
    try {
      if (await _file.exists()) j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('updates.json: $e');
    }
    auto = j['auto'] as bool? ?? true;
    checkedAt = DateTime.tryParse(j['checkedAt'] as String? ?? '');
    list = [for (final r in j['list'] as List? ?? []) ?AppRelease.tryParse(r)];
    previous = j['previous'] as String?;
    since = DateTime.tryParse(j['since'] as String? ?? '');
    final last = j['current'] as String?;
    _updates = await _pickFolder();
    // Item 126 fix: an update that was started but didn't go through says so (also one started
    // by a version that kept its updates folder with the data).
    await _checkLastUpdate(_folder);
    if (problem == null && _folder.path != _legacy.path) await _checkLastUpdate(_legacy);
    // An installer left from before (updated, or stopped) is no longer needed.
    await _empty();
    if (_folder.path != _legacy.path) await _delete(_legacy);
    if (last != current) {
      // A new version (or the first start with this): note both and the time.
      justUpdated = last != null;
      if (last != null) previous = last;
      since = clock();
      await _save();
    }
    notifyListeners();
  }

  File get _pending => File('${_folder.path}/pending.json');
  File get _log => File('${_folder.path}/install.log');

  /// After an update was started: if this isn't the version it was to install, says why.
  Future<void> _checkLastUpdate(Directory folder) async {
    try {
      final pending = File('${folder.path}/pending.json'), logFile = File('${folder.path}/install.log');
      if (!await pending.exists()) return;
      final to = (jsonDecode(await pending.readAsString()) as Map)['to'] as String?;
      if (to == null || compareVersions(current, to) >= 0) return;
      final log = await logFile.exists() ? await logFile.readAsString() : '';
      problem = 'The update to $to didn\'t go through, so this is still $current. ${installerReason(log)}';
    } catch (e) {
      debugPrint('last update: $e');
    }
  }

  /// What an Inno Setup log says went wrong, in plain words.
  static String installerReason(String log) {
    if (log.contains('Task Blocks did not close')) {
      return 'The installer waited for the app to close, but it didn\'t, so nothing was installed.';
    }
    final lines = log.split('\n').map((l) => l.trim()).toList();
    final err = lines.lastWhere(
        (l) => RegExp(r'Exception message|Error|failed|denied|blocked', caseSensitive: false).hasMatch(l),
        orElse: () => '');
    if (err.isNotEmpty) {
      // Inno lines start with a date and time.
      return 'The installer stopped with: ${err.replaceFirst(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+\s+'), '')}';
    }
    if (log.isEmpty) return 'The installer didn\'t get going; Windows may have blocked it.';
    return 'The installer stopped part way without saying why.';
  }

  Future<void> _save() async {
    try {
      await dir.create(recursive: true);
      await _file.writeAsString(jsonEncode({
        'current': current,
        'previous': ?previous,
        'since': since?.toIso8601String(),
        'auto': auto,
        'checkedAt': checkedAt?.toIso8601String(),
        'list': [for (final r in list) r.toJson()],
      }));
    } catch (e) {
      debugPrint('updates.json: $e');
    }
  }

  void setAuto(bool on) {
    auto = on;
    _timer?.cancel();
    if (on) _schedule(const Duration(seconds: 2));
    notifyListeners();
    unawaited(_save());
  }

  void _schedule(Duration first) {
    _timer?.cancel();
    _timer = Timer(first, () async {
      await _quietCheck();
      _timer = Timer.periodic(const Duration(minutes: 30), (_) => _quietCheck());
    });
  }

  /// The timed look: at most every 6 hours, half an hour after a failure, and quiet when offline.
  Future<void> _quietCheck() async {
    if (!auto || busy) return;
    final now = clock();
    if (checkedAt != null && now.difference(checkedAt!) < every) return;
    if (_failedAt != null && now.difference(_failedAt!) < afterFailure) return;
    await check(quiet: true);
    if (testInstall() && newer != null) await install();
  }

  /// Fetches the list of versions. [quiet]: a failure isn't shown (being offline isn't an error
  /// unless the person pressed Look now).
  Future<bool> check({bool quiet = false}) async {
    if (checking) return false;
    checking = true;
    if (!quiet) problem = null;
    notifyListeners();
    try {
      list = await fetch();
      checkedAt = clock();
      _failedAt = null;
      if (quiet) problem = null;
      await _save();
      return true;
    } catch (e) {
      _failedAt = clock();
      if (!quiet) problem = describe(e);
      return false;
    } finally {
      checking = false;
      notifyListeners();
    }
  }

  /// The installable versions on GitHub, newest first.
  Future<List<AppRelease>> fetch() async {
    final r = await _client.get(api.replace(path: '${api.path}/releases', queryParameters: {'per_page': '50'}), headers: {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'TaskBlocks-Updater',
    }).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw UpdateError.http(r.statusCode, r.headers);
    final allowed = testApi() != null ? api.toString() : _downloads;
    return parseReleases(jsonDecode(r.body), allowed: allowed);
  }

  /// Saves and backs up everything before the installer starts; false (or an error) stops the update.
  Future<bool> Function() save = _noSave;

  /// Closes the app the usual way, after the installer has started.
  Future<void> Function() close = _noClose;

  static Future<bool> _noSave() async => false;
  static Future<void> _noClose() async {}

  /// Fetches the newest version, checks it, saves with [save] (stops if that fails), starts the
  /// installer and closes with [close]. A failure changes nothing and says why.
  Future<void> install() async {
    if (busy || checking) return; // One update at a time, also after a double click.
    problem = null;
    progress = 0;
    notifyListeners();
    File? part;
    try {
      // Ask again, so it is the newest version and its SHA-256 comes straight from GitHub.
      list = await fetch();
      checkedAt = clock();
      await _save();
      final r = newer;
      if (r == null) {
        progress = null;
        notifyListeners();
        return;
      }
      await _empty();
      await _folder.create(recursive: true);
      part = File('${_folder.path}/${r.fileName}.part');
      final req = http.Request('GET', r.url)..headers['User-Agent'] = 'TaskBlocks-Updater';
      final res = await _client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw UpdateError.http(res.statusCode, res.headers);
      final sink = part.openWrite();
      final digest = _DigestSink();
      final hash = sha256.startChunkedConversion(digest);
      var got = 0;
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
          hash.add(chunk);
          got += chunk.length;
          final p = r.size > 0 ? (got / r.size).clamp(0.0, 1.0) : 0.0;
          if ((p - progress!).abs() >= 0.01) {
            progress = p;
            notifyListeners();
          }
        }
      } finally {
        await sink.close();
        hash.close();
      }
      if (digest.value.toString() != r.sha256 || (r.size > 0 && got != r.size)) {
        throw const UpdateError('The download didn\'t match what GitHub published, so it was deleted and nothing was installed.');
      }
      final exe = await part.rename('${_folder.path}/${r.fileName}');
      part = null;
      closing = true;
      notifyListeners();
      bool saved;
      try {
        saved = await save();
      } catch (e) {
        debugPrint('save before update: $e');
        saved = false;
      }
      if (!saved) throw const UpdateError('Your tasks couldn\'t be saved, so nothing was installed. The app carries on as it was.');
      // 1.20.1: the installer unpacks a helper into TMP/TEMP. App Control on the owner's PC blocks
      // it in the normal Temp folder but allows the app's own updates folder, so it goes there.
      final tmp = Directory('${_folder.path}/tmp');
      await tmp.create(recursive: true);
      var tmpPath = tmp.absolute.path;
      if (!kIsWeb && Platform.isWindows) tmpPath = tmpPath.replaceAll('/', '\\');
      final int pid;
      try {
        pid = await startInstaller(exe.path, [
          '/VERYSILENT',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          '/UPDATE',
          '/RELAUNCH',
          '/LOG=${_log.path}',
          '/OLDEXE=$exePath',
          // Replace the copy that runs, wherever it was put (item 126 fix).
          if (exePath.isNotEmpty) '/DIR=${File(exePath).parent.path}',
        ], {'TMP': tmpPath, 'TEMP': tmpPath});
      } on ProcessException catch (e) {
        throw e.errorCode == blockedByPolicy ? const UpdateError(blockedText) : UpdateError('The installer couldn\'t be started (${e.message.trim()}), so nothing was installed.');
      }
      // Item 126 fix: the app stays open until the installer really runs. Its first part can be allowed
      // while Windows still blocks the part it unpacks; then it ends, or waits on a message, and
      // the update would close the app for nothing. The real installer starts its log at once.
      if (!await _installerStarted(pid)) {
        await stop(pid);
        throw const UpdateError(blockedText);
      }
      await _pending.writeAsString(jsonEncode({'to': r.version, 'at': clock().toIso8601String()}));
      await close();
    } catch (e) {
      if (part != null) {
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
      }
      await _empty();
      closing = false;
      problem = describe(e);
    } finally {
      progress = null;
      notifyListeners();
    }
  }

  Future<void> _empty() => _delete(_folder);

  Future<void> _delete(Directory d) async {
    try {
      if (await d.exists()) await d.delete(recursive: true);
    } catch (e) {
      debugPrint('updates folder: $e');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Waits for the installer's log; false if the installer ends or the log doesn't come.
  Future<bool> _installerStarted(int pid) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < installerStartWait) {
      if (await _log.exists()) return true;
      if (!await isRunning(pid)) return _log.exists();
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return _log.exists();
  }

  /// ERROR_SYSTEM_INTEGRITY_POLICY_VIOLATION: "An Application Control policy has blocked this file".
  static const blockedByPolicy = 4551;
  static const blockedText = 'Windows blocked the installer, so nothing was installed and the app carries on as it was. '
      'This is most likely Smart App Control, which stops apps that aren\'t signed.';

  static Future<int> _startDetached(String path, List<String> args, Map<String, String> environment) async {
    final p = await Process.start(path, args, environment: environment, mode: ProcessStartMode.detached);
    return p.pid;
  }

  static Future<bool> _isRunning(int pid) async {
    final r = await Process.run('tasklist', ['/FI', 'PID eq $pid', '/NH', '/FO', 'CSV']);
    return (r.stdout as String).contains('"$pid"');
  }

  static Future<void> _stop(int pid) async {
    try {
      await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
    } catch (e) {
      debugPrint('stop installer: $e');
    }
  }

  /// A failure in plain words.
  static String describe(Object e) => switch (e) {
        UpdateError(:final message) => message,
        TimeoutException() => 'GitHub took too long to answer. Try again in a while.',
        SocketException() || http.ClientException() || HandshakeException() =>
          'GitHub couldn\'t be reached. Check the internet connection and try again.',
        _ => 'Something went wrong ($e), so nothing was installed.',
      };
}

class UpdateError implements Exception {
  const UpdateError(this.message);

  factory UpdateError.http(int code, Map<String, String> headers) {
    if ((code == 403 || code == 429) && headers['x-ratelimit-remaining'] == '0') {
      return const UpdateError('GitHub is limiting how often this internet connection can ask. Try again in an hour.');
    }
    if (code == 404) return const UpdateError('GitHub couldn\'t find the versions page of this app.');
    return UpdateError('GitHub answered with an error ($code). Try again in a while.');
  }

  final String message;

  @override
  String toString() => message;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// One installable version on GitHub.
class AppRelease {
  const AppRelease({
    required this.version,
    required this.notes,
    required this.url,
    required this.size,
    required this.sha256,
    this.published,
  });

  final String version;

  /// The first line of the release notes: what is new, in words.
  final String notes;
  final DateTime? published;
  final Uri url;
  final int size;

  /// 64 hex characters.
  final String sha256;

  String get fileName => url.pathSegments.isEmpty ? 'setup.exe' : url.pathSegments.last;

  Map<String, dynamic> toJson() => {
        'version': version,
        'notes': notes,
        'published': published?.toIso8601String(),
        'url': url.toString(),
        'size': size,
        'sha256': sha256,
      };

  static AppRelease? tryParse(Object? j) {
    if (j is! Map) return null;
    final v = j['version'], u = Uri.tryParse(j['url'] as String? ?? ''), s = j['sha256'];
    if (v is! String || u == null || s is! String) return null;
    return AppRelease(
      version: v,
      notes: j['notes'] as String? ?? '',
      published: DateTime.tryParse(j['published'] as String? ?? ''),
      url: u,
      size: (j['size'] as num?)?.toInt() ?? 0,
      sha256: s,
    );
  }
}

final _tag = RegExp(r'^v(\d+)\.(\d+)\.(\d+)$');
final _digest = RegExp(r'^sha256:([0-9a-f]{64})$');

/// Turns GitHub's list of releases into installable versions, newest first. Skips drafts,
/// prereleases, tags that aren't v and three numbers, and releases without an installer from
/// [allowed] or without a SHA-256 for it.
List<AppRelease> parseReleases(Object? json, {required String allowed}) {
  final out = <AppRelease>[];
  for (final r in json is List ? json : const []) {
    if (r is! Map || r['draft'] == true || r['prerelease'] == true) continue;
    final m = _tag.firstMatch(r['tag_name'] as String? ?? '');
    if (m == null) continue;
    for (final a in r['assets'] as List? ?? const []) {
      if (a is! Map) continue;
      final name = a['name'] as String? ?? '';
      final url = a['browser_download_url'] as String? ?? '';
      final d = _digest.firstMatch((a['digest'] as String? ?? '').toLowerCase());
      if (!name.endsWith('-setup.exe') || d == null) continue;
      if (!url.toLowerCase().startsWith(allowed.toLowerCase())) continue;
      out.add(AppRelease(
        version: '${m[1]}.${m[2]}.${m[3]}',
        notes: _firstLine(r['body'] as String? ?? ''),
        published: DateTime.tryParse(r['published_at'] as String? ?? ''),
        url: Uri.parse(url),
        size: (a['size'] as num?)?.toInt() ?? 0,
        sha256: d[1]!,
      ));
      break;
    }
  }
  out.sort((a, b) => compareVersions(b.version, a.version));
  return out;
}

String _firstLine(String s) =>
    s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).firstOrNull ?? '';

/// Compares versions as numbers: 1.10.0 is newer than 1.9.0.
int compareVersions(String a, String b) {
  List<int> p(String v) => [for (final x in v.split('+').first.split('.')) int.tryParse(x) ?? 0];
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    final c = (i < x.length ? x[i] : 0).compareTo(i < y.length ? y[i] : 0);
    if (c != 0) return c;
  }
  return 0;
}
