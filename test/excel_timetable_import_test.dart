import 'dart:convert';
import 'dart:io';

import 'package:attendmate/features/subject/subject_model.dart';
import 'package:attendmate/utils/excel_timetable_parser.dart';
import 'package:attendmate/utils/timetable_import_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tests for the `.xlsx` timetable importer.
///
/// The fixture is a real departmental timetable workbook
/// (`SY B (Batch S2), 2026-27 Sem II`). Expected values were derived
/// independently by parsing the same workbook's OOXML parts with a separate
/// implementation, then recorded in `test/fixtures/expected_parse.json`.
void main() {
  late List<int> fixtureBytes;

  setUpAll(() {
    fixtureBytes =
        File('test/fixtures/sy_b_sem2_timetable.xlsx').readAsBytesSync();
  });

  ParsedResult parseFixture() {
    final pkg = ExcelTimetableParser.parseXlsxBytes(fixtureBytes, <Color>{});
    final slotsByAcronym = <String, int>{
      for (final subject in pkg.standardSubjects)
        (subject.acronym ?? subject.name): subject.schedule.length,
    };
    return ParsedResult(pkg, slotsByAcronym);
  }

  group('ExcelTimetableParser — fixture parsing', () {
    test('parses the real fixture into 10 subjects and 30 slots', () {
      final result = parseFixture();

      expect(result.pkg.standardSubjects, hasLength(10));
      expect(
        result.pkg.standardSubjects
            .fold<int>(0, (sum, s) => sum + s.schedule.length),
        equals(30),
      );
    });

    test('per-subject slot counts match the workbook', () {
      final result = parseFixture();

      expect(result.slotsByAcronym, equals(const {
        'DBMS': 3,
        'DBMS Lab': 1,
        'Japanese': 1,
        'MDM': 4,
        'ML': 4,
        'ML Lab': 3,
        'NLP': 4,
        'OOP': 4,
        'OS': 3,
        'SE': 3,
      }));
    });

    test('labs import as separate subjects', () {
      final acronyms = parseFixture()
          .pkg
          .standardSubjects
          .map((s) => s.acronym)
          .toSet();

      expect(acronyms, contains('ML Lab'));
      expect(acronyms, contains('ML'));
      expect(acronyms, contains('DBMS Lab'));
      expect(acronyms, contains('DBMS'));

      // The lab must not be folded into its parent lecture subject.
      final ml = parseFixture()
          .pkg
          .standardSubjects
          .firstWhere((s) => s.acronym == 'ML');
      expect(ml.schedule, hasLength(4));
    });

    test('expands subject codes using the Key sheet', () {
      final byAcronym = {
        for (final s in parseFixture().pkg.standardSubjects) s.acronym!: s.name,
      };

      expect(byAcronym['ML'], equals('Machine Learning'));
      expect(byAcronym['DBMS'], equals('Database Management Systems'));
      expect(
        byAcronym['SE'],
        equals('Software Engineering and Project Management'),
      );
      expect(byAcronym['ML Lab'], equals('Machine Learning Lab'));
    });

    test('falls back to the code when the Key sheet has no entry', () {
      final japanese = parseFixture()
          .pkg
          .standardSubjects
          .firstWhere((s) => s.acronym == 'Japanese');

      // "Japanese" appears in the timetable but not in the Key sheet.
      expect(japanese.name, equals('Japanese'));
    });

    test('skips break rows (LUNCH BREAK / RECESS)', () {
      final subjects = parseFixture().pkg.standardSubjects;

      for (final subject in subjects) {
        expect(subject.acronym?.toUpperCase(), isNot(contains('LUNCH')));
        expect(subject.name.toUpperCase(), isNot(contains('LUNCH BREAK')));
        expect(subject.acronym?.toUpperCase(), isNot(equals('RECESS')));
        expect(subject.name.toUpperCase(), isNot(equals('RECESS')));
      }

      // 10 subjects exactly: a leaked break row would add an 11th.
      expect(subjects, hasLength(10));
    });
  });

  group('ExcelTimetableParser — time handling', () {
    test('applies the 12-hour (hour <= 7 means PM) heuristic', () {
      final subjects = parseFixture().pkg.standardSubjects;

      // The "1:45 – 2:45" row must become 13:45–14:45.
      final hasAfternoonSlot = subjects.any(
        (s) => s.schedule.any(
          (slot) => slot.startTime.hour == 13 && slot.startTime.minute == 45,
        ),
      );
      expect(hasAfternoonSlot, isTrue,
          reason: 'expected a 13:45 slot from the "1:45 – 2:45" row');

      // And nothing should land in the small hours.
      final hasEarlyMorning = subjects.any(
        (s) => s.schedule.any((slot) => slot.startTime.hour < 8),
      );
      expect(hasEarlyMorning, isFalse);
    });

    test('parses en-dash separated time ranges', () {
      final japanese = parseFixture()
          .pkg
          .standardSubjects
          .firstWhere((s) => s.acronym == 'Japanese');

      final slot = japanese.schedule.single;
      expect(slot.day, equals(DayOfWeek.friday));
      expect(slot.startTime.hour, equals(12));
      expect(slot.startTime.minute, equals(45));
      expect(slot.endTime.hour, equals(13));
      expect(slot.endTime.minute, equals(45));
    });

    test('ends the day at 17:00 (no midnight wrap)', () {
      final allSlots = parseFixture()
          .pkg
          .standardSubjects
          .expand((s) => s.schedule);

      for (final slot in allSlots) {
        expect(slot.endTime.hour, lessThanOrEqualTo(17));
        expect(slot.endTime.hour, greaterThanOrEqualTo(10));
        // start must precede end
        final start = slot.startTime.hour * 60 + slot.startTime.minute;
        final end = slot.endTime.hour * 60 + slot.endTime.minute;
        expect(end, greaterThan(start));
      }
    });
  });

  group('ExcelTimetableParser — cell shapes', () {
    test('single-line cell yields a slot with no room and does not crash', () {
      final japanese = parseFixture()
          .pkg
          .standardSubjects
          .firstWhere((s) => s.acronym == 'Japanese');

      expect(japanese.schedule.single.room, isNull);
    });

    test('two-line cells extract the room from the second line', () {
      final nlp = parseFixture()
          .pkg
          .standardSubjects
          .firstWhere((s) => s.acronym == 'NLP');

      // "NLP\nDr.SMM · CR 57" -> room "CR 57"
      expect(nlp.schedule.every((slot) => slot.room == 'CR 57'), isTrue);
    });

    test('assigns a distinct color to each subject', () {
      final colors = parseFixture()
          .pkg
          .standardSubjects
          .map((s) => s.color.toARGB32())
          .toList();

      expect(colors.toSet(), hasLength(colors.length),
          reason: 'colors must be unique across imported subjects');
    });

    test('returns subjects sorted by acronym', () {
      final acronyms = parseFixture()
          .pkg
          .standardSubjects
          .map((s) => s.acronym ?? s.name)
          .toList();

      final sorted = [...acronyms]
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      expect(acronyms, equals(sorted));
    });
  });

  group('ExcelTimetableParser — error handling', () {
    test('throws on empty input', () {
      expect(
        () => ExcelTimetableParser.parseXlsxBytes(<int>[], <Color>{}),
        throwsA(isA<FormatException>()),
      );
    });

    test('throws on non-zip bytes rather than returning empty', () {
      final junk = utf8.encode('this is definitely not a workbook');

      expect(
        () => ExcelTimetableParser.parseXlsxBytes(junk, <Color>{}),
        throwsA(isA<FormatException>()),
      );
    });

    test('throws on a zip without the expected workbook parts', () {
      // A valid zip that is not an .xlsx: exercise the missing-workbook branch.
      // Minimal single-entry zip built from the raw bytes of a text file.
      final notAWorkbook = const <int>[
        0x50, 0x4b, 0x05, 0x06, // end-of-central-directory signature
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00,
      ];

      expect(
        () => ExcelTimetableParser.parseXlsxBytes(notAWorkbook, <Color>{}),
        throwsA(isA<FormatException>()),
      );
    });
  });
}

/// Convenience holder for a parsed package plus derived per-subject counts.
class ParsedResult {
  final ParsedTimetableImportPackage pkg;
  final Map<String, int> slotsByAcronym;

  const ParsedResult(this.pkg, this.slotsByAcronym);
}
