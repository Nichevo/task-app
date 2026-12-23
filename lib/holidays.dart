/// Item 118: public holidays of New Zealand and China, worked out on the device (no internet).
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'models.dart';

/// What a country's holidays do: nothing, only show, or also count as days off in plans.
enum HolidayUse { off, show, skip }

/// The regions of New Zealand with their own anniversary day.
const nzRegions = {
  'auckland': 'Auckland, Northland, Waikato, Bay of Plenty',
  'wellington': 'Wellington, Manawatū-Whanganui',
  'nelson': 'Nelson, Tasman',
  'taranaki': 'Taranaki',
  'hawkesbay': 'Hawke\'s Bay',
  'marlborough': 'Marlborough',
  'canterbury': 'Canterbury (Christchurch)',
  'southcanterbury': 'South Canterbury',
  'otago': 'Otago',
  'southland': 'Southland',
  'westland': 'West Coast',
  'chatham': 'Chatham Islands',
  '': 'No anniversary day',
};

/// The holidays in force. Repeats and the Gantt arithmetic look here, as they don't have the
/// settings at hand; [AppStore] puts the settings in ([HolidayPrefs.useHolidays]).
class Holidays {
  Holidays._();

  static HolidayUse _nz = HolidayUse.off, _cn = HolidayUse.off;
  static String _region = '';
  static final _years = <int, Map<int, String>>{};
  static final _cnYears = <int, Map<int, String>>{};

  static void use({required HolidayUse nz, required HolidayUse cn, required String region}) {
    if (region != _region) _years.clear();
    _nz = nz;
    _cn = cn;
    _region = region;
  }

  static int _key(DateTime d) => d.month * 100 + d.day;
  static String? _nzOn(DateTime d) => (_years[d.year] ??= nzHolidays(d.year, _region))[_key(d)];
  static String? _cnOn(DateTime d) => (_cnYears[d.year] ??= cnHolidays(d.year))[_key(d)];

  /// Whether plans leave [d] out.
  static bool isOff(DateTime d) =>
      (_nz == HolidayUse.skip && _nzOn(d) != null) || (_cn == HolidayUse.skip && _cnOn(d) != null);

  /// Whether any holidays count as days off.
  static bool get skipping => _nz == HolidayUse.skip || _cn == HolidayUse.skip;

  /// Whether [d] is a holiday anywhere this knows of, whatever the settings.
  static bool isAny(DateTime d) => _nzOn(d) != null || _cnOn(d) != null;

  /// The names to show for [d] ("Christmas Day", "China: Spring Festival"), or null.
  static String? nameOf(DateTime d) {
    final nz = _nz == HolidayUse.off ? null : _nzOn(d);
    final cn = _cn == HolidayUse.off ? null : _cnOn(d);
    if (nz == null && cn == null) return null;
    return [?nz, if (cn != null) 'China: $cn'].join(' · ');
  }
}

/// The holiday settings (synced, in [AppData.helperPrefs]).
extension HolidayPrefs on AppData {
  /// New Zealand's days off count from the start; tests turn that off, as many go by today's date.
  @visibleForTesting
  static HolidayUse nzDefault = HolidayUse.skip;

  HolidayUse _use(String key, HolidayUse or) => HolidayUse.values.asNameMap()[helperPrefs[key]] ?? or;

  HolidayUse get nzHolidayUse => _use('nzHolidays', nzDefault);
  set nzHolidayUse(HolidayUse v) {
    helperPrefs['nzHolidays'] = v.name;
    useHolidays();
  }

  HolidayUse get cnHolidayUse => _use('cnHolidays', HolidayUse.off);
  set cnHolidayUse(HolidayUse v) {
    helperPrefs['cnHolidays'] = v.name;
    useHolidays();
  }

  /// Whose anniversary day (a key of [nzRegions]).
  String get nzRegion => helperPrefs['nzRegion'] as String? ?? 'auckland';
  set nzRegion(String v) {
    helperPrefs['nzRegion'] = v;
    useHolidays();
  }

  void useHolidays() => Holidays.use(nz: nzHolidayUse, cn: cnHolidayUse, region: nzRegion);
}

