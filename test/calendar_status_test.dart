import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/attendance/attendance_status_style.dart';
import 'package:attendmate/features/calendar/calendar_utils.dart';
import 'package:attendmate/features/planner/planned_leave_model.dart';
import 'package:attendmate/features/subject/subject_model.dart';

TimeSlot _slot(DayOfWeek day, int startHour) {
  return TimeSlot(
    day: day,
    startTime: TimeOfDay(hour: startHour, minute: 0),
    endTime: TimeOfDay(hour: startHour + 1, minute: 0),
  );
}

Subject _subject({
  String id = 'sub-mon',
  String name = 'DBMS',
  List<TimeSlot>? schedule,
}) {
  return Subject(
    id: id,
    name: name,
    acronym: name,
    color: Colors.indigo,
    schedule: schedule ?? [_slot(DayOfWeek.monday, 10)],
  );
}

List<Attendance> _recordsForSubject(
  Subject subject,
  DateTime date,
  AttendanceStatus status,
) {
  return subject.schedule
      .map((slot) => Attendance(
            subjectId: subject.id,
            date: date,
            status: status,
            slotKey: slot.slotKey,
          ))
      .toList();
}

/// Fixed "today" for deterministic past/future day states.
final DateTime _fixedNow = DateTime(2026, 8, 10, 12, 0);

CalendarDayInfo _dayState({
  required DateTime date,
  required List<Subject> subjects,
  List<Attendance> records = const [],
  Map<DateTime, List<Attendance>>? indexedRecords,
  List<PlannedLeave> plannedLeaves = const [],
  DateTime? now,
}) {
  return CalendarUtils.getDayState(
    date: date,
    subjects: subjects,
    attendanceRecords: records,
    indexedRecords: indexedRecords,
    plannedLeaves: plannedLeaves,
    now: now ?? _fixedNow,
  );
}

