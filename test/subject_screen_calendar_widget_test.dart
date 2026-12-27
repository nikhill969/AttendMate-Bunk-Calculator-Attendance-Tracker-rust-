import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:attendmate/features/attendance/attendance_calculator.dart';
import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/attendance/attendance_provider.dart';
import 'package:attendmate/features/calendar/calendar_screen.dart';
import 'package:attendmate/features/semester/semester_model.dart';
import 'package:attendmate/features/semester/semester_provider.dart';
import 'package:attendmate/features/settings/time_format_provider.dart';
import 'package:attendmate/features/subject/subject_model.dart';
import 'package:attendmate/features/subject/subject_provider.dart';
import 'package:attendmate/features/subject/subject_screen.dart';

class _FakeAttendanceProvider extends AttendanceProvider {
  final List<Attendance> _records = [];

  @override
  List<Attendance> get attendanceRecords => _records;

  @override
  bool get isLoading => false;
}

class _FakeSubjectProvider extends SubjectProvider {
  _FakeSubjectProvider(super.attendanceProvider, this._subjects);

  final List<Subject> _subjects;

  @override
  List<Subject> get subjects => _subjects;

  @override
  bool get isLoading => false;

  @override
  void scheduleAutoSync() {}
}

class _FakeSemesterProvider extends SemesterProvider {
  _FakeSemesterProvider(this._semester);

  final Semester? _semester;

  @override
  Semester? get semester => _semester;

  @override
  bool get isLoading => false;

  @override
  bool get hasSemesterStarted => true;

  @override
  bool get hasSemesterEnded => false;

  @override
  bool get isSemesterActive => true;
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

TimeSlot _slot(DayOfWeek day, int startHour) {
  return TimeSlot(
    day: day,
    startTime: TimeOfDay(hour: startHour, minute: 0),
    endTime: TimeOfDay(hour: startHour + 1, minute: 0),
  );
}

Future<void> _pumpSubjectScreen(
  WidgetTester tester, {
  required List<Subject> subjects,
}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final attendance = _FakeAttendanceProvider();
  final subjectProvider = _FakeSubjectProvider(attendance, subjects);
  final today = _today();
  final semesterProvider = _FakeSemesterProvider(Semester(
    startDate: _addDays(today, -14),
    endDate: _addDays(today, 60),
    targetPercentage: 75,
  ));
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
      child: const MaterialApp(
        home: Scaffold(body: SubjectScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  expect(finder, findsOneWidget, reason: 'expected one widget for $key');
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Taps the subject header (the card's InkWell) for [name].
Future<void> _tapSubjectHeader(WidgetTester tester, String name) async {
  final header = find.text(name).first;
  await tester.ensureVisible(header);
  await tester.pumpAndSettle();
  await tester.tap(header);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
}

/// Selects [date] inside the embedded calendar, moving to the next month if
/// the day cell is not in the currently displayed month.
Future<void> _selectNestedDay(WidgetTester tester, DateTime date) async {
  final targetKey = ValueKey('calendar-day-${AttendanceCalculator.dateKey(date)}');
  var guard = 0;
  while (find.byKey(targetKey).evaluate().isEmpty && guard < 3) {
    final next = find.byKey(const ValueKey('calendar-next-month'));
    expect(next, findsOneWidget);
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    guard++;
  }
  final cell = find.byKey(targetKey);
  expect(cell, findsOneWidget, reason: 'day cell for $date');
  await tester.ensureVisible(cell);
  await tester.pumpAndSettle();
  await tester.tap(cell);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('collapsed cards build no calendar; expanding DBMS embeds one with toggles',
      (tester) async {
    final today = _today();
    var nextMonday = _addDays(today, 1);
    while (nextMonday.weekday != DateTime.monday) {
      nextMonday = _addDays(nextMonday, 1);
    }
    final dbms = Subject(
      id: 'sub-dbms',
      name: 'DBMS',
      acronym: 'DBMS',
      color: Colors.indigo,
      schedule: [_slot(DayOfWeek.monday, 9), _slot(DayOfWeek.monday, 11)],
    );
    final os = Subject(
      id: 'sub-os',
      name: 'OS',
      acronym: 'OS',
      color: Colors.green,
      schedule: [_slot(DayOfWeek.tuesday, 10)],
    );

    await _pumpSubjectScreen(tester, subjects: [dbms, os]);

    // Both cards start collapsed: no embedded calendar exists anywhere.
    expect(find.byType(CalendarScreen), findsNothing);
    expect(find.text('DBMS'), findsWidgets);
    expect(find.text('OS'), findsWidgets);

    // Expand DBMS.
    await _tapSubjectHeader(tester, 'DBMS');
    expect(find.byType(CalendarScreen), findsOneWidget);
    final calendar = tester.widget<CalendarScreen>(find.byType(CalendarScreen));
    expect(calendar.subjectId, 'sub-dbms');
    expect(calendar.embedded, isTrue);

    // The shared embedded calendar is rendered with metrics and toggles.
    for (final key in [
      'subject-calendar-embedded',
      'calendar-toggle-canBunk',
      'calendar-toggle-simulate',
      'calendar-current-percentage',
      'calendar-apply-range-button',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }

    // Selecting the next Monday shows both lectures of the two-lecture day.
    await _selectNestedDay(tester, nextMonday);
    final dateKey = AttendanceCalculator.dateKey(nextMonday);
    expect(
      find.byKey(ValueKey('calendar-lecture-$dateKey|0-09:00-10:00')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('calendar-lecture-$dateKey|0-11:00-12:00')),
      findsOneWidget,
    );

    // Can bunk and Simulate toggles both work inside the expanded card.
    await _tapKey(tester, const ValueKey('calendar-toggle-canBunk'));
    expect(find.byKey(const ValueKey('calendar-can-bunk-summary')), findsOneWidget);
    await _tapKey(tester, const ValueKey('calendar-toggle-simulate'));
    expect(find.byKey(const ValueKey('calendar-simulate-summary')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('calendar-simulated-projection')),
      findsOneWidget,
    );

    // Collapsing keeps the calendar during the animation, then disposes it.
    await tester.ensureVisible(find.text('DBMS').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('DBMS').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(CalendarScreen), findsOneWidget,
        reason: 'calendar stays alive during the collapse animation');
    await tester.pumpAndSettle();
    expect(find.byType(CalendarScreen), findsNothing);
  });

  testWidgets('a subject with an empty schedule shows the embedded notice',
      (tester) async {
    final empty = Subject(
      id: 'sub-empty',
      name: 'Empty',
      acronym: 'EMP',
      color: Colors.blueGrey,
      schedule: const [],
    );
    await _pumpSubjectScreen(tester, subjects: [empty]);

    expect(find.byType(CalendarScreen), findsNothing);
    await _tapSubjectHeader(tester, 'Empty');

    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(find.text('No schedule configured for this subject.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tapSubjectHeader(tester, 'Empty');
    expect(find.byType(CalendarScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });
}