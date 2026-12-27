import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:attendmate/features/attendance/attendance_calculator.dart';
import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/attendance/attendance_provider.dart';
import 'package:attendmate/features/calendar/calendar_screen.dart';
import 'package:attendmate/features/calendar/calendar_status_picker.dart';
import 'package:attendmate/features/calendar/calendar_utils.dart';
import 'package:attendmate/features/semester/semester_model.dart';
import 'package:attendmate/features/semester/semester_provider.dart';
import 'package:attendmate/features/settings/time_format_provider.dart';
import 'package:attendmate/features/subject/subject_model.dart';
import 'package:attendmate/features/subject/subject_provider.dart';

/// In-memory AttendanceProvider used by the embedded calendar widget tests.
class _FakeAttendanceProvider extends AttendanceProvider {
  _FakeAttendanceProvider(this._records);

  final List<Attendance> _records;

  @override
  List<Attendance> get attendanceRecords => _records;

  @override
  bool get isLoading => false;

  @override
  Future<void> markAttendance(
    String subjectId,
    DateTime date,
    AttendanceStatus status, {
    String? slotKey,
  }) async {
    _records.removeWhere((record) =>
        record.subjectId == subjectId &&
        CalendarUtils.isSameDay(record.date, date) &&
        (record.slotKey ?? '') == (slotKey ?? ''));
    _records.add(Attendance(
      subjectId: subjectId,
      date: date,
      status: status,
      slotKey: slotKey,
    ));
    notifyListeners();
  }

  @override
  Future<void> deleteRecordForSubjectOnDate(
    String subjectId,
    DateTime date, {
    String? slotKey,
  }) async {
    _records.removeWhere((record) =>
        record.subjectId == subjectId &&
        CalendarUtils.isSameDay(record.date, date) &&
        (record.slotKey ?? '') == (slotKey ?? ''));
    notifyListeners();
  }
}

class _RangeCall {
  const _RangeCall({
    required this.startDate,
    required this.endDate,
    required this.status,
    required this.subjectId,
  });

  final DateTime startDate;
  final DateTime endDate;
  final AttendanceStatus status;
  final String? subjectId;
}

/// In-memory SubjectProvider that records range applications and applies
/// them to the fake AttendanceProvider instead of touching sqflite.
class _FakeSubjectProvider extends SubjectProvider {
  _FakeSubjectProvider(this._attendance, this._subjects) : super(_attendance);

  final _FakeAttendanceProvider _attendance;
  final List<Subject> _subjects;
  final List<_RangeCall> rangeCalls = [];

  @override
  List<Subject> get subjects => _subjects;

  @override
  bool get isLoading => false;

  @override
  void scheduleAutoSync() {}

  @override
  Future<int> applyAttendanceStatusToRange({
    required DateTime startDate,
    required DateTime endDate,
    required AttendanceStatus status,
    String? subjectId,
  }) async {
    rangeCalls.add(_RangeCall(
      startDate: startDate,
      endDate: endDate,
      status: status,
      subjectId: subjectId,
    ));
    final scoped = subjectId == null
        ? _subjects
        : _subjects.where((subject) => subject.id == subjectId).toList();
    var written = 0;
    for (final subject in scoped) {
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: startDate,
        endDate: endDate,
        status: status,
      );
      for (final record in records) {
        await _attendance.markAttendance(
          record.subjectId,
          record.date,
          record.status,
          slotKey: record.slotKey,
        );
        written++;
      }
    }
    return written;
  }
}

class _FakeSemesterProvider extends SemesterProvider {
  _FakeSemesterProvider(this._semester, {this.semesterEnded = false});

  final Semester? _semester;
  final bool semesterEnded;

  @override
  Semester? get semester => _semester;

  @override
  bool get isLoading => false;

  @override
  bool get hasSemesterStarted => true;

  @override
  bool get hasSemesterEnded => semesterEnded;

  @override
  bool get isSemesterActive => !semesterEnded;
}

class _Harness {
  _Harness({
    required this.attendance,
    required this.subjectProvider,
    required this.semesterProvider,
    required this.timeFormatProvider,
    required this.subject,
    required this.semester,
  });

  final _FakeAttendanceProvider attendance;
  final _FakeSubjectProvider subjectProvider;
  final _FakeSemesterProvider semesterProvider;
  final TimeFormatProvider timeFormatProvider;
  final Subject subject;
  final Semester semester;

  List<Attendance> get records => attendance.attendanceRecords;
  List<_RangeCall> get rangeCalls => subjectProvider.rangeCalls;
}

