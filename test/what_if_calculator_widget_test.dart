import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/bunk_meter/what_if_calculator_sheet.dart';
import 'package:attendmate/features/semester/semester_model.dart';
import 'package:attendmate/features/subject/subject_model.dart';
import 'package:attendmate/features/tutorial/tutorial_controller.dart';

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('What-If uses shared H/A/R and excludes Preparation Leave',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = _dateOnly(now);
    final semester = Semester(
      startDate: _addDays(today, -30),
      endDate: _addDays(today, 20),
      targetPercentage: 75,
    );

    // Ten non-Sunday past lectures and two non-Sunday future lectures.
    final pastDates = <DateTime>[];
    var cursor = _addDays(today, -1);
    while (pastDates.length < 10) {
      if (cursor.weekday != DateTime.sunday) pastDates.add(cursor);
      cursor = _addDays(cursor, -1);
    }
    pastDates.sort();

    final futureDates = <DateTime>[];
    cursor = _addDays(today, 1);
    while (futureDates.length < 2) {
      if (cursor.weekday != DateTime.sunday) futureDates.add(cursor);
      cursor = _addDays(cursor, 1);
    }

    TimeSlot slotFor(DateTime date) => TimeSlot(
          day: DayOfWeek.values[date.weekday - 1],
          startTime: const TimeOfDay(hour: 10, minute: 0),
          endTime: const TimeOfDay(hour: 11, minute: 0),
          specificDate: date,
        );

    final schedule = <TimeSlot>[
      for (final date in [...pastDates, ...futureDates]) slotFor(date),
    ];
    final subject = Subject(
      id: 'dbms',
      name: 'DBMS',
      acronym: 'DBMS',
      color: Colors.indigo,
      schedule: schedule,
      targetAttendance: 75,
    );

    // 5 Present, 2 Preparation Leave, 3 Absent => H=8, A=5 (62.5%).
    final records = <Attendance>[];
    for (var i = 0; i < pastDates.length; i++) {
      final date = pastDates[i];
      final status = i >= 8
          ? AttendanceStatus.preparationLeave
          : (i >= 3 ? AttendanceStatus.attended : AttendanceStatus.absent);
      records.add(Attendance(
        subjectId: 'dbms',
        date: date,
        status: status,
        slotKey: slotFor(date).slotKey,
      ));
    }

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<TutorialController>.value(
            value: TutorialController(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: WhatIfCalculatorSheet(
              subjects: [subject],
              recordsBySubject: {'dbms': records},
              semester: semester,
              initialSubjectId: 'dbms',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    String textOf(String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data ?? '';

    expect(textOf('what-if-conducted'), '8',
        reason: '2 Preparation Leave lectures must not count as held');
    expect(textOf('what-if-remaining'), '2');
    // With H=8, A=5, R=2, 75% is unreachable: both remaining lectures are
    // must-attend, and the old (buggy) H=10 view would also have clamped to 2.
    expect(textOf('what-if-must-attend'), '2 classes');
    expect(textOf('what-if-can-bunk'), '0 classes');
    expect(tester.takeException(), isNull);
  });
}
