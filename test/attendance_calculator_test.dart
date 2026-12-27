import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendmate/features/attendance/attendance_calculator.dart';
import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/semester/semester_model.dart';
import 'package:attendmate/features/subject/subject_model.dart';

TimeSlot _slot(DayOfWeek day, int startHour, {int endHour = -1}) {
  return TimeSlot(
    day: day,
    startTime: TimeOfDay(hour: startHour, minute: 0),
    endTime: TimeOfDay(hour: endHour < 0 ? startHour + 1 : endHour, minute: 0),
  );
}

Subject _subject({
  String id = 'dbms',
  List<TimeSlot>? schedule,
  int targetAttendance = 75,
}) {
  return Subject(
    id: id,
    name: 'DBMS',
    acronym: 'DBMS',
    color: Colors.indigo,
    schedule:
        schedule ??
        [
          _slot(DayOfWeek.monday, 10),
          _slot(DayOfWeek.wednesday, 10),
          _slot(DayOfWeek.friday, 10),
        ],
    targetAttendance: targetAttendance,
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

void main() {
  group('AttendanceCalculator semester metrics', () {
    test('below 75%: computes needed, reachable and greedy Can bunk', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 12, 11, 0); // after Aug 12 lecture
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.absent),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.absent),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );

      expect(result.summary.held, 5);
      expect(result.summary.attended, 3);
      expect(result.summary.remaining, 7);
      expect(result.summary.currentPercentage, closeTo(60.0, 1e-9));
      expect(result.summary.needed, 6);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.maxPercentage, closeTo(10 / 12 * 100, 1e-9));
      expect(result.canBunk.skippableCount, 1);
      expect(result.canBunk.mustAttendCount, 6);
      expect(result.canBunk.projectedPercentage, closeTo(75.0, 1e-9));
    });

    test('exactly 75%: needed and Can bunk count', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 12, 9, 0); // before Aug 12 lecture
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.absent),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );

      expect(result.summary.held, 4);
      expect(result.summary.attended, 3);
      expect(result.summary.remaining, 8);
      expect(result.summary.currentPercentage, closeTo(75.0, 1e-9));
      expect(result.summary.needed, 6);
      expect(result.summary.reachable, isTrue);
      expect(result.canBunk.skippableCount, 2);
      expect(result.canBunk.mustAttendCount, 6);
      expect(result.canBunk.projectedPercentage, closeTo(75.0, 1e-9));
    });

    test('75% unreachable: reports needed > R and maximum percentage', () {
      final schedule = <TimeSlot>[
        for (final day in DayOfWeek.values.take(5)) _slot(day, 10),
      ];
      final subject = _subject(schedule: schedule);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 21),
      );
      final now = DateTime(2026, 8, 14, 11, 0); // after 10 weekday lectures
      final pastWeekdays = [
        DateTime(2026, 8, 3),
        DateTime(2026, 8, 4),
        DateTime(2026, 8, 5),
        DateTime(2026, 8, 6),
        DateTime(2026, 8, 7),
        DateTime(2026, 8, 10),
        DateTime(2026, 8, 11),
        DateTime(2026, 8, 12),
        DateTime(2026, 8, 13),
        DateTime(2026, 8, 14),
      ];
      final records = [
        for (var i = 0; i < pastWeekdays.length; i++)
          _record(
            'dbms',
            pastWeekdays[i],
            i < 5 ? AttendanceStatus.attended : AttendanceStatus.absent,
          ),
        _record('dbms', DateTime(2026, 8, 17), AttendanceStatus.cancelled),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      expect(result.summary.held, 10);
      expect(result.summary.attended, 5);
      expect(result.summary.remaining, 4); // Aug 18-21; Aug 17 is excluded
      expect(result.summary.needed, 6);
      expect(result.summary.reachable, isFalse);
      expect(result.summary.maxPercentage, closeTo(9 / 14 * 100, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 4);
      expect(result.canBunk.projectedPercentage, closeTo(9 / 14 * 100, 1e-9));

      final bunked = result.lectures
          .where((lecture) => lecture.isUnmarkedFuture)
          .first
          .key;
      final simulated = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {bunked},
      );
      expect(simulated.simulation.recoveryPossible, isFalse);
      expect(simulated.simulation.projectedAttended, 8);
      expect(simulated.simulation.projectedHeld, 14);
      expect(simulated.simulation.maxPercentage, closeTo(8 / 14 * 100, 1e-9));
      expect(simulated.simulation.mustAttendCount, 3);
    });

    test('no lectures held yet: avoids NaN and computes needed / Can bunk', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 2, 12, 0);
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: const [],
        semester: _semester(),
        now: now,
      );

      expect(result.summary.held, 0);
      expect(result.summary.attended, 0);
      expect(result.summary.remaining, 12);
      expect(result.summary.hasHeldLectures, isFalse);
      expect(result.summary.currentPercentage.isNaN, isFalse);
      expect(result.summary.needed, 9);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.maxPercentage, closeTo(100.0, 1e-9));
      expect(result.canBunk.skippableCount, 3);
      expect(result.canBunk.mustAttendCount, 9);
      expect(result.canBunk.projectedPercentage, closeTo(75.0, 1e-9));
    });

    test(
      'two lectures on the same day are separate, ordered and independently marked',
      () {
        final subject = _subject(
          schedule: [_slot(DayOfWeek.monday, 9), _slot(DayOfWeek.monday, 11)],
        );
        final semester = _semester(
          start: DateTime(2026, 8, 3),
          end: DateTime(2026, 8, 3),
        );
        final now = DateTime(2026, 8, 3, 8, 0);
        final lectures = AttendanceCalculator.evaluateSubject(
          subject: subject,
          attendanceRecords: const [],
          semester: semester,
          now: now,
        ).lectures;

        expect(lectures.length, 2);
        expect(lectures[0].start.hour, 9);
        expect(lectures[1].start.hour, 11);
        expect(lectures[0].key, isNot(lectures[1].key));

        final first = lectures[0];
        final second = lectures[1];
        final records = [
          _record(
            'dbms',
            first.date,
            AttendanceStatus.attended,
            slotKey: first.slotKey,
          ),
          _record(
            'dbms',
            second.date,
            AttendanceStatus.absent,
            slotKey: second.slotKey,
          ),
        ];
        final result = AttendanceCalculator.evaluateSubject(
          subject: subject,
          attendanceRecords: records,
          semester: semester,
          now: now,
        );

        expect(result.summary.held, 2);
        expect(result.summary.attended, 1);
        expect(result.summary.remaining, 0);
        expect(result.summary.currentPercentage, closeTo(50.0, 1e-9));
        expect(result.summary.needed, 1);
        expect(result.summary.reachable, isFalse);
        expect(result.summary.maxPercentage, closeTo(50.0, 1e-9));
        expect(result.lectures[0].status, AttendanceStatus.attended);
        expect(result.lectures[1].status, AttendanceStatus.absent);
      },
    );

    test(
      'time-of-day cutoff: started lecture is held, later lecture is future',
      () {
        final subject = _subject(
          schedule: [_slot(DayOfWeek.monday, 9), _slot(DayOfWeek.monday, 11)],
        );
        final semester = _semester(
          start: DateTime(2026, 8, 3),
          end: DateTime(2026, 8, 3),
        );
        final now = DateTime(2026, 8, 3, 9, 30);
        final records = [
          _record(
            'dbms',
            DateTime(2026, 8, 3),
            AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 9).slotKey,
          ),
        ];
        final result = AttendanceCalculator.evaluateSubject(
          subject: subject,
          attendanceRecords: records,
          semester: semester,
          now: now,
        );

        expect(result.summary.held, 1);
        expect(result.summary.attended, 1);
        expect(result.summary.remaining, 1);
        expect(result.lectures[0].isPast, isTrue);
        expect(result.lectures[1].isFuture, isTrue);
        expect(result.summary.needed, 1);
        expect(result.summary.reachable, isTrue);
      },
    );

    test('excluded statuses do not count towards H, A or R', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 12, 11, 0);
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        _record(
          'dbms',
          DateTime(2026, 8, 5),
          AttendanceStatus.preparationLeave,
        ),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.midSemesterExam),
        _record(
          'dbms',
          DateTime(2026, 8, 10),
          AttendanceStatus.endSemesterExam,
        ),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.labPoeExam),
        _record('dbms', DateTime(2026, 8, 14), AttendanceStatus.cancelled),
      ];
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );

      expect(result.summary.held, 1);
      expect(result.summary.attended, 1);
      expect(result.summary.remaining, 6);
      expect(result.summary.excludedCount, 5);
      expect(result.summary.needed, 5);
      expect(result.summary.reachable, isTrue);
    });

    test('Sunday is an automatic excluded day unless explicitly marked', () {
      final subject = _subject(schedule: [_slot(DayOfWeek.sunday, 10)]);
      final semester = _semester(
        start: DateTime(2026, 8, 9),
        end: DateTime(2026, 8, 9),
      );
      final now = DateTime(2026, 8, 9, 11, 0);
      final auto = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: const [],
        semester: semester,
        now: now,
      );
      expect(auto.summary.held, 0);
      expect(auto.summary.attended, 0);
      expect(auto.summary.remaining, 0);
      expect(auto.summary.excludedCount, 1);
      expect(auto.lectures.single.status, AttendanceStatus.sunday);

      final explicit = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record(
            'dbms',
            DateTime(2026, 8, 9),
            AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.sunday, 10).slotKey,
          ),
        ],
        semester: semester,
        now: now,
      );
      expect(explicit.summary.held, 1);
      expect(explicit.summary.attended, 1);
      expect(explicit.summary.excludedCount, 0);
    });

    test('future Present/Absent records are fixed decisions', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 12, 9, 0);
      final pastRecords = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.absent),
      ];
      final futureRecords = [
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 14), AttendanceStatus.absent),
      ];
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [...pastRecords, ...futureRecords],
        semester: _semester(),
        now: now,
      );

      expect(result.summary.held, 6);
      expect(result.summary.attended, 4);
      expect(result.summary.remaining, 6);
      expect(result.summary.fixedFutureHeld, 2);
      expect(result.summary.fixedFutureAttended, 1);
      expect(result.summary.needed, 5);
      expect(
        result.canBunk.roles.values
            .where((r) => r == LecturePlanRole.fixedPresent)
            .length,
        1,
      );
      expect(
        result.canBunk.roles.values
            .where((r) => r == LecturePlanRole.fixedAbsent)
            .length,
        1,
      );
    });
  });

  group('Simulate bunk', () {
    test('minimum recovery block after one bunk from exactly 75%', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 12, 9, 0);
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.absent),
      ];
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );
      final future = baseline.lectures
          .where((l) => l.isUnmarkedFuture)
          .toList();
      final planned = {future.first.key};
      final simulated = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
        plannedBunkKeys: planned,
      );

      expect(simulated.simulation.plannedBunkCount, 1);
      expect(simulated.simulation.mustAttendCount, 3);
      expect(simulated.simulation.optionalCount, 4);
      expect(simulated.simulation.projectedAttended, 10);
      expect(simulated.simulation.projectedHeld, 12);
      expect(
        simulated.simulation.projectedPercentage,
        closeTo(10 / 12 * 100, 1e-9),
      );
      expect(simulated.simulation.recoveryPossible, isTrue);
      expect(
        simulated.simulation.roles[future[0].key],
        LectureSimulationRole.plannedBunk,
      );
      expect(
        simulated.simulation.roles[future[1].key],
        LectureSimulationRole.mustAttend,
      );
      expect(
        simulated.simulation.roles[future[2].key],
        LectureSimulationRole.mustAttend,
      );
      expect(
        simulated.simulation.roles[future[3].key],
        LectureSimulationRole.mustAttend,
      );
      expect(
        simulated.simulation.roles[future[4].key],
        LectureSimulationRole.optional,
      );
    });

    test('multiple planned bunks create separate recovery blocks', () {
      final subject = _subject();
      final now = DateTime(2026, 8, 12, 9, 0);
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.absent),
      ];
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );
      final future = baseline.lectures
          .where((l) => l.isUnmarkedFuture)
          .toList();
      final simulated = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
        plannedBunkKeys: {future.first.key, future.last.key},
      );

      expect(simulated.simulation.plannedBunkCount, 2);
      expect(simulated.simulation.mustAttendCount, 3);
      expect(simulated.simulation.optionalCount, 3);
      expect(simulated.simulation.projectedAttended, 9);
      expect(simulated.simulation.projectedHeld, 12);
      expect(simulated.simulation.projectedPercentage, closeTo(75.0, 1e-9));
      expect(simulated.simulation.recoveryPossible, isTrue);
    });

    test(
      'simulation never mutates real records and ignores invalid planned keys',
      () {
        final subject = _subject();
        final now = DateTime(2026, 8, 12, 9, 0);
        final records = [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
          _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.absent),
        ];
        final snapshot = records.map((r) => r.status).toList();
        final baseline = AttendanceCalculator.evaluateSubject(
          subject: subject,
          attendanceRecords: records,
          semester: _semester(),
          now: now,
        );
        final future = baseline.lectures
            .where((l) => l.isUnmarkedFuture)
            .toList();
        final simulated = AttendanceCalculator.evaluateSubject(
          subject: subject,
          attendanceRecords: records,
          semester: _semester(),
          now: now,
          plannedBunkKeys: {future.first.key, 'does-not-exist'},
        );

        expect(records.map((r) => r.status).toList(), snapshot);
        expect(records.length, 2);
        expect(simulated.simulation.plannedBunkKeys, {future.first.key});
        expect(simulated.simulation.plannedBunkCount, 1);
      },
    );

    test('recovery impossible with no remaining lectures after a bunk', () {
      final subject = _subject(schedule: [_slot(DayOfWeek.monday, 10)]);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 3),
      );
      final now = DateTime(2026, 8, 3, 9, 0);
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: const [],
        semester: semester,
        now: now,
      );
      final future = baseline.lectures.single;
      final simulated = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: const [],
        semester: semester,
        now: now,
        plannedBunkKeys: {future.key},
      );

      expect(simulated.simulation.recoveryPossible, isFalse);
      expect(simulated.simulation.projectedPercentage, closeTo(0.0, 1e-9));
      expect(simulated.simulation.maxPercentage, closeTo(0.0, 1e-9));
    });
  });

  group('Range record builder', () {
    test('builds inclusive records for scheduled lectures only', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 5),
        endDate: DateTime(2026, 8, 10),
        status: AttendanceStatus.preparationLeave,
      );
      expect(records.length, 3); // Wed 5, Fri 7, Mon 10
      expect(
        records.every((r) => r.status == AttendanceStatus.preparationLeave),
        isTrue,
      );
      expect(records.map((r) => r.date.day).toList(), [5, 7, 10]);
      expect(
        records.every((r) => r.slotKey != null && r.slotKey!.isNotEmpty),
        isTrue,
      );
    });

    test(
      'respects manual baseline lock start and keeps both same-day lectures',
      () {
        final subject = _subject(
          schedule: [_slot(DayOfWeek.monday, 9), _slot(DayOfWeek.monday, 11)],
        );
        final records = AttendanceCalculator.buildRangeRecords(
          subject: subject,
          startDate: DateTime(2026, 8, 3),
          endDate: DateTime(2026, 8, 10),
          status: AttendanceStatus.midSemesterExam,
          effectiveFrom: DateTime(2026, 8, 10),
        );
        expect(records.length, 2);
        expect(records.every((r) => r.date == DateTime(2026, 8, 10)), isTrue);
        expect(records.map((r) => r.slotKey).toSet().length, 2);
      },
    );

    test('returns empty for a range with no scheduled lectures', () {
      final subject = _subject();
      final records = AttendanceCalculator.buildRangeRecords(
        subject: subject,
        startDate: DateTime(2026, 8, 8),
        endDate: DateTime(2026, 8, 9),
        status: AttendanceStatus.endSemesterExam,
      );
      expect(records, isEmpty);
    });
  });
}
