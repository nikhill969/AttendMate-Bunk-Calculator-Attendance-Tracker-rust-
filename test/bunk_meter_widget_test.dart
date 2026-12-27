import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:attendmate/features/attendance/attendance_calculator.dart';
import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/attendance/attendance_provider.dart';
import 'package:attendmate/features/bunk_meter/bunk_meter_screen.dart';
import 'package:attendmate/features/calendar/calendar_screen.dart';
import 'package:attendmate/features/semester/semester_model.dart';
import 'package:attendmate/features/semester/semester_provider.dart';
import 'package:attendmate/features/settings/time_format_provider.dart';
import 'package:attendmate/features/subject/subject_model.dart';
import 'package:attendmate/features/subject/subject_provider.dart';
import 'package:attendmate/features/tutorial/tutorial_controller.dart';

class _FakeAttendanceProvider extends AttendanceProvider {
  _FakeAttendanceProvider(this._records);

  final List<Attendance> _records;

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

TimeSlot _slot(DayOfWeek day, int hour) {
  return TimeSlot(
    day: day,
    startTime: TimeOfDay(hour: hour, minute: 0),
    endTime: TimeOfDay(hour: hour + 1, minute: 0),
  );
}

Future<void> _pumpBunkMeter(
  WidgetTester tester, {
  required List<Subject> subjects,
  required List<Attendance> records,
  required Semester semester,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final attendanceProvider = _FakeAttendanceProvider(records);
  final subjectProvider = _FakeSubjectProvider(attendanceProvider, subjects);
  final semesterProvider = _FakeSemesterProvider(semester);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AttendanceProvider>.value(
            value: attendanceProvider),
        ChangeNotifierProvider<SubjectProvider>.value(value: subjectProvider),
        ChangeNotifierProvider<SemesterProvider>.value(
            value: semesterProvider),
        ChangeNotifierProvider<TimeFormatProvider>.value(
            value: TimeFormatProvider()),
        ChangeNotifierProvider<TutorialController>.value(
            value: TutorialController()),
      ],
      child: const MaterialApp(home: Scaffold(body: BunkMeterScreen())),
    ),
  );
  await tester.pumpAndSettle();
}

