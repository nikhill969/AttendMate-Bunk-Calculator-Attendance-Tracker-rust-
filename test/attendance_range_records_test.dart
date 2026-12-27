import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendmate/features/attendance/attendance_calculator.dart';
import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/attendance/attendance_status_style.dart';
import 'package:attendmate/features/semester/semester_model.dart';
import 'package:attendmate/features/subject/subject_model.dart';

TimeSlot _slot(DayOfWeek day, int startHour) {
  return TimeSlot(
    day: day,
    startTime: TimeOfDay(hour: startHour, minute: 0),
    endTime: TimeOfDay(hour: startHour + 1, minute: 0),
  );
}

Subject _subject({
  String id = 'dbms',
  String name = 'DBMS',
  List<TimeSlot>? schedule,
}) {
  return Subject(
    id: id,
    name: name,
    acronym: name,
    color: Colors.indigo,
    schedule: schedule ??
        [
          _slot(DayOfWeek.monday, 10),
          _slot(DayOfWeek.wednesday, 10),
          _slot(DayOfWeek.friday, 10),
        ],
  );
}

Semester _semester({DateTime? start, DateTime? end}) {
  return Semester(
    startDate: start ?? DateTime(2026, 8, 3),
    endDate: end ?? DateTime(2026, 8, 28),
    targetPercentage: 75,
  );
}

Attendance _record(
  String subjectId,
  DateTime date,
  AttendanceStatus status, {
  String? slotKey,
}) {
  return Attendance(
    subjectId: subjectId,
    date: date,
    status: status,
    slotKey: slotKey,
  );
}

List<DateTime> _dates(List<Attendance> records) =>
    records.map((record) => record.date).toList();