Future<_Harness> _pumpCalendar(
  WidgetTester tester, {
  required Subject subject,
  required Semester semester,
  List<Attendance> records = const [],
  bool semesterEnded = false,
}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final attendance = _FakeAttendanceProvider(List<Attendance>.from(records));
  final subjectProvider = _FakeSubjectProvider(attendance, [subject]);
  final semesterProvider =
      _FakeSemesterProvider(semester, semesterEnded: semesterEnded);
  final timeFormatProvider = TimeFormatProvider();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AttendanceProvider>.value(value: attendance),
        ChangeNotifierProvider<SubjectProvider>.value(value: subjectProvider),
        ChangeNotifierProvider<SemesterProvider>.value(value: semesterProvider),
        ChangeNotifierProvider<TimeFormatProvider>.value(
            value: timeFormatProvider),
      ],
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarScreen(subjectId: subject.id, embedded: true),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return _Harness(
    attendance: attendance,
    subjectProvider: subjectProvider,
    semesterProvider: semesterProvider,
    timeFormatProvider: timeFormatProvider,
    subject: subject,
    semester: semester,
  );
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

List<DateTime> _pastWeekdays(DateTime today, int count) {
  final dates = <DateTime>[];
  var date = _addDays(today, -1);
  while (dates.length < count) {
    if (date.weekday != DateTime.sunday) dates.add(date);
    date = _addDays(date, -1);
  }
  return dates;
}

List<DateTime> _futureWeekdays(DateTime today, int count) {
  final dates = <DateTime>[];
  var date = _addDays(today, 1);
  while (dates.length < count) {
    if (date.weekday != DateTime.sunday) dates.add(date);
    date = _addDays(date, 1);
  }
  return dates;
}

TimeSlot _slotOn(DateTime date, int startHour) {
  return TimeSlot(
    day: DayOfWeek.values[date.weekday - 1],
    startTime: TimeOfDay(hour: startHour, minute: 0),
    endTime: TimeOfDay(hour: startHour + 1, minute: 0),
    specificDate: date,
  );
}

Subject _subject(List<TimeSlot> schedule, {String id = 'dbms', String name = 'DBMS'}) {
  return Subject(
    id: id,
    name: name,
    acronym: name,
    color: Colors.indigo,
    schedule: schedule,
  );
}

Semester _semesterFor(DateTime today) {
  return Semester(
    startDate: _addDays(today, -6),
    endDate: _addDays(today, 7),
    targetPercentage: 75,
  );
}

Attendance _recordOn(
  Subject subject,
  DateTime date,
  int hour,
  AttendanceStatus status,
) {
  return Attendance(
    subjectId: subject.id,
    date: date,
    status: status,
    slotKey: _slotOn(date, hour).slotKey,
  );
}

String _lectureKey(DateTime date, int hour) =>
    '${AttendanceCalculator.dateKey(date)}|${_slotOn(date, hour).slotKey}';

String _textByKey(WidgetTester tester, Key key) {
  final text = tester.widget<Text>(find.byKey(key));
  return text.data ?? text.textSpan?.toPlainText() ?? '';
}

AttendanceStatusChip _chip(WidgetTester tester, String lectureKey) {
  return tester.widget<AttendanceStatusChip>(
    find.byKey(ValueKey('calendar-status-chip-$lectureKey')),
  );
}

Future<void> _tapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  expect(finder, findsOneWidget, reason: 'expected one widget for $key');
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Selects a day cell, navigating back to today's month first when needed.
Future<void> _selectDate(WidgetTester tester, DateTime date) async {
  final today = _today();
  final targetKey = ValueKey('calendar-day-${AttendanceCalculator.dateKey(date)}');
  if (find.byKey(targetKey).evaluate().isEmpty) {
    final todayButton = find.byKey(const ValueKey('calendar-today'));
    if (todayButton.evaluate().isNotEmpty) {
      await tester.ensureVisible(todayButton);
      await tester.pumpAndSettle();
      await tester.tap(todayButton);
      await tester.pumpAndSettle();
    }
    final targetMonth = date.year * 12 + date.month;
    final todayMonth = today.year * 12 + today.month;
    final navKey = targetMonth < todayMonth
        ? const ValueKey('calendar-prev-month')
        : const ValueKey('calendar-next-month');
    var guard = 0;
    while (find.byKey(targetKey).evaluate().isEmpty && guard < 3) {
      final button = find.byKey(navKey);
      expect(button, findsOneWidget, reason: 'month navigation for $date');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      guard++;
    }
  }
  final cell = find.byKey(targetKey);
  expect(cell, findsOneWidget, reason: 'day cell for $date');
  await tester.ensureVisible(cell);
  await tester.pumpAndSettle();
  await tester.tap(cell);
  await tester.pumpAndSettle();
}