String _expectedHeaderStatus(AttendanceEvaluation evaluation) {
  final summary = evaluation.summary;
  if (!summary.reachable) {
    return '75% not reachable — max ${summary.maxPercentage.toStringAsFixed(1)}%';
  }
  if (summary.atOrAboveTarget) {
    final skippable = evaluation.canBunk.skippableCount;
    return skippable > 0
        ? 'Can skip $skippable upcoming lectures while staying at or above 75%'
        : 'No upcoming lectures can be skipped while staying at or above 75%';
  }
  return 'Need ${summary.needed} of ${summary.remaining} to reach 75%';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime.now();
  final today = _today();
  final semester = Semester(
    startDate: _addDays(today, -35),
    endDate: _addDays(today, 35),
    targetPercentage: 75.0,
  );

  final ds = Subject(
    id: 'ds',
    name: 'Data Structures',
    acronym: 'DS',
    color: Colors.indigo,
    schedule: [
      _slot(DayOfWeek.monday, 9),
      _slot(DayOfWeek.wednesday, 9),
      _slot(DayOfWeek.friday, 9),
    ],
    targetAttendance: 85,
  );
  final os = Subject(
    id: 'os',
    name: 'Operating Systems',
    acronym: 'OS',
    color: Colors.teal,
    schedule: [_slot(DayOfWeek.tuesday, 11), _slot(DayOfWeek.thursday, 11)],
    targetAttendance: 75,
  );
  final futureOnly = Subject(
    id: 'future',
    name: 'Future Only',
    acronym: 'FO',
    color: Colors.orange,
    schedule: [_slot(DayOfWeek.monday, 15), _slot(DayOfWeek.wednesday, 15)],
    targetAttendance: 75,
  ).copyWithManualAttendanceOverride(
    effectiveFrom: _addDays(today, 1),
    classesHeld: 0,
    classesAttended: 0,
  );

  final dsEmpty = AttendanceCalculator.evaluateSubject(
    subject: ds,
    attendanceRecords: const [],
    semester: semester,
    now: now,
    targetPercentage: 75,
  );
  final dsRecords = dsEmpty.pastLectures
      .where((lecture) => !lecture.isExcluded)
      .map((lecture) => Attendance(
            subjectId: 'ds',
            date: lecture.date,
            status: AttendanceStatus.attended,
            slotKey: lecture.slotKey,
          ))
      .toList();
  final dsEval = AttendanceCalculator.evaluateSubject(
    subject: ds,
    attendanceRecords: dsRecords,
    semester: semester,
    now: now,
    targetPercentage: 75,
  );
  // The manual-baseline sheet prefills counts strictly before today because
  // its baseline is effective from today; evaluate at start of today so this
  // expectation is stable on Mon/Wed/Fri after the 09:00 lecture has started.
  final dsPrefillEval = AttendanceCalculator.evaluateSubject(
    subject: ds,
    attendanceRecords: dsRecords,
    semester: semester,
    now: today,
    targetPercentage: 75,
  );
  final osEval = AttendanceCalculator.evaluateSubject(
    subject: os,
    attendanceRecords: const [],
    semester: semester,
    now: now,
    targetPercentage: 75,
  );
  final futureEval = AttendanceCalculator.evaluateSubject(
    subject: futureOnly,
    attendanceRecords: const [],
    semester: semester,
    now: now,
    targetPercentage: 75,
  );

  testWidgets('shared stats, goal block, sort and lazy embedded calendar',
      (tester) async {
    await _pumpBunkMeter(
      tester,
      subjects: [ds, os, futureOnly],
      records: dsRecords,
      semester: semester,
    );
    expect(tester.takeException(), isNull);

    // Shared calculator sanity: DS is at 100% and above the goal; OS is unreachable.
    expect(dsEval.summary.atOrAboveTarget, isTrue);
    expect(osEval.summary.reachable, isFalse);
    expect(futureEval.summary.held, 0);

    // Lazy calendar: nothing embedded until a card is expanded.
    expect(find.byType(CalendarScreen), findsNothing);
    expect(find.text('Target: 75%'), findsNWidgets(3));
    expect(find.text('Target: 85%'), findsNothing);
    expect(find.text('Classes Held'), findsNWidgets(3));
    expect(find.text('Attended'), findsNWidgets(3));
    expect(find.text('Bunked'), findsNWidgets(3));
    expect(find.text('Current %'), findsNWidgets(3));
    expect(find.byTooltip('Manual Baseline active'), findsOneWidget);

    // Sort: below-goal OS first, then alphabetical DS, Future Only.
    expect(
      tester.getTopLeft(find.text('Operating Systems')).dy,
      lessThan(tester.getTopLeft(find.text('Data Structures')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Data Structures')).dy,
      lessThan(tester.getTopLeft(find.text('Future Only')).dy),
    );

    // ---- DS card: shared stats + goal block + header status ----
    final dsCard = find.byKey(const ValueKey('ds'));
    expect(
      find.descendant(
        of: dsCard,
        matching: find.text(
            '${dsEval.summary.currentPercentage.toStringAsFixed(1)}%'),
      ),
      findsOneWidget,
    );
    final dsBlock = find.byKey(const ValueKey('bunk-meter-75-metrics-ds'));
    expect(find.descendant(of: dsBlock, matching: find.text('75% goal · time-aware')),
        findsOneWidget);
    expect(
      find.descendant(
          of: dsBlock, matching: find.text('R left: ${dsEval.summary.remaining}')),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: dsBlock,
          matching: find.text(
              'Need ${dsEval.summary.needed} of ${dsEval.summary.remaining} to reach 75%')),
      findsOneWidget,
    );
    expect(find.descendant(of: dsBlock, matching: find.textContaining('Held ')),
        findsNothing);
    expect(find.descendant(of: dsBlock, matching: find.textContaining('Current:')),
        findsNothing);
    expect(find.descendant(of: dsBlock, matching: find.text('Contact your HOD.')),
        findsNothing);
    expect(find.text(_expectedHeaderStatus(dsEval)), findsWidgets);

    // ---- OS card: unreachable target, max %, HOD once in its block ----
    final osCard = find.byKey(const ValueKey('os'));
    expect(find.descendant(of: osCard, matching: find.text('0.0%')), findsOneWidget);
    final osBlock = find.byKey(const ValueKey('bunk-meter-75-metrics-os'));
    final unreachable =
        '75% not reachable — max ${osEval.summary.maxPercentage.toStringAsFixed(1)}%';
    expect(find.descendant(of: osBlock, matching: find.text(unreachable)),
        findsOneWidget);
    expect(find.descendant(of: osBlock, matching: find.text('Contact your HOD.')),
        findsOneWidget);
    expect(find.descendant(of: osBlock, matching: find.textContaining('Need ')),
        findsNothing);
    expect(
      find.descendant(
          of: osBlock, matching: find.text('R left: ${osEval.summary.remaining}')),
      findsOneWidget,
    );
    expect(find.text('Contact your HOD.'), findsOneWidget);

    // ---- Future-only card: no held lectures -> em-dash current, reachable need ----
    final futureCard = find.byKey(const ValueKey('future'));
    expect(find.descendant(of: futureCard, matching: find.text('—')),
        findsOneWidget);
    final futureBlock = find.byKey(const ValueKey('bunk-meter-75-metrics-future'));
    expect(
      find.descendant(
          of: futureBlock,
          matching: find.text('R left: ${futureEval.summary.remaining}')),
      findsOneWidget,
    );
    expect(
      find.descendant(
          of: futureBlock,
          matching: find.text(
              'Need ${futureEval.summary.needed} of ${futureEval.summary.remaining} to reach 75%')),
      findsOneWidget,
    );

    // ---- Expand DS: embedded subject calendar appears lazily ----
    await tester.ensureVisible(find.text('Data Structures'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Structures'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('bunk-meter-calendar-ds')), findsOneWidget);
    final calendar = tester.widget<CalendarScreen>(find.byType(CalendarScreen));
    expect(calendar.subjectId, 'ds');
    expect(calendar.embedded, isTrue);
    expect(find.text('Attendance overview'), findsOneWidget);

    // Manual baseline sheet is prefilled from the shared summary counts.
    final manualButton = find.descendant(
      of: dsCard,
      matching: find.text('Update Counts Manually'),
    );
    await tester.ensureVisible(manualButton);
    await tester.pumpAndSettle();
    await tester.tap(manualButton);
    await tester.pumpAndSettle();
    expect(find.text('Update Data Structures Counts'), findsOneWidget);
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(
      fields.where((field) =>
          field.controller?.text == '${dsPrefillEval.summary.pastHeld}').length,
      greaterThanOrEqualTo(1),
    );
    expect(
      fields.where((field) =>
          field.controller?.text == '${dsPrefillEval.summary.pastAttended}').length,
      greaterThanOrEqualTo(1),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Collapse DS: the embedded calendar is disposed after the animation.
    await tester.ensureVisible(find.text('Data Structures'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Structures'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CalendarScreen), findsNothing);

    // Expand OS: its own embedded calendar appears, HOD message still present.
    await tester.ensureVisible(find.text('Operating Systems'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Operating Systems'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CalendarScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('bunk-meter-calendar-os')), findsOneWidget);
    expect(tester.widget<CalendarScreen>(find.byType(CalendarScreen)).subjectId,
        'os');
    expect(find.text('Contact your HOD.'), findsWidgets);
  });

  testWidgets('search filters shared-evaluated subjects', (tester) async {
    await _pumpBunkMeter(
      tester,
      subjects: [ds, os, futureOnly],
      records: dsRecords,
      semester: semester,
    );

    await tester.enterText(find.byType(TextField).first, 'Operating');
    await tester.pumpAndSettle();
    expect(find.text('Operating Systems'), findsOneWidget);
    expect(find.text('Data Structures'), findsNothing);
    expect(find.text('Future Only'), findsNothing);
    expect(find.textContaining('Found 1 class'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No classes found'), findsOneWidget);
  });

  testWidgets('at/above 75% with no skippable lecture uses the no-skip status',
      (tester) async {
    final futureDay = _addDays(today, 1).weekday == DateTime.sunday
        ? _addDays(today, 2)
        : _addDays(today, 1);
    final edge = Subject(
      id: 'edge',
      name: 'Edge Case',
      acronym: 'EC',
      color: Colors.purple,
      schedule: [
        TimeSlot(
          day: DayOfWeek.values[futureDay.weekday - 1],
          startTime: const TimeOfDay(hour: 15, minute: 0),
          endTime: const TimeOfDay(hour: 16, minute: 0),
          specificDate: futureDay,
        ),
      ],
      targetAttendance: 90,
    ).copyWithManualAttendanceOverride(
      effectiveFrom: today,
      classesHeld: 4,
      classesAttended: 3,
    );
    final edgeEval = AttendanceCalculator.evaluateSubject(
      subject: edge,
      attendanceRecords: const [],
      semester: semester,
      now: now,
      targetPercentage: 75,
    );
    expect(edgeEval.summary.held, 4);
    expect(edgeEval.summary.attended, 3);
    expect(edgeEval.summary.remaining, 1);
    expect(edgeEval.summary.atOrAboveTarget, isTrue);
    expect(edgeEval.canBunk.skippableCount, 0);

    await _pumpBunkMeter(
      tester,
      subjects: [edge],
      records: const [],
      semester: semester,
    );
    expect(tester.takeException(), isNull);
    expect(
      find.text('No upcoming lectures can be skipped while staying at or above 75%'),
      findsWidgets,
    );
    final block = find.byKey(const ValueKey('bunk-meter-75-metrics-edge'));
    expect(find.descendant(of: block, matching: find.text('R left: 1')),
        findsOneWidget);
    expect(
      find.descendant(
          of: block, matching: find.text('Need 1 of 1 to reach 75%')),
      findsOneWidget,
    );
    final card = find.byKey(const ValueKey('edge'));
    expect(find.descendant(of: card, matching: find.text('75.0%')), findsOneWidget);
    expect(find.text('Target: 90%'), findsNothing);
    expect(find.text('Target: 75%'), findsOneWidget);
    expect(find.byKey(const ValueKey('bunk-meter-calendar-edge')), findsNothing);
  });
}
