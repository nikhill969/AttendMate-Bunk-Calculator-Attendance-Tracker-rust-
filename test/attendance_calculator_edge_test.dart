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
    schedule: schedule ??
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

AttendanceLecture _lectureAt(
  AttendanceEvaluation evaluation,
  DateTime date, {
  int hour = 10,
}) {
  return evaluation.lectures.firstWhere(
    (lecture) =>
        lecture.date == DateTime(date.year, date.month, date.day) &&
        lecture.start.hour == hour,
  );
}

List<String> _futureRoleNames(AttendanceEvaluation evaluation) {
  return evaluation.futureLectures
      .map((lecture) => evaluation.canBunk.roles[lecture.key]!.name)
      .toList();
}

void main() {
  group('Manual baseline interaction', () {
    test('baseline H/A replaces earlier lectures and only later records are added', () {
      final baseSubject = _subject();
      final subject = baseSubject.copyWithManualAttendanceOverride(
        effectiveFrom: DateTime(2026, 8, 10),
        classesHeld: 10,
        classesAttended: 8,
      );
      final now = DateTime(2026, 8, 12, 11, 0);
      final records = [
        // All before the baseline effective date: must be ignored.
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
        // On/after the baseline effective date: counted on top of the baseline.
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );

      expect(result.countingStart, DateTime(2026, 8, 10));
      expect(result.lectures.length, 9, reason: 'Aug 10..28 Mon/Wed/Fri');
      expect(result.lectures.first.date, DateTime(2026, 8, 10));
      expect(result.pastLectures.length, 2);
      expect(result.futureLectures.length, 7);

      expect(result.summary.pastHeld, 12, reason: 'baseline 10 + Aug 10 + Aug 12');
      expect(result.summary.pastAttended, 9, reason: 'baseline 8 + Aug 12 attended');
      expect(result.summary.held, 12);
      expect(result.summary.attended, 9);
      expect(result.summary.remaining, 7);
      expect(result.summary.unmarkedPastCount, 0);
      expect(result.summary.currentPercentage, closeTo(75.0, 1e-9));
      expect(result.summary.needed, 6);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.atOrAboveTarget, isTrue);
      expect(result.summary.targetAttendedTotal, 15);
      expect(result.summary.maxPercentage, closeTo(16 / 19 * 100, 1e-9));

      // Greedy plan starts from the baseline + counted records (12 held, 9 attended).
      expect(result.canBunk.skippableCount, 1);
      expect(result.canBunk.mustAttendCount, 6);
      expect(result.canBunk.projectedHeld, 19);
      expect(result.canBunk.projectedAttended, 15);
      expect(result.canBunk.projectedPercentage, closeTo(15 / 19 * 100, 1e-9));
      expect(
        _futureRoleNames(result),
        [
          'mustAttend', // Aug 14
          'mustAttend', // Aug 17
          'mustAttend', // Aug 19
          'skippable', // Aug 21
          'mustAttend', // Aug 24
          'mustAttend', // Aug 26
          'mustAttend', // Aug 28
        ],
      );
    });

    test('baseline effective before the semester start is clamped to the semester start', () {
      final subject = _subject().copyWithManualAttendanceOverride(
        effectiveFrom: DateTime(2026, 7, 27), // before semester start Aug 3
        classesHeld: 5,
        classesAttended: 4,
      );
      final now = DateTime(2026, 8, 12, 11, 0);
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: _semester(),
        now: now,
      );

      expect(result.countingStart, DateTime(2026, 8, 3));
      expect(result.lectures.length, 12);
      expect(result.summary.pastHeld, 10, reason: 'baseline 5 + 5 attended lectures');
      expect(result.summary.pastAttended, 9, reason: 'baseline 4 + 5 attended lectures');
      expect(result.summary.held, 10);
      expect(result.summary.attended, 9);
      expect(result.summary.remaining, 7);
      expect(result.summary.currentPercentage, closeTo(90.0, 1e-9));
      expect(result.summary.needed, 4);
    });
  });

  group('Legacy day-level records with two same-day lectures', () {
    final twoLectureSchedule = [
      _slot(DayOfWeek.monday, 9),
      _slot(DayOfWeek.monday, 11),
    ];
    final oneDaySemester = _semester(
      start: DateTime(2026, 8, 3),
      end: DateTime(2026, 8, 3),
    );

    test('a day-level Absent applies to both lectures on that day', () {
      final subject = _subject(schedule: twoLectureSchedule);
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.absent),
        ],
        semester: oneDaySemester,
        now: DateTime(2026, 8, 3, 12, 0), // after both lectures
      );

      expect(result.lectures.length, 2);
      expect(result.lectures.every((l) => l.status == AttendanceStatus.absent), isTrue);
      expect(result.lectures.every((l) => l.isExplicit), isTrue);
      expect(result.lectures.every((l) => l.isPast), isTrue);

      expect(result.summary.pastHeld, 2);
      expect(result.summary.pastAttended, 0);
      expect(result.summary.unmarkedPastCount, 0);
      expect(result.summary.held, 2);
      expect(result.summary.attended, 0);
      expect(result.summary.remaining, 0);
      expect(result.summary.currentPercentage, closeTo(0.0, 1e-9));
      expect(result.summary.needed, 2);
      expect(result.summary.reachable, isFalse);
      expect(result.summary.maxPercentage, closeTo(0.0, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(result.canBunk.projectedPercentage, closeTo(0.0, 1e-9));
    });

    test('a day-level Present applies to both lectures on that day', () {
      final subject = _subject(schedule: twoLectureSchedule);
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended),
        ],
        semester: oneDaySemester,
        now: DateTime(2026, 8, 3, 12, 0),
      );

      expect(result.lectures.every((l) => l.status == AttendanceStatus.attended), isTrue);
      expect(result.summary.pastHeld, 2);
      expect(result.summary.pastAttended, 2);
      expect(result.summary.held, 2);
      expect(result.summary.attended, 2);
      expect(result.summary.remaining, 0);
      expect(result.summary.currentPercentage, closeTo(100.0, 1e-9));
      expect(result.summary.needed, 0);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.atOrAboveTarget, isTrue);
    });

    test('an explicit slot record overrides the day-level record for that slot only', () {
      final subject = _subject(schedule: twoLectureSchedule);
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          // Day-level absent first: the explicit 9am record must still win.
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.absent),
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
              slotKey: _slot(DayOfWeek.monday, 9).slotKey),
        ],
        semester: oneDaySemester,
        now: DateTime(2026, 8, 3, 12, 0),
      );

      final first = _lectureAt(result, DateTime(2026, 8, 3), hour: 9);
      final second = _lectureAt(result, DateTime(2026, 8, 3), hour: 11);
      expect(first.status, AttendanceStatus.attended);
      expect(second.status, AttendanceStatus.absent);
      expect(result.summary.held, 2);
      expect(result.summary.attended, 1);
      expect(result.summary.currentPercentage, closeTo(50.0, 1e-9));
      expect(result.summary.needed, 1);
      expect(result.summary.reachable, isFalse);
      expect(result.summary.maxPercentage, closeTo(50.0, 1e-9));
    });

    test('a future day-level Absent fixes both lectures as absent', () {
      final subject = _subject(schedule: twoLectureSchedule);
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.absent),
        ],
        semester: oneDaySemester,
        now: DateTime(2026, 8, 3, 8, 0), // before both lectures
      );

      expect(result.lectures.every((l) => l.isFuture), isTrue);
      expect(result.lectures.every((l) => l.isFixedFuture), isTrue);
      expect(result.summary.pastHeld, 0);
      expect(result.summary.fixedFutureHeld, 2);
      expect(result.summary.fixedFutureAttended, 0);
      expect(result.summary.held, 2);
      expect(result.summary.attended, 0);
      expect(result.summary.remaining, 0);
      expect(result.summary.needed, 2);
      expect(result.summary.reachable, isFalse);
      expect(result.summary.maxPercentage, closeTo(0.0, 1e-9));
      expect(_futureRoleNames(result), ['fixedAbsent', 'fixedAbsent']);
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(result.simulation.fixedAbsentCount, 2);
      expect(result.simulation.projectedHeld, 2);
      expect(result.simulation.projectedAttended, 0);
      expect(result.simulation.projectedAbsent, 2);
      expect(result.simulation.recoveryPossible, isFalse);
    });

    test('a day-level Present on a Sunday overrides the automatic Sunday exclusion', () {
      final subject = _subject(schedule: [
        _slot(DayOfWeek.sunday, 9),
        _slot(DayOfWeek.sunday, 11),
      ]);
      final sunday = _semester(
        start: DateTime(2026, 8, 9),
        end: DateTime(2026, 8, 9),
      );
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 9), AttendanceStatus.attended),
        ],
        semester: sunday,
        now: DateTime(2026, 8, 9, 12, 0),
      );

      expect(result.lectures.every((l) => l.status == AttendanceStatus.attended), isTrue);
      expect(result.summary.excludedCount, 0);
      expect(result.summary.held, 2);
      expect(result.summary.attended, 2);
    });
  });

  group('Fixed future Absent and chronological Can bunk', () {
    test('a fixed future Absent is counted before later unmarked lectures in the greedy plan', () {
      final subject = _subject();
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 21),
      );
      final now = DateTime(2026, 8, 10, 9, 0); // before the Aug 10 lecture
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
        // Future, fixed absent decision.
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      expect(
        result.futureLectures.map((l) => l.date).toList(),
        [
          DateTime(2026, 8, 10),
          DateTime(2026, 8, 12),
          DateTime(2026, 8, 14),
          DateTime(2026, 8, 17),
          DateTime(2026, 8, 19),
          DateTime(2026, 8, 21),
        ],
      );
      expect(result.summary.pastHeld, 3);
      expect(result.summary.pastAttended, 3);
      expect(result.summary.fixedFutureHeld, 1);
      expect(result.summary.fixedFutureAttended, 0);
      expect(result.summary.held, 4);
      expect(result.summary.attended, 3);
      expect(result.summary.remaining, 5);
      expect(result.summary.currentPercentage, closeTo(75.0, 1e-9));
      expect(result.summary.needed, 4);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.maxPercentage, closeTo(8 / 9 * 100, 1e-9));

      // Chronological greedy plan: Aug 10 skippable, Aug 12 fixed absent,
      // then every later unmarked lecture is must-attend (4 of them).
      // If the fixed absence were deferred, Aug 21 would also be skippable
      // and the projected percentage would drop below 75%.
      expect(_futureRoleNames(result), [
        'skippable', // Aug 10
        'fixedAbsent', // Aug 12
        'mustAttend', // Aug 14
        'mustAttend', // Aug 17
        'mustAttend', // Aug 19
        'mustAttend', // Aug 21
      ]);
      expect(result.canBunk.skippableCount, 1);
      expect(result.canBunk.mustAttendCount, 4);
      expect(result.canBunk.projectedHeld, 9);
      expect(result.canBunk.projectedAttended, 7);
      expect(result.canBunk.projectedPercentage, closeTo(7 / 9 * 100, 1e-9));

      // Simulation assumes all unmarked future lectures are attended, and
      // includes the fixed absence in the projection.
      expect(result.simulation.plannedBunkCount, 0);
      expect(result.simulation.fixedAbsentCount, 1);
      expect(result.simulation.projectedHeld, 9);
      expect(result.simulation.projectedAttended, 8);
      expect(result.simulation.projectedPercentage, closeTo(8 / 9 * 100, 1e-9));
      expect(result.simulation.recoveryPossible, isTrue);
      expect(result.simulation.roles[_lectureAt(result, DateTime(2026, 8, 12)).key],
          LectureSimulationRole.fixedAbsent);

      // Planning a bunk on Aug 10 keeps the fixed absence and forces a
      // three-lecture recovery block (Aug 14, 17, 19); Aug 21 is optional
      // again because the projection is back at exactly 75% after Aug 19.
      // Final projection: 7 attended of 9 held = 77.78%.
      final aug10 = _lectureAt(result, DateTime(2026, 8, 10));
      final planned = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {aug10.key},
      );
      expect(planned.simulation.plannedBunkCount, 1);
      expect(planned.simulation.mustAttendCount, 3);
      expect(planned.simulation.optionalCount, 1);
      expect(planned.simulation.projectedHeld, 9);
      expect(planned.simulation.projectedAttended, 7);
      expect(planned.simulation.projectedPercentage, closeTo(7 / 9 * 100, 1e-9));
      expect(planned.simulation.recoveryPossible, isTrue);
      expect(planned.simulation.roles[aug10.key], LectureSimulationRole.plannedBunk);
      expect(planned.simulation.roles[_lectureAt(planned, DateTime(2026, 8, 12)).key],
          LectureSimulationRole.fixedAbsent);
      expect(planned.simulation.roles[_lectureAt(planned, DateTime(2026, 8, 14)).key],
          LectureSimulationRole.mustAttend);
      expect(planned.simulation.roles[_lectureAt(planned, DateTime(2026, 8, 17)).key],
          LectureSimulationRole.mustAttend);
      expect(planned.simulation.roles[_lectureAt(planned, DateTime(2026, 8, 19)).key],
          LectureSimulationRole.mustAttend);
      expect(planned.simulation.roles[_lectureAt(planned, DateTime(2026, 8, 21)).key],
          LectureSimulationRole.optional);
    });
  });

  group('No remaining lectures', () {
    test('single attended lecture with no future lectures', () {
      final subject = _subject(schedule: [_slot(DayOfWeek.monday, 10)]);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 3),
      );
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
              slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        ],
        semester: semester,
        now: DateTime(2026, 8, 3, 11, 0), // lecture already held
      );

      expect(result.summary.held, 1);
      expect(result.summary.attended, 1);
      expect(result.summary.remaining, 0);
      expect(result.summary.needed, 0);
      expect(result.summary.targetAttendedTotal, 1);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.atOrAboveTarget, isTrue);
      expect(result.summary.currentPercentage, closeTo(100.0, 1e-9));
      expect(result.summary.maxPercentage, closeTo(100.0, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(result.canBunk.roles, isEmpty);
      expect(result.canBunk.projectedHeld, 1);
      expect(result.canBunk.projectedAttended, 1);
      expect(result.canBunk.projectedPercentage, closeTo(100.0, 1e-9));
      expect(result.simulation.plannedBunkCount, 0);
      expect(result.simulation.mustAttendCount, 0);
      expect(result.simulation.optionalCount, 0);
      expect(result.simulation.roles, isEmpty);
      expect(result.simulation.projectedHeld, 1);
      expect(result.simulation.projectedAttended, 1);
      expect(result.simulation.projectedAbsent, 0);
      expect(result.simulation.recoveryPossible, isTrue);
      expect(result.simulation.hasPlannedBunks, isFalse);
    });

    test('single absent lecture with no future lectures is unreachable', () {
      final subject = _subject(schedule: [_slot(DayOfWeek.monday, 10)]);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 3),
      );
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.absent,
              slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        ],
        semester: semester,
        now: DateTime(2026, 8, 3, 11, 0),
      );

      expect(result.summary.held, 1);
      expect(result.summary.attended, 0);
      expect(result.summary.remaining, 0);
      expect(result.summary.needed, 1);
      expect(result.summary.reachable, isFalse);
      expect(result.summary.atOrAboveTarget, isFalse);
      expect(result.summary.currentPercentage, closeTo(0.0, 1e-9));
      expect(result.summary.maxPercentage, closeTo(0.0, 1e-9));
      expect(result.summary.slackPercentage, closeTo(-75.0, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(result.simulation.recoveryPossible, isFalse);
      expect(result.simulation.maxPercentage, closeTo(0.0, 1e-9));
    });

    test('all future lectures fixed Present leaves no unmarked remaining', () {
      final subject = _subject(schedule: [_slot(DayOfWeek.monday, 10)]);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 3),
      );
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: [
          _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
              slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        ],
        semester: semester,
        now: DateTime(2026, 8, 3, 8, 0), // before the lecture
      );

      expect(result.summary.remaining, 0);
      expect(result.summary.fixedFutureHeld, 1);
      expect(result.summary.fixedFutureAttended, 1);
      expect(result.summary.held, 1);
      expect(result.summary.attended, 1);
      expect(result.summary.needed, 0);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.currentPercentage, closeTo(100.0, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(_futureRoleNames(result), ['fixedPresent']);
      expect(result.simulation.fixedPresentCount, 1);
      expect(result.simulation.projectedHeld, 1);
      expect(result.simulation.projectedAttended, 1);
      expect(result.simulation.recoveryPossible, isTrue);
    });

    test('a subject with no scheduled lectures has safe zero totals', () {
      final subject = _subject(schedule: const []);
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: const [],
        semester: _semester(start: DateTime(2026, 8, 3), end: DateTime(2026, 8, 3)),
        now: DateTime(2026, 8, 3, 8, 0),
      );

      expect(result.lectures, isEmpty);
      expect(result.byKey, isEmpty);
      expect(result.lecturesByDate, isEmpty);
      expect(result.pastLectures, isEmpty);
      expect(result.futureLectures, isEmpty);
      expect(result.summary.held, 0);
      expect(result.summary.attended, 0);
      expect(result.summary.remaining, 0);
      expect(result.summary.totalLectures, 0);
      expect(result.summary.targetAttendedTotal, 0);
      expect(result.summary.needed, 0);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.atOrAboveTarget, isTrue);
      expect(result.summary.hasHeldLectures, isFalse);
      expect(result.summary.currentPercentage, closeTo(100.0, 1e-9));
      expect(result.summary.maxPercentage, closeTo(100.0, 1e-9));
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 0);
      expect(result.canBunk.projectedPercentage, closeTo(100.0, 1e-9));
      expect(result.simulation.projectedPercentage, closeTo(100.0, 1e-9));
      expect(result.simulation.maxPercentage, closeTo(100.0, 1e-9));
      expect(result.simulation.recoveryPossible, isTrue);
    });
  });

  group('Planned bunk keys on ineligible lectures are ignored', () {
    test('fixed, excluded, past and unknown keys are dropped from the simulation', () {
      final subject = _subject();
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 17),
      );
      final now = DateTime(2026, 8, 10, 9, 0); // before Aug 10
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
        // Future fixed Present, future fixed Absent and future excluded.
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 14), AttendanceStatus.preparationLeave,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
      ];

      final baseline = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      expect(baseline.summary.pastHeld, 3);
      expect(baseline.summary.pastAttended, 3);
      expect(baseline.summary.fixedFutureHeld, 2);
      expect(baseline.summary.fixedFutureAttended, 1);
      expect(baseline.summary.held, 5);
      expect(baseline.summary.attended, 4);
      expect(baseline.summary.remaining, 1);
      expect(baseline.summary.excludedCount, 1);
      expect(baseline.summary.currentPercentage, closeTo(80.0, 1e-9));
      expect(baseline.summary.needed, 1);
      expect(baseline.summary.reachable, isTrue);

      final aug10 = _lectureAt(baseline, DateTime(2026, 8, 10)); // fixed present
      final aug12 = _lectureAt(baseline, DateTime(2026, 8, 12)); // fixed absent
      final aug14 = _lectureAt(baseline, DateTime(2026, 8, 14)); // excluded
      final aug17 = _lectureAt(baseline, DateTime(2026, 8, 17)); // unmarked
      final aug7 = _lectureAt(baseline, DateTime(2026, 8, 7)); // past

      expect(aug10.isFixedFuture, isTrue);
      expect(aug12.isFixedFuture, isTrue);
      expect(aug14.isExcluded, isTrue);
      expect(aug17.isUnmarkedFuture, isTrue);
      expect(aug7.isPast, isTrue);

      final simulated = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {
          aug10.key,
          aug12.key,
          aug14.key,
          aug7.key,
          'unknown-key',
          aug17.key,
        },
      );

      expect(simulated.simulation.plannedBunkKeys, {aug17.key});
      expect(simulated.simulation.plannedBunkCount, 1);
      expect(simulated.simulation.hasPlannedBunks, isTrue);
      expect(simulated.simulation.fixedPresentCount, 1);
      expect(simulated.simulation.fixedAbsentCount, 1);
      expect(simulated.simulation.mustAttendCount, 0);
      expect(simulated.simulation.optionalCount, 0);
      expect(simulated.simulation.roles[aug10.key], LectureSimulationRole.fixedPresent);
      expect(simulated.simulation.roles[aug12.key], LectureSimulationRole.fixedAbsent);
      expect(simulated.simulation.roles[aug14.key], LectureSimulationRole.excluded);
      expect(simulated.simulation.roles[aug17.key], LectureSimulationRole.plannedBunk);
      expect(simulated.simulation.roles.containsKey(aug7.key), isFalse,
          reason: 'past lectures never get simulation roles');
      expect(simulated.simulation.projectedHeld, 6);
      expect(simulated.simulation.projectedAttended, 4);
      expect(simulated.simulation.projectedAbsent, 2);
      expect(simulated.simulation.projectedPercentage, closeTo(4 / 6 * 100, 1e-9));
      expect(simulated.simulation.maxPercentage, closeTo(4 / 6 * 100, 1e-9));
      expect(simulated.simulation.recoveryPossible, isFalse);

      // Summary counts are unaffected by the simulation.
      expect(simulated.summary.held, baseline.summary.held);
      expect(simulated.summary.attended, baseline.summary.attended);
      expect(simulated.summary.remaining, baseline.summary.remaining);
      expect(simulated.summary.excludedCount, baseline.summary.excludedCount);
    });

    test('only ineligible keys behaves exactly like an empty planned set', () {
      final subject = _subject();
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 14),
      );
      final now = DateTime(2026, 8, 10, 9, 0);
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.cancelled,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
      ];

      final baseline = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );
      final invalidOnly = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {
          _lectureAt(baseline, DateTime(2026, 8, 3)).key, // past
          _lectureAt(baseline, DateTime(2026, 8, 12)).key, // excluded
          'not-a-lecture',
        },
      );

      expect(invalidOnly.simulation.plannedBunkKeys, isEmpty);
      expect(invalidOnly.simulation.plannedBunkCount, 0);
      expect(invalidOnly.simulation.hasPlannedBunks, isFalse);
      expect(invalidOnly.simulation.roles, baseline.simulation.roles);
      expect(invalidOnly.simulation.mustAttendCount, baseline.simulation.mustAttendCount);
      expect(invalidOnly.simulation.optionalCount, baseline.simulation.optionalCount);
      expect(invalidOnly.simulation.projectedHeld, baseline.simulation.projectedHeld);
      expect(invalidOnly.simulation.projectedAttended, baseline.simulation.projectedAttended);
      expect(invalidOnly.simulation.projectedPercentage, baseline.simulation.projectedPercentage);
      expect(invalidOnly.simulation.recoveryPossible, baseline.simulation.recoveryPossible);
    });
  });

  group('Projection counts with two same-day lectures', () {
    final schedule = [_slot(DayOfWeek.monday, 9), _slot(DayOfWeek.monday, 11)];
    final semester = _semester(
      start: DateTime(2026, 8, 3),
      end: DateTime(2026, 8, 10),
    );
    final now = DateTime(2026, 8, 10, 8, 0); // before both Aug 10 lectures
    final records = [
      _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
          slotKey: _slot(DayOfWeek.monday, 9).slotKey),
      _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
          slotKey: _slot(DayOfWeek.monday, 11).slotKey),
    ];

    test('baseline, Can bunk and empty-plan simulation count each same-day lecture', () {
      final result = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      expect(result.pastLectures.length, 2);
      expect(result.futureLectures.length, 2);
      expect(result.summary.held, 2);
      expect(result.summary.attended, 2);
      expect(result.summary.remaining, 2);
      expect(result.summary.currentPercentage, closeTo(100.0, 1e-9));
      expect(result.summary.needed, 1);
      expect(result.summary.reachable, isTrue);
      expect(result.summary.maxPercentage, closeTo(100.0, 1e-9));

      // Can bunk: the 9am lecture is must-attend, the 11am one is skippable.
      expect(_futureRoleNames(result), ['mustAttend', 'skippable']);
      expect(result.canBunk.mustAttendCount, 1);
      expect(result.canBunk.skippableCount, 1);
      expect(result.canBunk.projectedHeld, 4);
      expect(result.canBunk.projectedAttended, 3);
      expect(result.canBunk.projectedPercentage, closeTo(75.0, 1e-9));

      // Empty plan assumes both future lectures are attended.
      expect(result.simulation.plannedBunkCount, 0);
      expect(result.simulation.optionalCount, 2);
      expect(result.simulation.mustAttendCount, 0);
      expect(result.simulation.projectedHeld, 4);
      expect(result.simulation.projectedAttended, 4);
      expect(result.simulation.projectedAbsent, 0);
      expect(result.simulation.projectedPercentage, closeTo(100.0, 1e-9));
      expect(result.simulation.recoveryPossible, isTrue);
      expect(result.simulation.hasPlannedBunks, isFalse);
      expect(result.simulation.roles.values.toSet(), {LectureSimulationRole.optional});
    });

    test('planning a bunk on the first of two same-day lectures forces the second as recovery', () {
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
      );
      final first = _lectureAt(baseline, DateTime(2026, 8, 10), hour: 9);
      final second = _lectureAt(baseline, DateTime(2026, 8, 10), hour: 11);

      final simulated = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {first.key},
      );

      expect(simulated.simulation.plannedBunkCount, 1);
      expect(simulated.simulation.mustAttendCount, 1);
      expect(simulated.simulation.optionalCount, 0);
      expect(simulated.simulation.roles[first.key], LectureSimulationRole.plannedBunk);
      expect(simulated.simulation.roles[second.key], LectureSimulationRole.mustAttend);
      expect(simulated.simulation.projectedHeld, 4);
      expect(simulated.simulation.projectedAttended, 3);
      expect(simulated.simulation.projectedAbsent, 1);
      expect(simulated.simulation.projectedPercentage, closeTo(75.0, 1e-9));
      expect(simulated.simulation.recoveryPossible, isTrue);
    });

    test('planning a bunk on the second of two same-day lectures leaves the first optional', () {
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
      );
      final first = _lectureAt(baseline, DateTime(2026, 8, 10), hour: 9);
      final second = _lectureAt(baseline, DateTime(2026, 8, 10), hour: 11);

      final simulated = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {second.key},
      );

      expect(simulated.simulation.plannedBunkCount, 1);
      expect(simulated.simulation.mustAttendCount, 0);
      expect(simulated.simulation.optionalCount, 1);
      expect(simulated.simulation.roles[first.key], LectureSimulationRole.optional);
      expect(simulated.simulation.roles[second.key], LectureSimulationRole.plannedBunk);
      expect(simulated.simulation.projectedHeld, 4);
      expect(simulated.simulation.projectedAttended, 3);
      expect(simulated.simulation.projectedPercentage, closeTo(75.0, 1e-9));
      expect(simulated.simulation.recoveryPossible, isTrue);
    });

    test('planning both same-day lectures as bunks is unreachable at 50%', () {
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
      );
      final first = _lectureAt(baseline, DateTime(2026, 8, 10), hour: 9);
      final second = _lectureAt(baseline, DateTime(2026, 8, 10), hour: 11);

      final simulated = AttendanceCalculator.evaluateSubject(
        subject: _subject(schedule: schedule),
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {first.key, second.key},
      );

      expect(simulated.simulation.plannedBunkCount, 2);
      expect(simulated.simulation.mustAttendCount, 0);
      expect(simulated.simulation.optionalCount, 0);
      expect(simulated.simulation.projectedHeld, 4);
      expect(simulated.simulation.projectedAttended, 2);
      expect(simulated.simulation.projectedAbsent, 2);
      expect(simulated.simulation.projectedPercentage, closeTo(50.0, 1e-9));
      expect(simulated.simulation.maxPercentage, closeTo(50.0, 1e-9));
      expect(simulated.simulation.recoveryPossible, isFalse);
    });
  });

  group('Unreachable target and fixed 75% target', () {
    test('unreachable target reports needed > R and the max achievable formula', () {
      final subject = _subject();
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 10),
      );
      final now = DateTime(2026, 8, 10, 8, 0); // before the Aug 10 lecture
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
      ];

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      expect(result.summary.held, 3);
      expect(result.summary.attended, 0);
      expect(result.summary.remaining, 1);
      expect(result.summary.totalLectures, 4);
      expect(result.summary.targetAttendedTotal, 3);
      expect(result.summary.needed, 3);
      expect(result.summary.needed, greaterThan(result.summary.remaining));
      expect(result.summary.reachable, isFalse);
      expect(result.summary.atOrAboveTarget, isFalse);
      expect(result.summary.currentPercentage, closeTo(0.0, 1e-9));
      expect(result.summary.slackPercentage, closeTo(-75.0, 1e-9));
      expect(result.summary.maxPercentage, closeTo(25.0, 1e-9));
      expect(
        result.summary.maxPercentage,
        closeTo(
          (result.summary.attended + result.summary.remaining) /
                  (result.summary.held + result.summary.remaining) *
                  100,
          1e-9,
        ),
      );

      // Even attending every remaining lecture only reaches the max.
      expect(_futureRoleNames(result), ['mustAttend']);
      expect(result.canBunk.skippableCount, 0);
      expect(result.canBunk.mustAttendCount, 1);
      expect(result.canBunk.projectedHeld, 4);
      expect(result.canBunk.projectedAttended, 1);
      expect(result.canBunk.projectedPercentage, closeTo(25.0, 1e-9));

      final aug10 = _lectureAt(result, DateTime(2026, 8, 10));
      final simulated = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {aug10.key},
      );
      expect(simulated.simulation.recoveryPossible, isFalse);
      expect(simulated.simulation.projectedHeld, 4);
      expect(simulated.simulation.projectedAttended, 0);
      expect(simulated.simulation.projectedPercentage, closeTo(0.0, 1e-9));
      expect(simulated.simulation.maxPercentage, closeTo(0.0, 1e-9));
    });

    test('new per-subject metrics use a fixed 75% target regardless of subject.targetAttendance', () {
      final subject = _subject(targetAttendance: 90);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 14),
      );
      final now = DateTime(2026, 8, 10, 9, 0); // before Aug 10
      final records = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
      ];

      expect(AttendanceCalculator.defaultTargetPercentage, 75.0);
      expect(subject.targetAttendance, 90);

      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );

      // 3 attended of 3 held + 3 remaining = 6 total -> ceil(4.5) = 5 needed total.
      expect(result.summary.targetPercentage, 75.0);
      expect(result.summary.held, 3);
      expect(result.summary.attended, 3);
      expect(result.summary.remaining, 3);
      expect(result.summary.targetAttendedTotal, 5);
      expect(result.summary.needed, 2);
      expect(result.summary.reachable, isTrue);
      expect(_futureRoleNames(result), ['skippable', 'mustAttend', 'mustAttend']);
      expect(result.canBunk.skippableCount, 1);
      expect(result.canBunk.mustAttendCount, 2);
      expect(result.canBunk.projectedAttended, 5);
      expect(result.canBunk.projectedHeld, 6);
      expect(result.canBunk.projectedPercentage, closeTo(5 / 6 * 100, 1e-9));
    });
  });

  group('Reset simulation is an empty planned set', () {
    final subject = _subject();
    final semester = _semester(
      start: DateTime(2026, 8, 3),
      end: DateTime(2026, 8, 21),
    );
    final now = DateTime(2026, 8, 12, 9, 0); // before Aug 12
    final records = [
      _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
          slotKey: _slot(DayOfWeek.monday, 10).slotKey),
      _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
          slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
      _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.absent,
          slotKey: _slot(DayOfWeek.friday, 10).slotKey),
      _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.attended,
          slotKey: _slot(DayOfWeek.monday, 10).slotKey),
    ];

    test('clearing planned bunks restores the all-future-attended projection', () {
      final baseline = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
      );
      final future = baseline.futureLectures;
      expect(future.map((l) => l.date).toList(), [
        DateTime(2026, 8, 12),
        DateTime(2026, 8, 14),
        DateTime(2026, 8, 17),
        DateTime(2026, 8, 19),
        DateTime(2026, 8, 21),
      ]);
      expect(baseline.summary.held, 4);
      expect(baseline.summary.attended, 3);
      expect(baseline.summary.remaining, 5);
      expect(baseline.summary.currentPercentage, closeTo(75.0, 1e-9));
      expect(baseline.summary.needed, 4);

      final bunked = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: {future[0].key, future[1].key},
      );
      expect(bunked.simulation.plannedBunkCount, 2);
      expect(bunked.simulation.hasPlannedBunks, isTrue);
      expect(bunked.simulation.mustAttendCount, 3);
      expect(bunked.simulation.optionalCount, 0);
      expect(bunked.simulation.projectedHeld, 9);
      expect(bunked.simulation.projectedAttended, 6);
      expect(bunked.simulation.projectedPercentage, closeTo(6 / 9 * 100, 1e-9));
      expect(bunked.simulation.recoveryPossible, isFalse);
      expect(bunked.simulation.roles[future[0].key], LectureSimulationRole.plannedBunk);
      expect(bunked.simulation.roles[future[1].key], LectureSimulationRole.plannedBunk);

      // Reset: pass an empty planned-bunk set (the UI's reset action).
      final reset = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: records,
        semester: semester,
        now: now,
        plannedBunkKeys: const <String>{},
      );

      expect(reset.simulation.plannedBunkKeys, isEmpty);
      expect(reset.simulation.plannedBunkCount, 0);
      expect(reset.simulation.hasPlannedBunks, isFalse);
      expect(reset.simulation.mustAttendCount, 0);
      expect(reset.simulation.optionalCount, 5);
      expect(reset.simulation.projectedHeld, 9);
      expect(reset.simulation.projectedAttended, 8);
      expect(reset.simulation.projectedAbsent, 1);
      expect(reset.simulation.projectedPercentage, closeTo(8 / 9 * 100, 1e-9));
      expect(reset.simulation.maxPercentage, closeTo(8 / 9 * 100, 1e-9));
      expect(reset.simulation.recoveryPossible, isTrue);
      expect(reset.simulation.roles.values.toSet(), {LectureSimulationRole.optional});

      // Reset matches a fresh evaluation with no planned keys at all.
      expect(reset.simulation.roles, baseline.simulation.roles);
      expect(reset.simulation.mustAttendCount, baseline.simulation.mustAttendCount);
      expect(reset.simulation.optionalCount, baseline.simulation.optionalCount);
      expect(reset.simulation.projectedHeld, baseline.simulation.projectedHeld);
      expect(reset.simulation.projectedAttended, baseline.simulation.projectedAttended);
      expect(reset.simulation.projectedPercentage, baseline.simulation.projectedPercentage);
      expect(reset.simulation.recoveryPossible, baseline.simulation.recoveryPossible);

      // Summary metrics are never changed by a simulation or its reset.
      expect(reset.summary.held, baseline.summary.held);
      expect(reset.summary.attended, baseline.summary.attended);
      expect(reset.summary.remaining, baseline.summary.remaining);
      expect(reset.summary.currentPercentage, baseline.summary.currentPercentage);
    });
  });

  group('AttendanceEvaluation lookup helpers', () {
    test('lecturesOn, lectureByKey, byKey and future/past partition agree', () {
      final subject = _subject(schedule: [
        _slot(DayOfWeek.monday, 9),
        _slot(DayOfWeek.monday, 11),
      ]);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 10),
      );
      final result = AttendanceCalculator.evaluateSubject(
        subject: subject,
        attendanceRecords: const [],
        semester: semester,
        now: DateTime(2026, 8, 10, 9, 30), // 9am held, 11am future
      );

      expect(result.lectures.length, 4);
      expect(result.byKey.length, 4);
      expect(result.lecturesByDate.keys.toSet(), {
        DateTime(2026, 8, 3),
        DateTime(2026, 8, 10),
      });
      for (final lecture in result.lectures) {
        expect(result.lectureByKey(lecture.key), same(lecture));
      }
      expect(result.lectureByKey('missing'), isNull);

      final monday = result.lecturesOn(DateTime(2026, 8, 10, 15, 45));
      expect(monday.map((l) => l.start.hour).toList(), [9, 11]);
      expect(monday.every((l) => l.date == DateTime(2026, 8, 10)), isTrue);
      expect(result.lecturesOn(DateTime(2026, 8, 4)), isEmpty);

      expect(result.pastLectures.length, 3); // Aug 3 x2, Aug 10 9am
      expect(result.futureLectures.length, 1); // Aug 10 11am
      expect(
        [...result.pastLectures, ...result.futureLectures].map((l) => l.key).toSet(),
        result.lectures.map((l) => l.key).toSet(),
      );
      expect(result.futureLectures.single.start.hour, 11);
    });
  });

  group('aggregateSummaries', () {
    test('aggregates weighted counts, excluded totals and overall reachability', () {
      final now = DateTime(2026, 8, 14, 11, 0);
      final semester = _semester(
        start: DateTime(2026, 8, 3),
        end: DateTime(2026, 8, 14),
      );

      // Subject A: Mon/Wed/Fri, 3 attended of 6 held (50%).
      final subjectA = _subject();
      final recordsA = [
        _record('dbms', DateTime(2026, 8, 3), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 5), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 7), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 10), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.monday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 12), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.wednesday, 10).slotKey),
        _record('dbms', DateTime(2026, 8, 14), AttendanceStatus.absent,
            slotKey: _slot(DayOfWeek.friday, 10).slotKey),
      ];
      final summaryA = AttendanceCalculator.evaluateSubject(
        subject: subjectA,
        attendanceRecords: recordsA,
        semester: semester,
        now: now,
      ).summary;
      expect(summaryA.held, 6);
      expect(summaryA.attended, 3);

      // Subject B: Tue/Thu, 4 attended of 4 held (100%).
      final subjectB = _subject(
        id: 'os',
        schedule: [_slot(DayOfWeek.tuesday, 10), _slot(DayOfWeek.thursday, 10)],
      );
      final recordsB = [
        _record('os', DateTime(2026, 8, 4), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.tuesday, 10).slotKey),
        _record('os', DateTime(2026, 8, 6), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.thursday, 10).slotKey),
        _record('os', DateTime(2026, 8, 11), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.tuesday, 10).slotKey),
        _record('os', DateTime(2026, 8, 13), AttendanceStatus.attended,
            slotKey: _slot(DayOfWeek.thursday, 10).slotKey),
      ];
      final summaryB = AttendanceCalculator.evaluateSubject(
        subject: subjectB,
        attendanceRecords: recordsB,
        semester: semester,
        now: now,
      ).summary;
      expect(summaryB.held, 4);
      expect(summaryB.attended, 4);

      // Subject C: only excluded lectures (Preparation Leave + Mid-Semester Exam).
      final subjectC = _subject(
        id: 'cn',
        schedule: [_slot(DayOfWeek.monday, 14)],
      );
      final recordsC = [
        _record('cn', DateTime(2026, 8, 3), AttendanceStatus.preparationLeave,
            slotKey: _slot(DayOfWeek.monday, 14).slotKey),
        _record('cn', DateTime(2026, 8, 10), AttendanceStatus.midSemesterExam,
            slotKey: _slot(DayOfWeek.monday, 14).slotKey),
      ];
      final summaryC = AttendanceCalculator.evaluateSubject(
        subject: subjectC,
        attendanceRecords: recordsC,
        semester: semester,
        now: now,
      ).summary;
      expect(summaryC.held, 0);
      expect(summaryC.excludedCount, 2);

      final aggregate = AttendanceCalculator.aggregateSummaries(
        [summaryA, summaryB, summaryC],
      );

      expect(aggregate.held, 10);
      expect(aggregate.attended, 7);
      expect(aggregate.remaining, 0);
      expect(aggregate.excludedCount, 2);
      expect(aggregate.pastHeld, 10);
      expect(aggregate.pastAttended, 7);
      expect(aggregate.totalLectures, 10);
      // Weighted: 7/10 = 70%, not the average of 50%, 100% and 100%.
      expect(aggregate.currentPercentage, closeTo(70.0, 1e-9));
      expect(aggregate.targetAttendedTotal, 8);
      expect(aggregate.needed, 1);
      expect(aggregate.reachable, isFalse);
      expect(aggregate.atOrAboveTarget, isFalse);
      expect(aggregate.slackPercentage, closeTo(-5.0, 1e-9));
      expect(aggregate.maxPercentage, closeTo(70.0, 1e-9));
      expect(aggregate.hasHeldLectures, isTrue);
    });
  });
}