Finder _inRow(String lectureKey, String text) {
  return find.descendant(
    of: find.byKey(ValueKey('calendar-lecture-$lectureKey')),
    matching: find.text(text),
  );
}

/// SubjectProvider debounces a notification refresh 1s after attendance changes.
/// Advance fake time so that timer fires before the test ends.
Future<void> _flushProviderTimers(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('embedded calendar renders metrics, legend, two-lecture day and chips',
      (tester) async {
    final today = _today();
    final pastDate = _pastWeekdays(today, 1).single;
    final futureDates = _futureWeekdays(today, 2);
    final twoLectureDay = futureDates[0];
    final laterDay = futureDates[1];
    final pastSlot = _slotOn(pastDate, 10);
    final slotA = _slotOn(twoLectureDay, 10);
    final slotB = _slotOn(twoLectureDay, 12);
    final laterSlot = _slotOn(laterDay, 10);
    final subject = _subject([pastSlot, slotA, slotB, laterSlot]);
    final semester = _semesterFor(today);
    final harness = await _pumpCalendar(
      tester,
      subject: subject,
      semester: semester,
      records: [_recordOn(subject, pastDate, 10, AttendanceStatus.attended)],
    );

    // ---- Initial metrics, legend and toggles ----
    expect(find.byKey(const ValueKey('subject-calendar-embedded')), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: 100.0%');
    expect(find.text('1 held · 1 attended'), findsOneWidget);
    expect(find.text('H/A: 1/1'), findsOneWidget);
    expect(find.text('R left: 3'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-reachable-message')),
        'Need 2 of 3 to reach 75%');
    expect(find.byKey(const ValueKey('calendar-unreachable-message')), findsNothing);
    for (final label in [
      'Present',
      'Absent',
      'Holiday',
      'Prep Leave',
      'Mid-Sem',
      'End-Sem',
      'Lab PoE',
      'Sunday',
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'legend label $label');
    }
    expect(find.text('Can bunk'), findsOneWidget);
    expect(find.text('Simulate bunk'), findsOneWidget);
    expect(find.text('No lectures on this day.'), findsOneWidget);
    expect(harness.records.length, 1);

    // ---- Two-lecture day shows both times and unmarked chips ----
    await _selectDate(tester, twoLectureDay);
    final keyA = _lectureKey(twoLectureDay, 10);
    final keyB = _lectureKey(twoLectureDay, 12);
    final keyLater = _lectureKey(laterDay, 10);
    expect(find.byKey(ValueKey('calendar-lecture-$keyA')), findsOneWidget);
    expect(find.byKey(ValueKey('calendar-lecture-$keyB')), findsOneWidget);
    expect(_inRow(keyA, '10:00 - 11:00'), findsOneWidget);
    expect(_inRow(keyB, '12:00 - 13:00'), findsOneWidget);
    expect(_chip(tester, keyA).status, isNull);
    expect(_chip(tester, keyB).status, isNull);
    expect(_inRow(keyA, 'Mark'), findsOneWidget);
    expect(_inRow(keyB, 'Mark'), findsOneWidget);

    // ---- Can bunk: summary, roles and no record writes ----
    await _tapKey(tester, const ValueKey('calendar-toggle-canBunk'));
    expect(find.byKey(const ValueKey('calendar-can-bunk-summary')), findsOneWidget);
    expect(find.text('Can bunk plan'), findsOneWidget);
    expect(find.text('Projected: 75.0%'), findsOneWidget);
    expect(find.text('Skippable: 1'), findsOneWidget);
    expect(find.text('Must attend: 2'), findsOneWidget);
    expect(find.text('Skippable'), findsOneWidget); // legend
    expect(find.text('Fixed'), findsOneWidget); // legend
    // Both lectures on the selected day are must-attend; the later day is skippable.
    expect(_inRow(keyA, 'Must attend'), findsOneWidget);
    expect(_inRow(keyB, 'Must attend'), findsOneWidget);
    await _selectDate(tester, laterDay);
    expect(_inRow(keyLater, 'Skippable'), findsOneWidget);
    await _selectDate(tester, twoLectureDay);
    expect(harness.records.length, 1, reason: 'Can bunk must not write records');
    expect(harness.records.single.status, AttendanceStatus.attended);

    // Toggle Can bunk off again.
    await _tapKey(tester, const ValueKey('calendar-toggle-canBunk'));
    expect(find.byKey(const ValueKey('calendar-can-bunk-summary')), findsNothing);
    expect(find.text('Can bunk plan'), findsNothing);

    // ---- Simulate bunk: plan, projection, recovery and reset ----
    await _tapKey(tester, const ValueKey('calendar-toggle-simulate'));
    expect(find.byKey(const ValueKey('calendar-simulate-summary')), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 100.0%');
    expect(find.text('Projected attended/held: 4/4'), findsOneWidget);
    expect(find.text('Planned bunks: 0'), findsOneWidget);
    expect(find.text('Must attend: 0'), findsOneWidget);
    expect(find.text('Optional: 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-recovery-impossible')), findsNothing);
    expect(_inRow(keyA, 'Optional'), findsOneWidget);
    expect(_inRow(keyB, 'Optional'), findsOneWidget);
    expect(_inRow(keyA, 'Tap to plan a bunk'), findsOneWidget);
    expect(_inRow(keyB, 'Tap to plan a bunk'), findsOneWidget);

    // Plan the first of the two same-day future lectures.
    await _tapKey(tester, ValueKey('calendar-lecture-$keyA'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 75.0%');
    expect(find.text('Projected attended/held: 3/4'), findsOneWidget);
    expect(find.text('Planned bunks: 1'), findsOneWidget);
    expect(find.text('Must attend: 2'), findsOneWidget);
    expect(find.text('Optional: 0'), findsOneWidget);
    expect(_inRow(keyA, 'Planned bunk'), findsOneWidget);
    expect(_inRow(keyA, 'Planned bunk · tap to undo'), findsOneWidget);
    expect(_inRow(keyB, 'Must attend'), findsOneWidget);
    expect(harness.records.length, 1, reason: 'planning must not write records');

    // Plan the second lecture too: projection drops below 75% and recovery
    // becomes impossible with a maximum of 50%.
    await _tapKey(tester, ValueKey('calendar-lecture-$keyB'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 50.0%');
    expect(find.text('Projected attended/held: 2/4'), findsOneWidget);
    expect(find.text('Planned bunks: 2'), findsOneWidget);
    expect(find.text('Must attend: 1'), findsOneWidget);
    expect(find.text('Optional: 0'), findsOneWidget);
    final impossible = find.byKey(const ValueKey('calendar-recovery-impossible'));
    expect(impossible, findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('maximum attendance is 50.0%'));
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('Contact your HOD.'));
    expect(_inRow(keyB, 'Planned bunk'), findsOneWidget);
    expect(harness.records.length, 1, reason: 'planning must not write records');

    // Reset clears planned bunks and restores the all-future-attended projection.
    await _tapKey(tester, const ValueKey('calendar-reset-simulation'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 100.0%');
    expect(find.text('Projected attended/held: 4/4'), findsOneWidget);
    expect(find.text('Planned bunks: 0'), findsOneWidget);
    expect(find.text('Must attend: 0'), findsOneWidget);
    expect(find.text('Optional: 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-recovery-impossible')), findsNothing);
    expect(_inRow(keyA, 'Tap to plan a bunk'), findsOneWidget);
    expect(_inRow(keyB, 'Tap to plan a bunk'), findsOneWidget);
    expect(harness.records.length, 1, reason: 'reset must not write records');

    // Metrics are unaffected by any simulation interaction.
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: 100.0%');
    expect(find.text('H/A: 1/1'), findsOneWidget);
    expect(find.text('R left: 3'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-reachable-message')),
        'Need 2 of 3 to reach 75%');
  });

  testWidgets('unreachable metrics, can-bunk max projection and recovery at 20%',
      (tester) async {
    final today = _today();
    final pastDates = _pastWeekdays(today, 3);
    final futureDates = _futureWeekdays(today, 1);
    final futureDay = futureDates.single;
    final schedule = <TimeSlot>[
      _slotOn(pastDates[0], 10),
      _slotOn(pastDates[1], 10),
      _slotOn(pastDates[2], 10),
      _slotOn(futureDay, 10),
      _slotOn(futureDay, 12),
    ];
    final subject = _subject(schedule);
    final semester = _semesterFor(today);
    final records = [
      _recordOn(subject, pastDates[0], 10, AttendanceStatus.attended),
      _recordOn(subject, pastDates[1], 10, AttendanceStatus.absent),
      _recordOn(subject, pastDates[2], 10, AttendanceStatus.absent),
    ];
    final harness = await _pumpCalendar(
      tester,
      subject: subject,
      semester: semester,
      records: records,
    );

    // 1 attended / 3 held, 2 remaining -> 33.3% now, max 3/5 = 60%.
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: 33.3%');
    expect(find.text('3 held · 1 attended'), findsOneWidget);
    expect(find.text('H/A: 3/1'), findsOneWidget);
    expect(find.text('R left: 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-reachable-message')), findsNothing);
    expect(_textByKey(tester, const ValueKey('calendar-unreachable-message')),
        '75% not reachable — max 60.0%');
    expect(find.text('Contact your HOD.'), findsOneWidget);

    // Can bunk: both remaining lectures are must-attend; max is 60%.
    await _tapKey(tester, const ValueKey('calendar-toggle-canBunk'));
    expect(find.text('Projected: 60.0%'), findsOneWidget);
    expect(find.text('Skippable: 0'), findsOneWidget);
    expect(find.text('Must attend: 2'), findsOneWidget);
    expect(harness.records.length, 3);

    // Simulate: baseline projection is already below 75% -> recovery impossible.
    await _tapKey(tester, const ValueKey('calendar-toggle-simulate'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 60.0%');
    expect(find.text('Projected attended/held: 3/5'), findsOneWidget);
    expect(find.text('Planned bunks: 0'), findsOneWidget);
    expect(find.text('Must attend: 2'), findsOneWidget);
    expect(find.text('Optional: 0'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('maximum attendance is 60.0%'));

    // Planning both future bunks drops the maximum to 20% (1 attended / 5 held).
    await _selectDate(tester, futureDay);
    final keyA = _lectureKey(futureDay, 10);
    final keyB = _lectureKey(futureDay, 12);
    await _tapKey(tester, ValueKey('calendar-lecture-$keyA'));
    await _tapKey(tester, ValueKey('calendar-lecture-$keyB'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 20.0%');
    expect(find.text('Projected attended/held: 1/5'), findsOneWidget);
    expect(find.text('Planned bunks: 2'), findsOneWidget);
    expect(find.text('Must attend: 0'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('maximum attendance is 20.0%'));
    expect(harness.records.length, 3, reason: 'simulation must not write records');

    // Reset restores the 60% baseline projection.
    await _tapKey(tester, const ValueKey('calendar-reset-simulation'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 60.0%');
    expect(find.text('Planned bunks: 0'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('maximum attendance is 60.0%'));
  });

  testWidgets('no held lectures shows Current dash and 0% recovery maximum',
      (tester) async {
    final today = _today();
    final futureDay = _futureWeekdays(today, 1).single;
    final subject = _subject([
      _slotOn(futureDay, 10),
      _slotOn(futureDay, 12),
    ]);
    final semester = _semesterFor(today);
    final harness = await _pumpCalendar(
      tester,
      subject: subject,
      semester: semester,
    );

    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: —');
    expect(find.text('No lectures yet'), findsOneWidget);
    expect(find.text('H/A: 0/0'), findsOneWidget);
    expect(find.text('R left: 2'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-reachable-message')),
        'Need 2 of 2 to reach 75%');

    await _tapKey(tester, const ValueKey('calendar-toggle-canBunk'));
    expect(find.text('Projected: 100.0%'), findsOneWidget);
    expect(find.text('Skippable: 0'), findsOneWidget);
    expect(find.text('Must attend: 2'), findsOneWidget);

    await _tapKey(tester, const ValueKey('calendar-toggle-simulate'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 100.0%');
    expect(find.text('Projected attended/held: 2/2'), findsOneWidget);
    expect(find.text('Optional: 2'), findsOneWidget);

    await _selectDate(tester, futureDay);
    await _tapKey(tester, ValueKey('calendar-lecture-${_lectureKey(futureDay, 10)}'));
    await _tapKey(tester, ValueKey('calendar-lecture-${_lectureKey(futureDay, 12)}'));
    expect(_textByKey(tester, const ValueKey('calendar-simulated-projection')),
        'Projected: 0.0%');
    expect(find.text('Projected attended/held: 0/2'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('maximum attendance is 0.0%'));
    expect(_textByKey(tester, const ValueKey('calendar-recovery-impossible')),
        contains('Contact your HOD.'));
    expect(harness.records, isEmpty);
  });

  testWidgets('new statuses render on lecture chips and the status picker writes records',
      (tester) async {
    final today = _today();
    final pastDates = _pastWeekdays(today, 2);
    final futureDates = _futureWeekdays(today, 4);
    var nextSunday = _addDays(today, 1);
    while (nextSunday.weekday != DateTime.sunday) {
      nextSunday = _addDays(nextSunday, 1);
    }
    final prepDate = pastDates[0];
    final holidayDate = pastDates[1];
    final midSemDate = futureDates[0];
    final endSemDate = futureDates[1];
    final labPoeDate = futureDates[2];
    final pickDate = futureDates[3];
    final subject = _subject([
      _slotOn(prepDate, 10),
      _slotOn(holidayDate, 10),
      _slotOn(midSemDate, 10),
      _slotOn(endSemDate, 10),
      _slotOn(labPoeDate, 10),
      _slotOn(pickDate, 10),
      _slotOn(nextSunday, 10),
    ]);
    final semester = _semesterFor(today);
    final records = [
      _recordOn(subject, prepDate, 10, AttendanceStatus.preparationLeave),
      _recordOn(subject, holidayDate, 10, AttendanceStatus.cancelled),
      _recordOn(subject, midSemDate, 10, AttendanceStatus.midSemesterExam),
      _recordOn(subject, endSemDate, 10, AttendanceStatus.endSemesterExam),
      _recordOn(subject, labPoeDate, 10, AttendanceStatus.labPoeExam),
    ];
    final harness = await _pumpCalendar(
      tester,
      subject: subject,
      semester: semester,
      records: records,
    );

    // Six excluded lectures (incl. automatic Sunday), one unmarked future lecture.
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: —');
    expect(find.text('H/A: 0/0'), findsOneWidget);
    expect(find.text('R left: 1'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-reachable-message')),
        'Need 1 of 1 to reach 75%');
    for (final label in [
      'Prep Leave',
      'Mid-Sem',
      'End-Sem',
      'Lab PoE',
      'Sunday',
      'Holiday',
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'legend label $label');
    }

    await _selectDate(tester, prepDate);
    expect(_chip(tester, _lectureKey(prepDate, 10)).status,
        AttendanceStatus.preparationLeave);
    expect(_inRow(_lectureKey(prepDate, 10), 'Preparation Leave'), findsOneWidget);

    await _selectDate(tester, holidayDate);
    expect(_chip(tester, _lectureKey(holidayDate, 10)).status,
        AttendanceStatus.cancelled);
    expect(_inRow(_lectureKey(holidayDate, 10), 'Holiday'), findsOneWidget);

    await _selectDate(tester, midSemDate);
    expect(_chip(tester, _lectureKey(midSemDate, 10)).status,
        AttendanceStatus.midSemesterExam);
    expect(_inRow(_lectureKey(midSemDate, 10), 'Mid-Semester Exam'), findsOneWidget);

    await _selectDate(tester, endSemDate);
    expect(_chip(tester, _lectureKey(endSemDate, 10)).status,
        AttendanceStatus.endSemesterExam);
    expect(_inRow(_lectureKey(endSemDate, 10), 'End-Semester Exam'), findsOneWidget);

    await _selectDate(tester, labPoeDate);
    expect(_chip(tester, _lectureKey(labPoeDate, 10)).status,
        AttendanceStatus.labPoeExam);
    expect(_inRow(_lectureKey(labPoeDate, 10), 'Lab PoE Exam'), findsOneWidget);

    await _selectDate(tester, nextSunday);
    final sundayKey = _lectureKey(nextSunday, 10);
    final sundayChip = _chip(tester, sundayKey);
    expect(sundayChip.status, AttendanceStatus.sunday);
    expect(sundayChip.isAuto, isTrue);
    expect(_inRow(sundayKey, 'Sunday'), findsOneWidget);

    // ---- Direct marking via the shared status picker ----
    await _selectDate(tester, pickDate);
    final pickKey = _lectureKey(pickDate, 10);
    expect(_chip(tester, pickKey).status, isNull);
    expect(_inRow(pickKey, 'Mark'), findsOneWidget);

    await _tapKey(tester, ValueKey('calendar-status-chip-$pickKey'));
    // All selectable statuses are offered; Sunday and Planned Absent are not.
    for (final option in [
      'attended',
      'absent',
      'cancelled',
      'preparationLeave',
      'midSemesterExam',
      'endSemesterExam',
      'labPoeExam',
    ]) {
      expect(find.byKey(ValueKey('status-option-$option')), findsOneWidget,
          reason: 'status option $option');
    }
    expect(find.byKey(const ValueKey('status-option-clear')), findsOneWidget);
    expect(find.byKey(const ValueKey('status-option-plannedAbsent')), findsNothing);
    expect(find.byKey(const ValueKey('status-option-sunday')), findsNothing);

    // Choose Preparation Leave for the unmarked future lecture.
    await _tapKey(tester, const ValueKey('status-option-preparationLeave'));
    expect(harness.records.length, 6);
    final marked = harness.records.singleWhere(
        (record) => CalendarUtils.isSameDay(record.date, pickDate));
    expect(marked.status, AttendanceStatus.preparationLeave);
    expect(marked.slotKey, _slotOn(pickDate, 10).slotKey);
    expect(marked.subjectId, 'dbms');
    expect(_chip(tester, pickKey).status, AttendanceStatus.preparationLeave);
    expect(find.text('R left: 0'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-reachable-message')),
        'Need 0 of 0 to reach 75%');

    // Change it to Present.
    await _tapKey(tester, ValueKey('calendar-status-chip-$pickKey'));
    await _tapKey(tester, const ValueKey('status-option-attended'));
    expect(harness.records.length, 6);
    expect(
        harness.records
            .singleWhere((record) => CalendarUtils.isSameDay(record.date, pickDate))
            .status,
        AttendanceStatus.attended);
    expect(_chip(tester, pickKey).status, AttendanceStatus.attended);
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: 100.0%');
    expect(find.text('1 held · 1 attended'), findsOneWidget);
    expect(find.text('H/A: 1/1'), findsOneWidget);
    expect(find.text('R left: 0'), findsOneWidget);

    // Clear the explicit record -> back to unmarked future.
    await _tapKey(tester, ValueKey('calendar-status-chip-$pickKey'));
    await _tapKey(tester, const ValueKey('status-option-clear'));
    expect(harness.records.length, 5);
    expect(
        harness.records.any((record) => CalendarUtils.isSameDay(record.date, pickDate)),
        isFalse);
    expect(_chip(tester, pickKey).status, isNull);
    expect(_inRow(pickKey, 'Mark'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: —');
    expect(find.text('R left: 1'), findsOneWidget);

    await _flushProviderTimers(tester);
  });

  testWidgets('apply-to-range dialog preselects subject and applies to the selected day',
      (tester) async {
    final today = _today();
    final pastDate = _pastWeekdays(today, 1).single;
    final futureDates = _futureWeekdays(today, 2);
    final twoLectureDay = futureDates[0];
    final laterDay = futureDates[1];
    final subject = _subject([
      _slotOn(pastDate, 10),
      _slotOn(twoLectureDay, 10),
      _slotOn(twoLectureDay, 12),
      _slotOn(laterDay, 10),
    ]);
    final semester = _semesterFor(today);
    final harness = await _pumpCalendar(
      tester,
      subject: subject,
      semester: semester,
      records: [_recordOn(subject, pastDate, 10, AttendanceStatus.attended)],
    );

    await _selectDate(tester, twoLectureDay);
    await _tapKey(tester, const ValueKey('calendar-apply-range-button'));

    expect(find.byKey(const ValueKey('attendance-range-dialog')), findsOneWidget);
    expect(find.text('Apply status to date range'), findsOneWidget);
    expect(find.text('Applies only to DBMS.'), findsOneWidget);

    await _tapKey(tester, const ValueKey('range-status-preparationLeave'));
    await _tapKey(tester, const ValueKey('range-apply-button'));

    expect(harness.rangeCalls.length, 1);
    final call = harness.rangeCalls.single;
    expect(call.subjectId, 'dbms');
    expect(call.status, AttendanceStatus.preparationLeave);
    expect(call.startDate, twoLectureDay);
    expect(call.endDate, twoLectureDay);
    expect(find.text('Applied Preparation Leave to 2 lectures (DBMS).'),
        findsOneWidget);

    // The fake provider wrote both same-day lectures; metrics reflect the exclusion.
    expect(harness.records.length, 3);
    final keyA = _lectureKey(twoLectureDay, 10);
    final keyB = _lectureKey(twoLectureDay, 12);
    expect(_chip(tester, keyA).status, AttendanceStatus.preparationLeave);
    expect(_chip(tester, keyB).status, AttendanceStatus.preparationLeave);
    expect(find.text('H/A: 1/1'), findsOneWidget);
    expect(find.text('R left: 1'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-reachable-message')),
        'Need 1 of 1 to reach 75%');

    // Cancel path leaves records and range calls untouched.
    await _tapKey(tester, const ValueKey('calendar-apply-range-button'));
    expect(find.byKey(const ValueKey('attendance-range-dialog')), findsOneWidget);
    await _tapKey(tester, const ValueKey('range-cancel-button'));
    expect(find.byKey(const ValueKey('attendance-range-dialog')), findsNothing);
    expect(harness.rangeCalls.length, 1);
    expect(harness.records.length, 3);

    await _flushProviderTimers(tester);
  });

  testWidgets('semester-ended embedded calendar is read-only but still viewable',
      (tester) async {
    final today = _today();
    // Use the last day of the previous month so the whole month is in view.
    final readOnlyEnd = _addDays(DateTime(today.year, today.month, 1), -1);
    final readOnlyStart = _addDays(readOnlyEnd, -20);
    final subject = _subject([
      _slotOn(readOnlyEnd, 10),
      _slotOn(readOnlyEnd, 12),
    ]);
    final semester = Semester(
      startDate: readOnlyStart,
      endDate: readOnlyEnd,
      targetPercentage: 75,
    );
    final harness = await _pumpCalendar(
      tester,
      subject: subject,
      semester: semester,
      records: [
        _recordOn(subject, readOnlyEnd, 10, AttendanceStatus.attended),
        _recordOn(subject, readOnlyEnd, 12, AttendanceStatus.absent),
      ],
      semesterEnded: true,
    );

    expect(find.byKey(const ValueKey('subject-calendar-embedded')), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-read-only-note')), findsOneWidget);
    expect(find.text('Semester ended — read-only'), findsWidgets);

    // Metrics are still computed and shown for the archived semester.
    expect(_textByKey(tester, const ValueKey('calendar-current-percentage')),
        'Current: 50.0%');
    expect(find.text('H/A: 2/1'), findsOneWidget);
    expect(find.text('R left: 0'), findsOneWidget);
    expect(_textByKey(tester, const ValueKey('calendar-unreachable-message')),
        '75% not reachable — max 50.0%');

    // The last day of the semester is selected by default and shows both lectures.
    final firstKey = _lectureKey(readOnlyEnd, 10);
    final secondKey = _lectureKey(readOnlyEnd, 12);
    expect(find.byKey(ValueKey('calendar-lecture-$firstKey')), findsOneWidget);
    expect(find.byKey(ValueKey('calendar-lecture-$secondKey')), findsOneWidget);

    // Toggles are visible but disabled: tapping must not open a mode summary.
    final canBunkToggle = tester.widget<InkWell>(
      find.byKey(const ValueKey('calendar-toggle-canBunk')),
    );
    expect(canBunkToggle.onTap, isNull);
    final simulateToggle = tester.widget<InkWell>(
      find.byKey(const ValueKey('calendar-toggle-simulate')),
    );
    expect(simulateToggle.onTap, isNull);
    await _tapKey(tester, const ValueKey('calendar-toggle-canBunk'));
    expect(find.byKey(const ValueKey('calendar-can-bunk-summary')), findsNothing);
    await _tapKey(tester, const ValueKey('calendar-toggle-simulate'));
    expect(find.byKey(const ValueKey('calendar-simulate-summary')), findsNothing);

    // Status chips are disabled and cannot open the picker or write records.
    final firstChip = _chip(tester, firstKey);
    expect(firstChip.status, AttendanceStatus.attended);
    expect(firstChip.enabled, isFalse);
    final secondChip = _chip(tester, secondKey);
    expect(secondChip.status, AttendanceStatus.absent);
    expect(secondChip.enabled, isFalse);
    await _tapKey(tester, ValueKey('calendar-status-chip-$firstKey'));
    expect(find.byKey(const ValueKey('status-option-attended')), findsNothing);
    expect(find.byKey(const ValueKey('status-option-clear')), findsNothing);
    expect(harness.records.length, 2);

    // Apply to range is disabled and cannot open the range dialog.
    final applyButton = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('calendar-apply-range-button')),
    );
    expect(applyButton.onPressed, isNull);
    await _tapKey(tester, const ValueKey('calendar-apply-range-button'));
    expect(find.byKey(const ValueKey('attendance-range-dialog')), findsNothing);
    expect(harness.rangeCalls, isEmpty);

    // Viewing and day selection still work in read-only mode.
    await _selectDate(tester, _addDays(readOnlyEnd, -1));
    expect(find.text('No lectures on this day.'), findsOneWidget);
    await _selectDate(tester, readOnlyEnd);
    expect(find.byKey(ValueKey('calendar-lecture-$firstKey')), findsOneWidget);
    expect(find.byKey(ValueKey('calendar-lecture-$secondKey')), findsOneWidget);
    expect(harness.records.length, 2);
  });
}