import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendmate/features/attendance/attendance_model.dart';
import 'package:attendmate/features/attendance/attendance_status_style.dart';
import 'package:attendmate/features/subject/subject_model.dart';
import 'package:attendmate/utils/attendance_import_utils.dart';

void main() {
  group('AttendanceStatus enum compatibility', () {
    test('existing indices 0-3 are unchanged and new statuses are appended', () {
      expect(AttendanceStatus.values.length, 9);

      expect(AttendanceStatus.attended.index, 0);
      expect(AttendanceStatus.absent.index, 1);
      expect(AttendanceStatus.cancelled.index, 2);
      expect(AttendanceStatus.plannedAbsent.index, 3);

      expect(AttendanceStatus.values.sublist(4), [
        AttendanceStatus.preparationLeave,
        AttendanceStatus.sunday,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
      ]);
      expect(AttendanceStatus.preparationLeave.index, 4);
      expect(AttendanceStatus.sunday.index, 5);
      expect(AttendanceStatus.midSemesterExam.index, 6);
      expect(AttendanceStatus.endSemesterExam.index, 7);
      expect(AttendanceStatus.labPoeExam.index, 8);

      // Every index is unique and matches its position.
      for (final status in AttendanceStatus.values) {
        expect(status.index, AttendanceStatus.values.indexOf(status));
      }
    });
  });

  group('Attendance JSON compatibility', () {
    test('every old and new status roundtrips through toJson/fromJson', () {
      for (final status in AttendanceStatus.values) {
        final original = Attendance(
          subjectId: 'dbms',
          date: DateTime(2026, 8, 10),
          status: status,
          slotKey: '0-10:00-11:00',
        );
        final json = original.toJson();

        expect(json['status'], status.index);
        expect(json['subjectId'], 'dbms');

        final restored = Attendance.fromJson(json);
        expect(restored.subjectId, 'dbms');
        expect(restored.date, DateTime(2026, 8, 10));
        expect(restored.status, status);
        expect(restored.slotKey, '0-10:00-11:00');
      }
    });

    test('legacy JSON records with status indices 0-3 keep their meaning', () {
      const expected = <int, AttendanceStatus>{
        0: AttendanceStatus.attended,
        1: AttendanceStatus.absent,
        2: AttendanceStatus.cancelled,
        3: AttendanceStatus.plannedAbsent,
      };
      expected.forEach((index, status) {
        final restored = Attendance.fromJson({
          'subjectId': 'dbms',
          'date': '2026-08-10T00:00:00.000',
          'status': index,
        });
        expect(restored.status, status, reason: 'legacy status index $index');
        expect(restored.slotKey, isNull);
      });
    });

    test('new statuses decode from their persisted indices 4-8', () {
      const expected = <int, AttendanceStatus>{
        4: AttendanceStatus.preparationLeave,
        5: AttendanceStatus.sunday,
        6: AttendanceStatus.midSemesterExam,
        7: AttendanceStatus.endSemesterExam,
        8: AttendanceStatus.labPoeExam,
      };
      expected.forEach((index, status) {
        final restored = Attendance.fromJson({
          'subjectId': 'dbms',
          'date': '2026-08-10',
          'status': index,
          'slotKey': 'slot-$index',
        });
        expect(restored.status, status, reason: 'new status index $index');
        expect(restored.slotKey, 'slot-$index');
      });
    });

    test('string-encoded status indices and missing slotKey are tolerated', () {
      final restored = Attendance.fromJson({
        'subjectId': 'dbms',
        'date': '2026-08-10',
        'status': '1',
      });
      expect(restored.status, AttendanceStatus.absent);
      expect(restored.slotKey, isNull);

      final newStatus = Attendance.fromJson({
        'subjectId': 'dbms',
        'date': '2026-08-10',
        'status': '6',
      });
      expect(newStatus.status, AttendanceStatus.midSemesterExam);
    });

    test('unknown or out-of-range status falls back to absent', () {
      for (final raw in <dynamic>[99, -1, 'not-a-status', null]) {
        final restored = Attendance.fromJson({
          'subjectId': 'dbms',
          'date': '2026-08-10',
          'status': raw,
        });
        expect(restored.status, AttendanceStatus.absent, reason: 'raw status: $raw');
      }
    });

    test('Subject JSON roundtrip preserves the new statuses in embedded records', () {
      final subject = Subject(
        id: 'dbms',
        name: 'DBMS',
        acronym: 'DBMS',
        color: Colors.indigo,
        schedule: const [],
        attendanceRecords: [
          Attendance(subjectId: 'dbms', date: DateTime(2026, 8, 10), status: AttendanceStatus.preparationLeave),
          Attendance(subjectId: 'dbms', date: DateTime(2026, 8, 11), status: AttendanceStatus.labPoeExam),
          Attendance(subjectId: 'dbms', date: DateTime(2026, 8, 12), status: AttendanceStatus.sunday),
        ],
      );

      final restored = Subject.fromJson(subject.toJson());
      expect(restored.attendanceRecords.map((r) => r.status).toList(), [
        AttendanceStatus.preparationLeave,
        AttendanceStatus.labPoeExam,
        AttendanceStatus.sunday,
      ]);
    });
  });

  group('AttendanceStatusStyles', () {
    test('labels, short labels, colors, icons, excluded and selectable flags for all values', () {
      final expected = <
          AttendanceStatus,
          ({
            String label,
            String shortLabel,
            Color color,
            IconData icon,
            bool excluded,
            bool selectable,
          })>{
        AttendanceStatus.attended: (
          label: 'Present',
          shortLabel: 'Present',
          color: const Color(0xFF4CAF50),
          icon: Icons.check_circle_rounded,
          excluded: false,
          selectable: true,
        ),
        AttendanceStatus.absent: (
          label: 'Absent',
          shortLabel: 'Absent',
          color: const Color(0xFFEF5350),
          icon: Icons.cancel_rounded,
          excluded: false,
          selectable: true,
        ),
        AttendanceStatus.cancelled: (
          label: 'Holiday',
          shortLabel: 'Holiday',
          color: const Color(0xFFAB47BC),
          icon: Icons.celebration_rounded,
          excluded: true,
          selectable: true,
        ),
        AttendanceStatus.plannedAbsent: (
          label: 'Planned Absent',
          shortLabel: 'Planned Absent',
          color: const Color(0xFFE57373),
          icon: Icons.event_busy_rounded,
          excluded: false,
          selectable: false,
        ),
        AttendanceStatus.preparationLeave: (
          label: 'Preparation Leave',
          shortLabel: 'Prep Leave',
          color: const Color(0xFFFB8C00),
          icon: Icons.event_note_rounded,
          excluded: true,
          selectable: true,
        ),
        AttendanceStatus.sunday: (
          label: 'Sunday',
          shortLabel: 'Sunday',
          color: const Color(0xFF78909C),
          icon: Icons.weekend_rounded,
          excluded: true,
          selectable: false,
        ),
        AttendanceStatus.midSemesterExam: (
          label: 'Mid-Semester Exam',
          shortLabel: 'Mid-Sem',
          color: const Color(0xFF3F51B5),
          icon: Icons.assignment_rounded,
          excluded: true,
          selectable: true,
        ),
        AttendanceStatus.endSemesterExam: (
          label: 'End-Semester Exam',
          shortLabel: 'End-Sem',
          color: const Color(0xFFD81B60),
          icon: Icons.school_rounded,
          excluded: true,
          selectable: true,
        ),
        AttendanceStatus.labPoeExam: (
          label: 'Lab PoE Exam',
          shortLabel: 'Lab PoE',
          color: const Color(0xFF00897B),
          icon: Icons.science_rounded,
          excluded: true,
          selectable: true,
        ),
      };

      expect(expected.keys.toSet(), AttendanceStatus.values.toSet(),
          reason: 'every AttendanceStatus value needs expected style metadata');

      for (final entry in expected.entries) {
        final status = entry.key;
        final exp = entry.value;
        final style = AttendanceStatusStyles.of(status);

        expect(style.label, exp.label, reason: '${status.name}.label');
        expect(style.shortLabel, exp.shortLabel, reason: '${status.name}.shortLabel');
        expect(style.color, exp.color, reason: '${status.name}.color');
        expect(style.icon, exp.icon, reason: '${status.name}.icon');
        expect(style.excludedFromAttendance, exp.excluded, reason: '${status.name}.excluded');
        expect(style.selectable, exp.selectable, reason: '${status.name}.selectable');

        // Extension getters must agree with the style object.
        expect(status.label, exp.label);
        expect(status.shortLabel, exp.shortLabel);
        expect(status.color, exp.color);
        expect(status.icon, exp.icon);
        expect(status.isExcludedFromAttendance, exp.excluded);
        expect(status.isCountingStatus, !exp.excluded);
        expect(status.isUserSelectable, exp.selectable);
      }
    });

    test('new statuses are excluded from attendance; only attended counts as present', () {
      const excluded = [
        AttendanceStatus.cancelled,
        AttendanceStatus.preparationLeave,
        AttendanceStatus.sunday,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
      ];
      for (final status in AttendanceStatus.values) {
        expect(status.isExcludedFromAttendance, excluded.contains(status), reason: status.name);
        expect(status.isCountingStatus, !excluded.contains(status), reason: status.name);
        expect(status.isPresent, status == AttendanceStatus.attended, reason: status.name);
        expect(
          status.isAbsent,
          status == AttendanceStatus.absent || status == AttendanceStatus.plannedAbsent,
          reason: status.name,
        );
      }

      // New official leave/exam statuses must never be treated as absent.
      for (final status in [
        AttendanceStatus.preparationLeave,
        AttendanceStatus.sunday,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
      ]) {
        expect(status.isAbsent, isFalse, reason: '${status.name} must not be absent');
      }
    });

    test('colors are distinct across all statuses', () {
      final colors = AttendanceStatus.values.map((s) => AttendanceStatusStyles.of(s).color).toList();
      expect(colors.toSet().length, colors.length);
    });

    test('selectable, range and legend lists are consistent', () {
      expect(AttendanceStatusStyles.selectableStatuses, [
        AttendanceStatus.attended,
        AttendanceStatus.absent,
        AttendanceStatus.cancelled,
        AttendanceStatus.preparationLeave,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
      ]);
      expect(AttendanceStatusStyles.selectableStatuses, isNot(contains(AttendanceStatus.plannedAbsent)));
      expect(AttendanceStatusStyles.selectableStatuses, isNot(contains(AttendanceStatus.sunday)));
      for (final status in AttendanceStatusStyles.selectableStatuses) {
        expect(status.isUserSelectable, isTrue, reason: status.name);
      }

      expect(AttendanceStatusStyles.rangeStatuses, [
        AttendanceStatus.cancelled,
        AttendanceStatus.preparationLeave,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
      ]);
      for (final status in AttendanceStatusStyles.rangeStatuses) {
        expect(status.isExcludedFromAttendance, isTrue,
            reason: 'range status ${status.name} should be excluded from H/A/R');
      }

      expect(AttendanceStatusStyles.legendStatuses, [
        AttendanceStatus.attended,
        AttendanceStatus.absent,
        AttendanceStatus.cancelled,
        AttendanceStatus.preparationLeave,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
        AttendanceStatus.sunday,
      ]);
      expect(AttendanceStatusStyles.legendStatuses.toSet().length, AttendanceStatusStyles.legendStatuses.length);
      expect(AttendanceStatusStyles.legendStatuses, isNot(contains(AttendanceStatus.plannedAbsent)));
    });
  });

  group('AttendanceImportUtils.parseStatus', () {
    test('recognizes Preparation Leave and its aliases', () {
      for (final raw in ['Preparation Leave', 'preparation leave', 'Prep Leave', 'preparation', 'PL', '  Preparation Leave  ']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.preparationLeave, reason: raw);
      }
    });

    test('recognizes Mid-Semester Exam and its aliases', () {
      for (final raw in ['Mid-Semester Exam', 'mid semester exam', 'Mid-Sem', 'midsem', 'mid sem', '  MID-SEMESTER EXAM ']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.midSemesterExam, reason: raw);
      }
    });

    test('recognizes End-Semester Exam and its aliases', () {
      for (final raw in ['End-Semester Exam', 'end semester exam', 'End-Sem', 'endsem', 'end sem']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.endSemesterExam, reason: raw);
      }
    });

    test('recognizes Lab PoE Exam and its aliases', () {
      for (final raw in ['Lab PoE Exam', 'lab poe', 'PoE', '  LAB POE EXAM ']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.labPoeExam, reason: raw);
      }
    });

    test('recognizes Sunday and Holiday', () {
      for (final raw in ['Sunday', 'sunday', 'SUN', '  Sunday ']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.sunday, reason: raw);
      }
      for (final raw in ['Holiday', 'holiday', 'H', 'h', 'Cancelled', 'canceled', 'C']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.cancelled, reason: raw);
      }
    });

    test('existing Present/Absent/Planned Absent mappings are unchanged', () {
      for (final raw in ['Present', 'present', 'Attended', 'P', 'p', '1', 'yes']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.attended, reason: raw);
      }
      for (final raw in ['Absent', 'absent', 'Bunk', 'bunked', 'A', 'a', '0', 'no']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.absent, reason: raw);
      }
      for (final raw in ['Planned Absent', 'planned absent']) {
        expect(AttendanceImportUtils.parseStatus(raw), AttendanceStatus.plannedAbsent, reason: raw);
      }
    });

    test('returns null for empty or unrecognized statuses', () {
      for (final raw in ['', '   ', 'banana', 'X', 'working day']) {
        expect(AttendanceImportUtils.parseStatus(raw), isNull, reason: '"$raw"');
      }
    });
  });

  group('Attendance import integration with new statuses', () {
    final subjects = [
      Subject(
        id: 'sub-dbms',
        name: 'DBMS',
        acronym: 'DBMS',
        color: Colors.indigo,
        schedule: const [],
      ),
    ];

    test('CSV import keeps new statuses and excludes them from computed baselines', () {
      const csv = '''date,subject,status
2026-08-10,DBMS,Present
2026-08-11,DBMS,Preparation Leave
2026-08-12,DBMS,Mid-Semester Exam
2026-08-13,DBMS,End-Semester Exam
2026-08-14,DBMS,Lab PoE Exam
2026-08-15,DBMS,Sunday
2026-08-16,DBMS,Holiday
2026-08-17,DBMS,Absent''';

      final result = AttendanceImportUtils.parseCsv(csv, subjects);

      expect(result.errors, isEmpty);
      expect(result.matchedCount, 8);
      expect(result.items.map((item) => item.status).toList(), [
        AttendanceStatus.attended,
        AttendanceStatus.preparationLeave,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
        AttendanceStatus.sunday,
        AttendanceStatus.cancelled,
        AttendanceStatus.absent,
      ]);
      // Only attended/absent counts as held; excluded statuses are not absences.
      expect(result.attendedCount, 1);
      expect(result.absentCount, 1);
      expect(result.cancelledCount, 1);

      final baseline = result.computeBaselinesPerSubject()['sub-dbms']!;
      expect(baseline.classesHeld, 2);
      expect(baseline.classesAttended, 1);
    });

    test('JSON import recognizes the new status labels', () {
      const json = '''[
        {"date": "2026-08-10", "subject": "DBMS", "status": "Preparation Leave"},
        {"date": "2026-08-11", "subject": "DBMS", "status": "Mid-Semester Exam"},
        {"date": "2026-08-12", "subject": "DBMS", "status": "End-Semester Exam"},
        {"date": "2026-08-13", "subject": "DBMS", "status": "Lab PoE Exam"},
        {"date": "2026-08-14", "subject": "DBMS", "status": "Sunday"}
      ]''';

      final result = AttendanceImportUtils.parseJson(json, subjects);
      expect(result.errors, isEmpty);
      expect(result.matchedCount, 5);
      expect(result.items.map((item) => item.status).toList(), [
        AttendanceStatus.preparationLeave,
        AttendanceStatus.midSemesterExam,
        AttendanceStatus.endSemesterExam,
        AttendanceStatus.labPoeExam,
        AttendanceStatus.sunday,
      ]);
    });
  });
}