DateTime _easter(int y) {
  final a = y % 19, b = y ~/ 100, c = y % 100;
  final h = (19 * a + b - b ~/ 4 - (b - (b + 8) ~/ 25 + 1) ~/ 3 + 15) % 30;
  final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;
  return DateTime(y, n ~/ 31, n % 31 + 1);
}

/// Matariki, set by law up to 2052 (Te Kāhui o Matariki Public Holiday Act 2022).
const _matariki = {
  2022: 624, 2023: 714, 2024: 628, 2025: 620, 2026: 710, 2027: 625, 2028: 714, 2029: 706, 2030: 621, 2031: 711, //
  2032: 702, 2033: 624, 2034: 707, 2035: 629, 2036: 718, 2037: 710, 2038: 625, 2039: 715, 2040: 706, 2041: 719, //
  2042: 711, 2043: 703, 2044: 624, 2045: 707, 2046: 629, 2047: 719, 2048: 703, 2049: 625, 2050: 715, 2051: 630, 2052: 621,
};

/// New Zealand's public holidays in [y] (month * 100 + day: name) with the anniversary day of
/// [region]. A holiday on a weekend is there twice: on its day and on the weekday it moves to.
Map<int, String> nzHolidays(int y, [String region = '']) {
  final out = <int, String>{};
  void add(DateTime d, String name) => out.putIfAbsent(d.month * 100 + d.day, () => name);

  /// The [n]th [weekday] from day [from] of [month] on.
  DateTime nth(int month, int weekday, int n, [int from = 1]) {
    final d = DateTime(y, month, from);
    return DateTime(y, month, from + (weekday - d.weekday + 7) % 7 + 7 * (n - 1));
  }

  /// The Monday nearest to a date.
  DateTime nearest(int month, int day) {
    final wd = DateTime(y, month, day).weekday;
    return DateTime(y, month, day + (wd <= 4 ? 1 - wd : 8 - wd));
  }

  /// Two days in a row: one on a weekend moves past the weekend, and past the other.
  void pair(DateTime a, String an, String bn) {
    final b = DateTime(y, a.month, a.day + 1);
    add(a, an);
    add(b, bn);
    DateTime plus(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
    // Saturday and Sunday: Monday and Tuesday. Sunday and Monday: the first goes to Tuesday.
    if (a.weekday >= DateTime.saturday) add(plus(a, 2), '$an (day off)');
    if (b.weekday >= DateTime.saturday) add(plus(b, 2), '$bn (day off)');
  }

  void toMonday(DateTime d, String name) {
    add(d, name);
    if (d.weekday >= DateTime.saturday) add(DateTime(y, d.month, d.day + 8 - d.weekday), '$name (day off)');
  }

  final easter = _easter(y);
  final easterMonday = DateTime(y, easter.month, easter.day + 1);
  final labour = nth(10, DateTime.monday, 4);
  pair(DateTime(y, 1, 1), 'New Year\'s Day', 'Day after New Year\'s Day');
  toMonday(DateTime(y, 2, 6), 'Waitangi Day');
  add(DateTime(y, easter.month, easter.day - 2), 'Good Friday');
  add(easterMonday, 'Easter Monday');
  toMonday(DateTime(y, 4, 25), 'Anzac Day');
  add(nth(6, DateTime.monday, 1), 'King\'s Birthday');
  if (_matariki[y] case final m?) out[m] = 'Matariki';
  add(labour, 'Labour Day');
  pair(DateTime(y, 12, 25), 'Christmas Day', 'Boxing Day');

  final (DateTime?, String) own = switch (region) {
    'auckland' => (nearest(1, 29), 'Auckland Anniversary Day'),
    'wellington' => (nearest(1, 22), 'Wellington Anniversary Day'),
    'nelson' => (nearest(2, 1), 'Nelson Anniversary Day'),
    'taranaki' => (nth(3, DateTime.monday, 2), 'Taranaki Anniversary Day'),
    'hawkesbay' => (DateTime(y, 10, labour.day - 3), 'Hawke\'s Bay Anniversary Day'),
    'marlborough' => (DateTime(y, 10, labour.day + 7), 'Marlborough Anniversary Day'),
    // The second Friday after the first Tuesday of November.
    'canterbury' => (DateTime(y, 11, nth(11, DateTime.tuesday, 1).day + 10), 'Canterbury Anniversary Day'),
    'southcanterbury' => (nth(9, DateTime.monday, 4), 'South Canterbury Anniversary Day'),
    'otago' => (nearest(3, 23) == easterMonday ? DateTime(y, easterMonday.month, easterMonday.day + 1) : nearest(3, 23), 'Otago Anniversary Day'),
    'southland' => (DateTime(y, easterMonday.month, easterMonday.day + 1), 'Southland Anniversary Day'),
    'westland' => (nearest(12, 1), 'Westland Anniversary Day'),
    'chatham' => (nearest(11, 30), 'Chatham Islands Anniversary Day'),
    _ => (null, ''),
  };
  if (own.$1 case final d?) add(d, own.$2);
  return out;
}

/// China's days off as the State Council announced them, weekends in between included. It
/// announces a year in the November before; add the next one here.
const _cnAnnounced = {
  2026: [
    (101, 103, 'New Year'),
    (215, 223, 'Spring Festival'),
    (404, 406, 'Qingming Festival'),
    (501, 505, 'Labour Day'),
    (619, 621, 'Dragon Boat Festival'),
    (925, 927, 'Mid-Autumn Festival'),
    (1001, 1007, 'National Day'),
  ],
  2027: [
    (101, 103, 'New Year'),
    (205, 213, 'Spring Festival'),
    (403, 405, 'Qingming Festival'),
    (501, 505, 'Labour Day'),
    (609, 609, 'Dragon Boat Festival'),
    (915, 915, 'Mid-Autumn Festival'),
    (1001, 1007, 'National Day'),
  ],
};

/// The last year with announced dates for China.
final cnAnnouncedUntil = _cnAnnounced.keys.last;

/// Lunar New Year, Dragon Boat and Mid-Autumn days, for the years not announced yet.
const _cnLunar = {
  2028: (126, 528, 1003), 2029: (213, 616, 922), 2030: (203, 605, 912), 2031: (123, 624, 1001), //
  2032: (211, 612, 919), 2033: (131, 601, 908), 2034: (219, 620, 927), 2035: (208, 610, 916), //
  2036: (128, 530, 1004), 2037: (215, 618, 924), 2038: (204, 607, 913), 2039: (124, 527, 1002), 2040: (212, 614, 920),
};

/// China's public holidays in [y] (month * 100 + day: name): as announced, else the usual days
/// marked "expected". Weekends that are worked to make up for them are not in here.
Map<int, String> cnHolidays(int y) {
  final out = <int, String>{};
  void span(DateTime from, int days, String name) {
    for (var i = 0; i < days; i++) {
      final d = DateTime(from.year, from.month, from.day + i);
      out.putIfAbsent(d.month * 100 + d.day, () => name);
    }
  }

  /// One day, and the Monday after when it is on a weekend.
  void single(DateTime d, String name) => span(d, d.weekday >= DateTime.saturday ? 9 - d.weekday : 1, name);

  final known = _cnAnnounced[y];
  if (known != null) {
    for (final (from, to, name) in known) {
      final a = DateTime(y, from ~/ 100, from % 100), b = DateTime(y, to ~/ 100, to % 100);
      span(a, DateTime.utc(y, b.month, b.day).difference(DateTime.utc(y, a.month, a.day)).inDays + 1, name);
    }
    return out;
  }
  final lunar = _cnLunar[y];
  if (lunar == null) return out;
  DateTime day(int md) => DateTime(y, md ~/ 100, md % 100);
  single(DateTime(y), 'New Year (expected)');
  // New Year's Eve and the seven days from New Year's Day.
  final spring = day(lunar.$1);
  span(DateTime(y, spring.month, spring.day - 1), 8, 'Spring Festival (expected)');
  final yy = y % 100;
  single(DateTime(y, 4, (yy * 0.2422 + 4.81).floor() - yy ~/ 4), 'Qingming Festival (expected)');
  span(DateTime(y, 5), 5, 'Labour Day (expected)');
  single(day(lunar.$2), 'Dragon Boat Festival (expected)');
  span(DateTime(y, 10), 7, 'National Day (expected)');
  single(day(lunar.$3), 'Mid-Autumn Festival (expected)');
  return out;
}