void main() {
  // 2026-08-03 is a Monday, 2026-08-09 is a Sunday, 2026-08-10 is a Monday,
  // 2026-08-16 is a Sunday and 2026-08-17 is a Monday.
  final pastMonday = DateTime(2026, 8, 3);
  final todayMonday = DateTime(2026, 8, 10);
  final futureMonday = DateTime(2026, 8, 17);
  final pastSunday = DateTime(2026, 8, 9);
  final futureSunday = DateTime(2026, 8, 16);

  group('DayState enum compatibility', () {
    test('existing indices 0-8 are unchanged and new states are appended', () {
      expect(DayState.values.length, 14);
      expect(DayState.values.sublist(0, 9), [
        DayState.noClasses,
        DayState.classesNotMarked,
        DayState.classesMarked,
        DayState.holiday,
        DayState.attendedFullDay,
        DayState.bunkedFullDay,
        DayState.futureClasses,
        DayState.plannedLeave,
        DayState.locked,
      ]);
      expect(DayState.values.sublist(9), [
        DayState.preparationLeave,
        DayState.sunday,
        DayState.midSemesterExam,
        DayState.endSemesterExam,
        DayState.labPoeExam,
      ]);
      for (final state in DayState.values) {
        expect(state.index, DayState.values.indexOf(state));
      }
    });

    test('every DayState has a label, color and icon', () {
      for (final state in DayState.values) {
        expect(CalendarUtils.getStateLabel(state), isNotEmpty, reason: state.name);
        expect(CalendarUtils.getStateIcon(state), isNotNull, reason: state.name);
        expect(CalendarUtils.getStateColor(state), isNotNull, reason: state.name);
      }
    });
  });

  group('dayStateForExcludedStatus', () {
    test('maps every excluded status to its day state', () {
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.cancelled),
          DayState.holiday);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.preparationLeave),
          DayState.preparationLeave);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.sunday),
          DayState.sunday);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.midSemesterExam),
          DayState.midSemesterExam);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.endSemesterExam),
          DayState.endSemesterExam);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.labPoeExam),
          DayState.labPoeExam);
    });

    test('returns null for counting statuses (Present / Absent / Planned Absent)', () {
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.attended), isNull);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.absent), isNull);
      expect(CalendarUtils.dayStateForExcludedStatus(AttendanceStatus.plannedAbsent), isNull);
    });

    test('every excluded status maps to a DayState and counting statuses map to null', () {
      for (final status in AttendanceStatus.values) {
        final mapped = CalendarUtils.dayStateForExcludedStatus(status);
        if (status.isExcludedFromAttendance) {
          expect(mapped, isNotNull, reason: '${status.name} must map to a DayState');
          expect(DayState.values, contains(mapped), reason: status.name);
          if (status == AttendanceStatus.cancelled) {
            // Holiday keeps its existing DayState value.
            expect(mapped, DayState.holiday);
          } else {
            expect(DayState.values.sublist(9), contains(mapped), reason: status.name);
          }
        } else {
          expect(mapped, isNull, reason: '${status.name} must not map to a day state');
        }
      }
    });
  });

  group('Day state metadata for new statuses', () {
    test('new day-state labels, colors and icons match AttendanceStatusStyles', () {
      const mappings = <AttendanceStatus, DayState>{
        AttendanceStatus.preparationLeave: DayState.preparationLeave,
        AttendanceStatus.sunday: DayState.sunday,
        AttendanceStatus.midSemesterExam: DayState.midSemesterExam,
        AttendanceStatus.endSemesterExam: DayState.endSemesterExam,
        AttendanceStatus.labPoeExam: DayState.labPoeExam,
      };
      for (final entry in mappings.entries) {
        final status = entry.key;
        final state = entry.value;
        expect(CalendarUtils.getStateLabel(state), status.label, reason: status.name);
        expect(CalendarUtils.getStateColor(state), status.color, reason: status.name);
        expect(CalendarUtils.getStateIcon(state), status.icon, reason: status.name);
      }
    });

    test('existing day-state labels, colors and icons are unchanged', () {
      const expected = <DayState, ({String label, Color color, IconData icon})>{
        DayState.noClasses: (label: 'No Classes', color: Color(0xFF9E9E9E), icon: Icons.block),
        DayState.classesNotMarked: (label: 'Not Marked', color: Color(0xFFFFA726), icon: Icons.help_outline),
        DayState.classesMarked: (label: 'Mixed', color: Color(0xFF42A5F5), icon: Icons.check_circle_outline),
        DayState.holiday: (label: 'Holiday', color: Color(0xFFAB47BC), icon: Icons.celebration),
        DayState.attendedFullDay: (label: 'Full Day', color: Color(0xFF4CAF50), icon: Icons.done_all),
        DayState.bunkedFullDay: (label: 'Bunked', color: Color(0xFFEF5350), icon: Icons.close),
        DayState.futureClasses: (label: 'Upcoming', color: Color(0xFF7E57C2), icon: Icons.schedule),
        DayState.plannedLeave: (label: 'Planned Leave', color: Color(0xFFFF7043), icon: Icons.event_busy_rounded),
        DayState.locked: (label: 'Locked', color: Color(0xFF607D8B), icon: Icons.lock_outline),
      };
      expect(expected.keys.toSet(), DayState.values.sublist(0, 9).toSet());
      for (final entry in expected.entries) {
        expect(CalendarUtils.getStateLabel(entry.key), entry.value.label,
            reason: entry.key.name);
        expect(CalendarUtils.getStateColor(entry.key), entry.value.color,
            reason: entry.key.name);
        expect(CalendarUtils.getStateIcon(entry.key), entry.value.icon,
            reason: entry.key.name);
      }
    });

    test('holiday keeps the cancelled status colour and label', () {
      expect(CalendarUtils.getStateLabel(DayState.holiday),
          AttendanceStatus.cancelled.label);
      expect(CalendarUtils.getStateColor(DayState.holiday),
          AttendanceStatus.cancelled.color);
    });
  });

  group('All-excluded days get their own day state', () {
    final twoSlotSubject = _subject(schedule: [
      _slot(DayOfWeek.monday, 9),
      _slot(DayOfWeek.monday, 11),
    ]);
    const statusToState = <AttendanceStatus, DayState>{
      AttendanceStatus.cancelled: DayState.holiday,
      AttendanceStatus.preparationLeave: DayState.preparationLeave,
      AttendanceStatus.sunday: DayState.sunday,
      AttendanceStatus.midSemesterExam: DayState.midSemesterExam,
      AttendanceStatus.endSemesterExam: DayState.endSemesterExam,
      AttendanceStatus.labPoeExam: DayState.labPoeExam,
    };

    for (final entry in statusToState.entries) {
      test('all ${entry.key.name} lectures on a day -> ${entry.value.name} (past and future)', () {
        for (final date in [pastMonday, futureMonday]) {
          final records = _recordsForSubject(twoSlotSubject, date, entry.key);
          final info = _dayState(
            date: date,
            subjects: [twoSlotSubject],
            records: records,
          );

          expect(info.state, entry.value, reason: 'date $date');
          expect(info.classesCount, 2, reason: 'date $date');
          expect(info.markedClasses, 2, reason: 'date $date');
          expect(info.attendanceRecordsToday.length, 2, reason: 'date $date');
          expect(info.subjectsWithClassesToday.single.id, 'sub-mon');
          expect(CalendarUtils.getStateLabel(info.state), entry.key.label,
              reason: 'date $date');
          expect(CalendarUtils.getStateColor(info.state), entry.key.color,
              reason: 'date $date');
          final expectedIcon = entry.key == AttendanceStatus.cancelled
              ? Icons.celebration
              : entry.key.icon;
          expect(CalendarUtils.getStateIcon(info.state), expectedIcon,
              reason: 'date $date');
          expect(info.state, isNot(DayState.classesNotMarked), reason: 'date $date');
          expect(info.state, isNot(DayState.futureClasses), reason: 'date $date');
          expect(info.state, isNot(DayState.bunkedFullDay), reason: 'date $date');
        }
      });
    }

    test('a single-lecture Preparation Leave day is not Not Marked or Bunked', () {
      final subject = _subject();
      final info = _dayState(
        date: pastMonday,
        subjects: [subject],
        records: _recordsForSubject(subject, pastMonday, AttendanceStatus.preparationLeave),
      );
      expect(info.state, DayState.preparationLeave);
      expect(info.classesCount, 1);
      expect(info.markedClasses, 1);
      expect(CalendarUtils.getStateLabel(info.state), 'Preparation Leave');
      expect(CalendarUtils.getStateColor(info.state), const Color(0xFFFB8C00));
      expect(CalendarUtils.getStateIcon(info.state), Icons.event_note_rounded);
    });

    test('explicit Sunday records on a non-Sunday day show the Sunday state', () {
      // An imported explicit Sunday status should still be excluded on a Monday.
      final info = _dayState(
        date: pastMonday,
        subjects: [twoSlotSubject],
        records: _recordsForSubject(twoSlotSubject, pastMonday, AttendanceStatus.sunday),
      );
      expect(info.state, DayState.sunday);
      expect(info.markedClasses, 2);
    });
  });

  group('Automatic Sunday exclusion', () {
    final sundaySubject = _subject(
      id: 'sub-sun',
      name: 'Makeup Class',
      schedule: [_slot(DayOfWeek.sunday, 10), _slot(DayOfWeek.sunday, 12)],
    );
    final mondaySubject = _subject();

    test('an unmarked Sunday with scheduled classes is excluded, past and future', () {
      for (final date in [pastSunday, futureSunday]) {
        final info = _dayState(date: date, subjects: [sundaySubject]);
        expect(info.state, DayState.sunday, reason: 'date $date');
        expect(info.classesCount, 2, reason: 'date $date');
        expect(info.markedClasses, 2, reason: 'date $date');
        expect(info.attendanceRecordsToday, isEmpty, reason: 'date $date');
        expect(CalendarUtils.getStateLabel(info.state), 'Sunday');
        expect(CalendarUtils.getStateColor(info.state), const Color(0xFF78909C));
        expect(CalendarUtils.getStateIcon(info.state), Icons.weekend_rounded);
      }
    });

    test('a Sunday with no scheduled classes stays No Classes', () {
      final info = _dayState(date: pastSunday, subjects: [mondaySubject]);
      expect(info.state, DayState.noClasses);
      expect(info.classesCount, 0);
    });

    test('explicit Present/Absent records override Sunday for makeup classes', () {
      for (final date in [pastSunday, futureSunday]) {
        final present = _dayState(
          date: date,
          subjects: [sundaySubject],
          records: _recordsForSubject(sundaySubject, date, AttendanceStatus.attended),
        );
        expect(present.state, DayState.attendedFullDay, reason: 'Present on $date');
        expect(present.classesCount, 2);
        expect(present.markedClasses, 2);

        final absent = _dayState(
          date: date,
          subjects: [sundaySubject],
          records: _recordsForSubject(sundaySubject, date, AttendanceStatus.absent),
        );
        expect(absent.state, DayState.bunkedFullDay, reason: 'Absent on $date');
        expect(absent.classesCount, 2);
        expect(absent.markedClasses, 2);
      }
    });

    test('a single explicit Sunday record overrides only that slot', () {
      final presentFirst = [
        Attendance(
          subjectId: sundaySubject.id,
          date: futureSunday,
          status: AttendanceStatus.attended,
          slotKey: sundaySubject.schedule.first.slotKey,
        ),
      ];
      final futureInfo = _dayState(
        date: futureSunday,
        subjects: [sundaySubject],
        records: presentFirst,
      );
      // One slot is explicitly Present, the other is auto-Sunday: mixed.
      expect(futureInfo.state, DayState.classesMarked);
      expect(futureInfo.classesCount, 2);
      expect(futureInfo.markedClasses, 2);

      final pastRecords = [
        Attendance(
          subjectId: sundaySubject.id,
          date: pastSunday,
          status: AttendanceStatus.attended,
          slotKey: sundaySubject.schedule.first.slotKey,
        ),
      ];
      final pastInfo = _dayState(
        date: pastSunday,
        subjects: [sundaySubject],
        records: pastRecords,
      );
      // The other Sunday slot has no explicit record, so it is automatically
      // excluded as Sunday: Present + Sunday is a mixed day, never Not Marked.
      expect(pastInfo.state, DayState.classesMarked);
      expect(pastInfo.classesCount, 2);
      expect(pastInfo.markedClasses, 2);
    });

    test('explicit Preparation Leave on a Sunday shows Preparation Leave', () {
      final info = _dayState(
        date: pastSunday,
        subjects: [sundaySubject],
        records: _recordsForSubject(sundaySubject, pastSunday, AttendanceStatus.preparationLeave),
      );
      expect(info.state, DayState.preparationLeave);
      expect(info.markedClasses, 2);
    });

    test('manual baseline lock wins over automatic Sunday exclusion', () {
      final lockedSubject = sundaySubject.copyWithManualAttendanceOverride(
        effectiveFrom: DateTime(2026, 8, 15),
        classesHeld: 5,
        classesAttended: 4,
      );
      // Aug 9 is before the baseline effective date -> locked.
      final lockedInfo = _dayState(date: pastSunday, subjects: [lockedSubject]);
      expect(lockedInfo.state, DayState.locked);
      expect(lockedInfo.markedClasses, 2);

      // Aug 16 is after the baseline effective date -> automatic Sunday.
      final sundayInfo = _dayState(date: futureSunday, subjects: [lockedSubject]);
      expect(sundayInfo.state, DayState.sunday);
    });
  });

  group('Mixed days with new excluded statuses', () {
    final subjectA = _subject(id: 'sub-a', name: 'DBMS');
    final subjectB = _subject(id: 'sub-b', name: 'OS', schedule: [_slot(DayOfWeek.monday, 12)]);

    test('two different excluded statuses on one day show Mixed', () {
      for (final date in [pastMonday, futureMonday]) {
        final info = _dayState(
          date: date,
          subjects: [subjectA, subjectB],
          records: [
            ..._recordsForSubject(subjectA, date, AttendanceStatus.preparationLeave),
            ..._recordsForSubject(subjectB, date, AttendanceStatus.midSemesterExam),
          ],
        );
        expect(info.state, DayState.classesMarked, reason: 'date $date');
        expect(info.classesCount, 2);
        expect(info.markedClasses, 2);
      }
    });

    test('excluded plus Present on one day shows Mixed', () {
      for (final date in [pastMonday, futureMonday]) {
        final info = _dayState(
          date: date,
          subjects: [subjectA, subjectB],
          records: [
            ..._recordsForSubject(subjectA, date, AttendanceStatus.labPoeExam),
            ..._recordsForSubject(subjectB, date, AttendanceStatus.attended),
          ],
        );
        expect(info.state, DayState.classesMarked, reason: 'date $date');
        expect(info.markedClasses, 2);
      }
    });

    test('excluded plus unmarked on a past day is still Not Marked', () {
      final info = _dayState(
        date: pastMonday,
        subjects: [subjectA, subjectB],
        records: _recordsForSubject(subjectA, pastMonday, AttendanceStatus.endSemesterExam),
      );
      expect(info.state, DayState.classesNotMarked);
      expect(info.classesCount, 2);
      expect(info.markedClasses, 1, reason: 'only the excluded lecture is accounted');
    });

    test('excluded plus unmarked on a future day is Mixed, not Upcoming', () {
      final info = _dayState(
        date: futureMonday,
        subjects: [subjectA, subjectB],
        records: _recordsForSubject(subjectA, futureMonday, AttendanceStatus.endSemesterExam),
      );
      expect(info.state, DayState.classesMarked);
      expect(info.classesCount, 2);
      expect(info.markedClasses, 1);
    });

    test('all lectures sharing the same excluded status show that status state', () {
      for (final date in [pastMonday, futureMonday]) {
        final info = _dayState(
          date: date,
          subjects: [subjectA, subjectB],
          records: [
            ..._recordsForSubject(subjectA, date, AttendanceStatus.midSemesterExam),
            ..._recordsForSubject(subjectB, date, AttendanceStatus.midSemesterExam),
          ],
        );
        expect(info.state, DayState.midSemesterExam, reason: 'date $date');
        expect(info.classesCount, 2);
        expect(info.markedClasses, 2);
      }
    });

    test('holiday plus Preparation Leave is Mixed, not Holiday or Preparation Leave', () {
      for (final date in [pastMonday, futureMonday]) {
        final info = _dayState(
          date: date,
          subjects: [subjectA, subjectB],
          records: [
            ..._recordsForSubject(subjectA, date, AttendanceStatus.cancelled),
            ..._recordsForSubject(subjectB, date, AttendanceStatus.preparationLeave),
          ],
        );
        expect(info.state, DayState.classesMarked, reason: 'date $date');
        expect(info.markedClasses, 2);
      }
    });

    test('a locked subject plus an excluded subject is Mixed', () {
      // Effective from Aug 24 so both Aug 3 and Aug 17 are before the baseline.
      final lockedSubject = subjectA.copyWithManualAttendanceOverride(
        effectiveFrom: DateTime(2026, 8, 24),
        classesHeld: 5,
        classesAttended: 4,
      );
      for (final date in [pastMonday, futureMonday]) {
        final info = _dayState(
          date: date,
          subjects: [lockedSubject, subjectB],
          records: _recordsForSubject(subjectB, date, AttendanceStatus.preparationLeave),
        );
        expect(info.state, DayState.classesMarked, reason: 'date $date');
        expect(info.classesCount, 2);
        expect(info.markedClasses, 2);
      }
    });
  });

  group('Injected now controls past/future day states', () {
    final subject = _subject();

    test('uses the injected now instead of the wall clock', () {
      // Real time is far past Aug 2026, but with now = Aug 10 the 17th is future.
      final future = _dayState(date: futureMonday, subjects: [subject]);
      expect(future.state, DayState.futureClasses);

      // Today is treated as a past/held day for attendance marking.
      final today = _dayState(date: todayMonday, subjects: [subject]);
      expect(today.state, DayState.classesNotMarked);

      final past = _dayState(date: pastMonday, subjects: [subject]);
      expect(past.state, DayState.classesNotMarked);
    });

    test('fixed Present/Absent on a future date is honoured, and moving now past it flips to past', () {
      final attendedRecords = _recordsForSubject(subject, futureMonday, AttendanceStatus.attended);
      final absentRecords = _recordsForSubject(subject, futureMonday, AttendanceStatus.absent);

      final futurePresent = _dayState(
        date: futureMonday,
        subjects: [subject],
        records: attendedRecords,
      );
      expect(futurePresent.state, DayState.attendedFullDay);

      final futureAbsent = _dayState(
        date: futureMonday,
        subjects: [subject],
        records: absentRecords,
      );
      expect(futureAbsent.state, DayState.bunkedFullDay);

      // With now after the date the same records are read as past records.
      final laterNow = DateTime(2026, 8, 18, 12, 0);
      final pastPresent = _dayState(
        date: futureMonday,
        subjects: [subject],
        records: attendedRecords,
        now: laterNow,
      );
      expect(pastPresent.state, DayState.attendedFullDay);

      final pastAbsent = _dayState(
        date: futureMonday,
        subjects: [subject],
        records: absentRecords,
        now: laterNow,
      );
      expect(pastAbsent.state, DayState.bunkedFullDay);

      final unmarkedAfter = _dayState(
        date: futureMonday,
        subjects: [subject],
        now: laterNow,
      );
      expect(unmarkedAfter.state, DayState.classesNotMarked);
    });
  });

  group('indexedRecords and new statuses', () {
    final twoSlotSubject = _subject(schedule: [
      _slot(DayOfWeek.monday, 9),
      _slot(DayOfWeek.monday, 11),
    ]);

    test('indexed records with Preparation Leave drive the day state', () {
      final indexed = <DateTime, List<Attendance>>{
        pastMonday: _recordsForSubject(
            twoSlotSubject, pastMonday, AttendanceStatus.preparationLeave),
      };
      final info = _dayState(
        date: pastMonday,
        subjects: [twoSlotSubject],
        indexedRecords: indexed,
      );
      expect(info.state, DayState.preparationLeave);
      expect(info.classesCount, 2);
      expect(info.markedClasses, 2);
    });

    test('indexedRecords take precedence over the flat attendanceRecords list', () {
      final indexed = <DateTime, List<Attendance>>{
        pastMonday: _recordsForSubject(
            twoSlotSubject, pastMonday, AttendanceStatus.midSemesterExam),
      };
      final info = _dayState(
        date: pastMonday,
        subjects: [twoSlotSubject],
        indexedRecords: indexed,
        // Stale flat list says Present, but the indexed records must win.
        records: _recordsForSubject(twoSlotSubject, pastMonday, AttendanceStatus.attended),
      );
      expect(info.state, DayState.midSemesterExam);
      expect(info.markedClasses, 2);
    });

    test('indexed records on a future date use the future branch', () {
      final indexed = <DateTime, List<Attendance>>{
        futureMonday: _recordsForSubject(
            twoSlotSubject, futureMonday, AttendanceStatus.endSemesterExam),
      };
      final info = _dayState(
        date: futureMonday,
        subjects: [twoSlotSubject],
        indexedRecords: indexed,
      );
      expect(info.state, DayState.endSemesterExam);
      expect(info.classesCount, 2);
      expect(info.markedClasses, 2);
    });
  });

  group('Planned leaves remain absences', () {
    final subject = _subject();
    PlannedLeave leaveFor(DateTime date) => PlannedLeave(
          id: 'leave-${date.day}',
          name: 'Sick Leave',
          startDate: DateTime(date.year, date.month, date.day, 0, 0),
          endDate: DateTime(date.year, date.month, date.day, 23, 59),
          affectedSubjectIds: const [],
        );

    test('an unmarked day covered by a planned leave is Planned Leave, not unmarked', () {
      for (final date in [pastMonday, futureMonday]) {
        final info = _dayState(
          date: date,
          subjects: [subject],
          plannedLeaves: [leaveFor(date)],
        );
        expect(info.state, DayState.plannedLeave, reason: 'date $date');
        expect(info.classesCount, 1);
        expect(info.markedClasses, 1);
        expect(info.attendanceRecordsToday.single.status, AttendanceStatus.absent);
      }
    });

    test('an explicit Preparation Leave is not overwritten by a planned leave', () {
      final info = _dayState(
        date: pastMonday,
        subjects: [subject],
        records: _recordsForSubject(subject, pastMonday, AttendanceStatus.preparationLeave),
        plannedLeaves: [leaveFor(pastMonday)],
      );
      expect(info.state, DayState.preparationLeave);
      expect(info.markedClasses, 1);
      expect(info.attendanceRecordsToday.single.status, AttendanceStatus.preparationLeave);
    });
  });
}