void main() {
  // 2026-08-03 Mon, 08-05 Wed, 08-07 Fri, 08-09 Sun, 08-10 Mon,
  // 08-12 Wed, 08-14 Fri, 08-17 Mon.
  group('AttendanceCalculator.buildRangeRecords', () {
    test('creates one record per scheduled lecture in the inclusive range', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 5), // Wednesday
        endDate: DateTime(2026, 8, 10), // Monday
        status: AttendanceStatus.preparationLeave,
      );

      expect(_dates(records), [
        DateTime(2026, 8, 5),
        DateTime(2026, 8, 7),
        DateTime(2026, 8, 10),
      ]);
      expect(records[0].slotKey, _slot(DayOfWeek.wednesday, 10).slotKey);
      expect(records[1].slotKey, _slot(DayOfWeek.friday, 10).slotKey);
      expect(records[2].slotKey, _slot(DayOfWeek.monday, 10).slotKey);
      for (final record in records) {
        expect(record.subjectId, 'dbms');
        expect(record.status, AttendanceStatus.preparationLeave);
        expect(record.date.hour, 0);
        expect(record.date.minute, 0);
      }
    });

    test('creates a separate record for each of two same-day lectures', () {
      final subject = _subject(schedule: [
        _slot(DayOfWeek.monday, 9),
        _slot(DayOfWeek.monday, 11),
      ]);
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 3),
        endDate: DateTime(2026, 8, 10),
        status: AttendanceStatus.midSemesterExam,
      );

      expect(records.length, 4, reason: 'two lectures on each of two Mondays');
      expect(_dates(records), [
        DateTime(2026, 8, 3),
        DateTime(2026, 8, 3),
        DateTime(2026, 8, 10),
        DateTime(2026, 8, 10),
      ]);
      expect(records[0].slotKey, _slot(DayOfWeek.monday, 9).slotKey);
      expect(records[1].slotKey, _slot(DayOfWeek.monday, 11).slotKey);
      expect(records[2].slotKey, _slot(DayOfWeek.monday, 9).slotKey);
      expect(records[3].slotKey, _slot(DayOfWeek.monday, 11).slotKey);
      expect(records.map((r) => r.slotKey).toSet().length, 2);
      expect(records.every((r) => r.status == AttendanceStatus.midSemesterExam), isTrue);
    });

    test('returns no records for days without scheduled lectures', () {
      final subject = _subject();
      // Saturday Aug 8 and Sunday Aug 9: no Mon/Wed/Fri slots.
      final weekend = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 8),
        endDate: DateTime(2026, 8, 9),
        status: AttendanceStatus.preparationLeave,
      );
      expect(weekend, isEmpty);

      // Empty range after a single non-teaching day.
      final tuesday = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 4),
        endDate: DateTime(2026, 8, 4),
        status: AttendanceStatus.preparationLeave,
      );
      expect(tuesday, isEmpty);
    });

    test('normalizes start/end dates with time components', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 5, 15, 30),
        endDate: DateTime(2026, 8, 10, 8, 0),
        status: AttendanceStatus.endSemesterExam,
      );

      expect(_dates(records), [
        DateTime(2026, 8, 5),
        DateTime(2026, 8, 7),
        DateTime(2026, 8, 10),
      ]);
      expect(records.every((r) => r.date.hour == 0 && r.date.minute == 0), isTrue);
    });

    test('start after end is clamped to a single day at endDate', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10), // Monday
        endDate: DateTime(2026, 8, 5), // Wednesday (earlier)
        status: AttendanceStatus.preparationLeave,
      );

      expect(records.length, 1);
      expect(records.single.date, DateTime(2026, 8, 5));
    });

    test('includes one-off extra classes on their specific date', () {
      final extra = TimeSlot(
        day: DayOfWeek.thursday,
        startTime: const TimeOfDay(hour: 14, minute: 0),
        endTime: const TimeOfDay(hour: 15, minute: 0),
        specificDate: DateTime(2026, 8, 6),
      );
      final subject = _subject(schedule: [
        _slot(DayOfWeek.monday, 10),
        _slot(DayOfWeek.wednesday, 10),
        _slot(DayOfWeek.friday, 10),
        extra,
      ]);
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 3),
        endDate: DateTime(2026, 8, 7),
        status: AttendanceStatus.labPoeExam,
      );

      expect(_dates(records), [
        DateTime(2026, 8, 3),
        DateTime(2026, 8, 5),
        DateTime(2026, 8, 6),
        DateTime(2026, 8, 7),
      ]);
      expect(records[2].slotKey, extra.slotKey);
      expect(records[2].status, AttendanceStatus.labPoeExam);
      // The extra class is not repeated on other Thursdays in a wider range.
      final wider = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 3),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.labPoeExam,
      );
      expect(_dates(wider).where((d) => d == DateTime(2026, 8, 6)).length, 1);
      expect(_dates(wider).where((d) => d == DateTime(2026, 8, 13)).length, 0);
    });

    test('Sunday gets a range record only when a Sunday slot is scheduled', () {
      final mondaySubject = _subject();
      final noSunday = AttendanceCalculator.buildRangeRecords(
        subject: mondaySubject,
        startDate: DateTime(2026, 8, 9), // Sunday
        endDate: DateTime(2026, 8, 9),
        status: AttendanceStatus.preparationLeave,
      );
      expect(noSunday, isEmpty);

      final sundaySubject = _subject(
        id: 'sunday-class',
        schedule: [_slot(DayOfWeek.sunday, 10)],
      );
      final sunday = AttendanceCalculator.buildRangeRecords(
        subject: sundaySubject,
        startDate: DateTime(2026, 8, 9),
        endDate: DateTime(2026, 8, 9),
        status: AttendanceStatus.preparationLeave,
      );
      expect(sunday.length, 1);
      expect(sunday.single.date, DateTime(2026, 8, 9));
      expect(sunday.single.subjectId, 'sunday-class');
      expect(sunday.single.status, AttendanceStatus.preparationLeave);
    });

    test('effectiveFrom skips locked dates before the manual baseline', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10), // Monday
        endDate: DateTime(2026, 8, 14), // Friday
        status: AttendanceStatus.preparationLeave,
        effectiveFrom: DateTime(2026, 8, 12), // Wednesday
      );

      expect(_dates(records), [
        DateTime(2026, 8, 12),
        DateTime(2026, 8, 14),
      ]);
    });

    test('effectiveFrom on a non-teaching day skips ahead to the next lecture', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.midSemesterExam,
        effectiveFrom: DateTime(2026, 8, 11), // Tuesday, no lecture
      );
      expect(_dates(records), [
        DateTime(2026, 8, 12),
        DateTime(2026, 8, 14),
      ]);
    });

    test('effectiveFrom before the range or equal to start leaves the range unchanged', () {
      final subject = _subject();
      final before = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.preparationLeave,
        effectiveFrom: DateTime(2026, 7, 1),
      );
      final equal = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.preparationLeave,
        effectiveFrom: DateTime(2026, 8, 10),
      );
      expect(_dates(before), [DateTime(2026, 8, 10), DateTime(2026, 8, 12), DateTime(2026, 8, 14)]);
      expect(_dates(equal), _dates(before));
    });

    test('effectiveFrom after endDate returns no records', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.endSemesterExam,
        effectiveFrom: DateTime(2026, 8, 17),
      );
      expect(records, isEmpty);
    });

    test('reads effectiveFrom from a subject manual baseline', () {
      final subject = _subject().copyWithManualAttendanceOverride(
        effectiveFrom: DateTime(2026, 8, 12),
        classesHeld: 10,
        classesAttended: 8,
      );
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.preparationLeave,
        effectiveFrom: subject.manualAttendanceOverride?.effectiveFrom,
      );
      expect(_dates(records), [DateTime(2026, 8, 12), DateTime(2026, 8, 14)]);
    });

    test('every range status is written verbatim and survives JSON roundtrip', () {
      final subject = _subject();
      for (final status in AttendanceStatusStyles.rangeStatuses) {
        final records = AttendanceCalculator.buildRangeRecords(
          subject: subject,
          startDate: DateTime(2026, 8, 3),
          endDate: DateTime(2026, 8, 7),
          status: status,
        );
        expect(records.length, 3, reason: status.name); // Mon, Wed, Fri
        for (final record in records) {
          expect(record.status, status, reason: status.name);
          final restored = Attendance.fromJson(record.toJson());
          expect(restored.status, status, reason: '${status.name} JSON');
          expect(restored.date, record.date, reason: status.name);
          expect(restored.subjectId, 'dbms', reason: status.name);
          expect(restored.slotKey, record.slotKey, reason: status.name);
        }
      }
    });
  });

  group('Range records feed the shared calculator', () {
    test('Preparation Leave range records are excluded from H, A and R', () {
      final subject = _subject();
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 14),
      );
      final now = DateTime(2026, 8, 10, 11, 0); // after the Aug 10 lecture
      final existing = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
      ];
      final leaveRecords = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 12),
        status: AttendanceStatus.preparationLeave,
      );
      expect(leaveRecords.length, 2);

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [...existing, ...leaveRecords],
        semester: semester,
        now: now,
      );

      expect(result.lectures.length, 6);
      expect(result.summary.excludedCount, 2);
      expect(result.summary.pastHeld, 3);
      expect(result.summary.pastAttended, 2);
      expect(result.summary.held, 3);
      expect(result.summary.attended, 2);
      expect(result.summary.remaining, 1, reason: 'only Aug 14 is unmarked');
      expect(result.summary.currentPercentage, closeTo(2 / 3 * 100, 1e-9));
      expect(result.summary.needed, 1);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.maxPercentage, closeTo(3 / 4 * 100, 1e-9));
      expect(result.canBunk.mustAttendCount, 1);
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.projectedPercentage, closeTo(75.0, 1e-9));
    });

    test('an End-Semester Exam range removes remaining lectures from R', () {
      final subject = _subject();
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 14),
      );
      final now = DateTime(2026, 8, 5, 9, 0); // before the Aug 5 lecture
      final existing = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
      ];
      final examRecords = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 5),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.endSemesterExam,
      );
      expect(examRecords.length, 5); // Aug 5, 7, 10, 12, 14

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [...existing, ...examRecords],
        semester: semester,
        now: now,
      );

      expect(result.summary.excludedCount, 5);
      expect(result.summary.held, 1);
      expect(result.summary.attended, 1);
      expect(result.summary.remaining, 0);
      expect(result.summary.currentPercentage, closeTo(100.0, 1e-9));
      expect(result.summary.needed, 0);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.maxPercentage, closeTo(100.0, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(result.simulation.projectedHeld, 1);
      expect(result.simulation.recoveryPossible, isTrue);
    });

    test('Sunday auto-exclusion still applies to dates not covered by a range', () {
      final subject = _subject(schedule: [
        _slot(DayOfWeek.monday, 10),
        _slot(DayOfWeek.sunday, 10),
      ]);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 9),
      );
      final now = DateTime(2026, 8, 10, 12, 0);
      // Apply Preparation Leave to the Monday only; Sunday is left automatic.
      final leaveRecords = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 3),
        endDate: DateTime(2026, 8, 3),
        status: AttendanceStatus.preparationLeave,
      );
      expect(leaveRecords.length, 1);

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: leaveRecords,
        semester: semester,
        now: now,
      );

      // Aug 3: explicit Preparation Leave; Aug 9: automatic Sunday.
      expect(result.lectures.length, 2);
      expect(result.summary.excludedCount, 2);
      expect(result.summary.held, 0);
      expect(result.summary.remaining, 0);
      expect(result.lectures[0].status, AttendanceStatus.preparationLeave);
      expect(result.lectures[1].status, AttendanceStatus.sunday);
      expect(result.lectures[1].isExplicit, isFalse);
    });

    test('range records are compatible with a manual baseline effectiveFrom', () {
      final subject = _subject().copyWithManualAttendanceOverride(
        effectiveFrom: DateTime(2026, 8, 12),
        classesHeld: 4,
        classesAttended: 2,
      );
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 14),
      );
      final now = DateTime(2026, 8, 12, 9, 0); // before the Aug 12 lecture
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 10),
        endDate: DateTime(2026, 8, 14),
        status: AttendanceStatus.midSemesterExam,
        effectiveFrom: subject.manualAttendanceOverride?.effectiveFrom,
      );
      expect(_dates(records), [DateTime(2026, 8, 12), DateTime(2026, 8, 14)]);

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      // Baseline 4 held / 2 attended, plus two excluded exam lectures.
      expect(result.countingStart, DateTime(2026, 8, 12));
      expect(result.lectures.length, 2);
      expect(result.summary.excludedCount, 2);
      expect(result.summary.pastHeld, 4);
      expect(result.summary.pastAttended, 2);
      expect(result.summary.held, 4);
      expect(result.summary.attended, 2);
      expect(result.summary.remaining, 0);
      expect(result.summary.currentPercentage, closeTo(50.0, 1e-9));
      expect(result.summary.needed, 1);
      expect(result.summary.reachable, isFalse);
      expect(result.summary.maxPercentage, closeTo(50.0, 1e-9));
    });
  });
}