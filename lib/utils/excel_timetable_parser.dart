import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import '../features/subject/subject_model.dart';
import 'timetable_import_utils.dart';

/// Parses university `.xlsx` timetables (the "class timetable" workbooks issued
/// by departments) into the same [ParsedTimetableImportPackage] produced by
/// [TimetableImportUtils], so the existing preview/apply flow is reused as-is.
///
/// Expected workbook layout (see `EXCEL_IMPORT_SPEC.md`):
///  * Sheet `Timetable` - row 3 is the header (`Time`, `Monday`..`Saturday`),
///    rows below hold one lesson per weekday column, with column A holding the
///    time range for that row. Break rows (LUNCH BREAK / RECESS) span all
///    weekday columns and are skipped.
///  * Sheet `Key` - two code→name tables, the first headed `Subject` (row 1)
///    and the second headed `Teacher`.
///
/// The `Attendance` sheet is intentionally ignored: the app derives all
/// attendance figures itself, so importing pre-computed numbers would disagree
/// with its own calculations.
class ExcelTimetableParser {
  /// Dash-like characters seen in these workbooks (Excel autocorrect commonly
  /// turns a typed hyphen into an en dash).
  static const List<String> _dashVariants = [
    '\u2012', // figure dash
    '\u2013', // en dash
    '\u2014', // em dash
    '\u2015', // horizontal bar
    '\u2212', // minus sign
  ];

  /// Separators between the teacher and the room on a lesson's second line.
  /// The departmental workbooks use a middle dot (`Dr.SMM · CR 57`), while
  /// hand-edited sheets tend to use a dash.
  static const List<String> _teacherRoomSeparators = [
    '\u00b7', // middle dot
    '\u2022', // bullet
    '\u2027', // hyphenation point
    '\u30fb', // katakana middle dot
    '\u2219', // bullet operator
  ];

  static const Set<String> _breakLabels = {
    'LUNCH BREAK',
    'RECESS',
    'BREAK',
    'LUNCH',
  };

  static const List<DayOfWeek> _weekdayOrder = [
    DayOfWeek.monday,
    DayOfWeek.tuesday,
    DayOfWeek.wednesday,
    DayOfWeek.thursday,
    DayOfWeek.friday,
    DayOfWeek.saturday,
    DayOfWeek.sunday,
  ];

  /// Parses [bytes] (raw `.xlsx` file contents) and returns the import package.
  ///
  /// [usedColors] should contain the colours already in use so auto-assigned
  /// subject colours stay distinct.
  ///
  /// Throws [FormatException] when the bytes are not a readable workbook or the
  /// expected sheets/columns are missing.
  static ParsedTimetableImportPackage parseXlsxBytes(
    List<int> bytes,
    Set<Color> usedColors,
  ) {
    final archive = _openArchive(bytes);
    final sharedStrings = _readSharedStrings(archive);
    final sheets = _readSheetNames(archive);

    final timetableSheet = sheets['timetable'];
    final keySheet = sheets['key'];
    if (timetableSheet == null) {
      throw const FormatException(
        'This workbook has no "Timetable" sheet. Expected a class timetable '
        'with a Timetable sheet.',
      );
    }

    final keyMaps = keySheet == null
        ? const _KeyMaps.empty()
        : _readKeySheet(archive, keySheet, sharedStrings);

    final lessons = _readLessons(
      archive,
      timetableSheet,
      sharedStrings,
    );
    if (lessons.isEmpty) {
      throw const FormatException(
        'No classes were found in the "Timetable" sheet. Check that the sheet '
        'contains a weekday header row and time ranges in the first column.',
      );
    }

    return _buildPackage(lessons, keyMaps, usedColors);
  }

  // ---------------------------------------------------------------------------
  // Archive / OOXML plumbing
  // ---------------------------------------------------------------------------

  static Archive _openArchive(List<int> bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('The selected file is empty.');
    }
    try {
      return ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (_) {
      throw const FormatException(
        'That file is not a readable .xlsx workbook. Save it as .xlsx '
        '(Excel Workbook) and try again.',
      );
    }
  }

  static String? _readEntryText(Archive archive, String path) {
    final entry = archive.find(path);
    if (entry == null) return null;

    final content = entry.content;
    if (content is Uint8List) {
      return utf8.decode(content, allowMalformed: true);
    }
    if (content is List<int>) {
      return utf8.decode(Uint8List.fromList(content), allowMalformed: true);
    }

    return null;
  }

  /// Maps lower-cased sheet name → the archive path of its worksheet part.
  static Map<String, String> _readSheetNames(Archive archive) {
    final workbookXml = _readEntryText(archive, 'xl/workbook.xml');
    if (workbookXml == null) {
      throw const FormatException(
        'That file is missing the workbook definition and cannot be read as '
        '.xlsx.',
      );
    }

    final document = XmlDocument.parse(workbookXml);
    final result = <String, String>{};
    var index = 0;

    for (final sheet in document.descendantElements) {
      if (sheet.localName != 'sheet') continue;
      final name = sheet.getAttribute('name');
      if (name == null) continue;

      // Sheet order in workbook.xml follows the r:id → worksheet part mapping;
      // worksheets are numbered in the same order for files written by Excel.
      final relId = sheet.getAttribute('r:id') ??
          sheet.getAttribute('id', namespace: '*');
      final target = relId == null ? null : _resolveSheetTarget(archive, relId);
      final path = target ?? _fallbackSheetPath(archive, index);

      if (path != null) result[name.trim().toLowerCase()] = path;
      index++;
    }

    return result;
  }

  static String? _resolveSheetTarget(Archive archive, String relId) {
    final relsXml = _readEntryText(archive, 'xl/_rels/workbook.xml.rels');
    if (relsXml == null) return null;

    for (final rel in XmlDocument.parse(relsXml).descendantElements) {
      if (rel.localName != 'Relationship') continue;
      if (rel.getAttribute('Id') != relId) continue;

      final target = rel.getAttribute('Target');
      if (target == null || target.isEmpty) return null;

      // Targets may be absolute ("/xl/worksheets/sheet1.xml"), package-relative
      // ("worksheets/sheet1.xml") or already prefixed ("xl/worksheets/...").
      final normalized = target.replaceAll('\\', '/');
      if (normalized.startsWith('/')) return normalized.substring(1);
      if (normalized.startsWith('xl/')) return normalized;
      return 'xl/$normalized';
    }
    return null;
  }

  /// Sheet order fallback for workbooks whose rels are missing or unusual.
  static String? _fallbackSheetPath(Archive archive, int index) {
    final candidate = 'xl/worksheets/sheet${index + 1}.xml';
    return archive.find(candidate) != null ? candidate : null;
  }

  static List<String> _readSharedStrings(Archive archive) {
    final xml = _readEntryText(archive, 'xl/sharedStrings.xml');
    if (xml == null) return const [];

    final document = XmlDocument.parse(xml);
    final strings = <String>[];

    for (final si in document.descendantElements) {
      if (si.localName != 'si') continue;
      final buffer = StringBuffer();
      // Concatenate every <t> under this <si> so rich-text runs survive.
      for (final t in si.descendantElements) {
        if (t.localName == 't') buffer.write(t.innerText);
      }
      strings.add(buffer.toString());
    }

    return strings;
  }

  // ---------------------------------------------------------------------------
  // Sheet grid reading
  // ---------------------------------------------------------------------------

  /// Reads a worksheet part into a sparse `"B4" → text` map.
  static Map<String, String> _readSheetCells(
    Archive archive,
    String path,
    List<String> sharedStrings,
  ) {
    final xml = _readEntryText(archive, path);
    if (xml == null) {
      throw FormatException('Worksheet part "$path" is missing.');
    }

    final document = XmlDocument.parse(xml);
    final cells = <String, String>{};

    for (final cell in document.descendantElements) {
      if (cell.localName != 'c') continue;

      final ref = cell.getAttribute('r');
      if (ref == null) continue;

      final type = cell.getAttribute('t');
      final text = _readCellValue(cell, type, sharedStrings);
      if (text == null) continue;

      final trimmed = text.trim();
      if (trimmed.isEmpty) continue;

      cells[ref.toUpperCase()] = trimmed;
    }

    return cells;
  }

  static String? _readCellValue(
    XmlElement cell,
    String? type,
    List<String> sharedStrings,
  ) {
    // Shared string reference.
    if (type == 's') {
      final v = _firstChildText(cell, 'v');
      final index = v == null ? null : int.tryParse(v.trim());
      if (index == null || index < 0 || index >= sharedStrings.length) {
        return null;
      }
      return sharedStrings[index];
    }

    // Inline string (rich text runs). Cell text lives under <is>; some
    // producers emit the runs directly, so fall back to the whole cell.
    if (type == 'inlineStr') {
      final buffer = StringBuffer();
      var found = false;

      for (final is in cell.childElements) {
        if (is.localName != 'is') continue;
        for (final t in is.descendantElements) {
          if (t.localName != 't') continue;
          buffer.write(t.innerText);
          found = true;
        }
      }

      if (!found) {
        for (final t in cell.descendantElements) {
          if (t.localName != 't') continue;
          buffer.write(t.innerText);
          found = true;
        }
      }

      return found ? buffer.toString() : null;
    }

    // Plain value (numbers, dates, formula results).
    return _firstChildText(cell, 'v');
  }

  static String? _firstChildText(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.localName == localName) return child.innerText;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Key sheet
  // ---------------------------------------------------------------------------

  static _KeyMaps _readKeySheet(
    Archive archive,
    String path,
    List<String> sharedStrings,
  ) {
    final cells = _readSheetCells(archive, path, sharedStrings);
    final subjectNames = <String, String>{};
    final teacherNames = <String, String>{};

    // Either map is active at a time; a header cell switches the mode.
    Map<String, String>? current;

    for (var row = 1; row <= _maxRow(cells); row++) {
      final a = cells['A$row'];
      if (a == null) continue;
      final header = a.trim().toLowerCase();

      if (header == 'subject') {
        current = subjectNames;
        continue;
      }
      if (header == 'teacher') {
        current = teacherNames;
        continue;
      }

      if (current == null) continue;

      final b = cells['B$row'];
      if (b == null) continue;

      // Column A holds the code, column B the full name.
      if (header == 'full name' || header == 'code') continue;
      current[a.trim()] = b.trim();
    }

    return _KeyMaps(subjectNames: subjectNames, teacherNames: teacherNames);
  }

  static int _maxRow(Map<String, String> cells) {
    var max = 0;
    for (final ref in cells.keys) {
      final row = _rowOf(ref);
      if (row > max) max = row;
    }
    return max;
  }

  // ---------------------------------------------------------------------------
  // Timetable sheet
  // ---------------------------------------------------------------------------

  static List<_Lesson> _readLessons(
    Archive archive,
    String path,
    List<String> sharedStrings,
  ) {
    final cells = _readSheetCells(archive, path, sharedStrings);

    // Locate the header row: the row containing a "Time" cell and weekday names.
    final headerRow = _findHeaderRow(cells);
    if (headerRow == null) return const [];

    final dayByColumn = _readDayColumns(cells, headerRow);
    if (dayByColumn.isEmpty) return const [];

    final lessons = <_Lesson>[];
    final lastRow = _maxRow(cells);

    for (var row = headerRow + 1; row <= lastRow; row++) {
      final timeCell = cells['A$row'];
      if (timeCell == null) continue;

      final range = _parseTimeRange(timeCell);
      if (range == null) continue;

      for (final entry in dayByColumn.entries) {
        final value = cells['${entry.key}$row'];
        if (value == null) continue;
        if (_isBreak(value)) continue;

        final lesson = _parseLessonCell(value, entry.value, range);
        if (lesson != null) lessons.add(lesson);
      }
    }

    return lessons;
  }

  static int? _findHeaderRow(Map<String, String> cells) {
    for (var row = 1; row <= _maxRow(cells); row++) {
      final a = cells['A$row']?.trim().toLowerCase();
      if (a != 'time') continue;

      // Confirm at least one weekday column is present on this row.
      for (final column in ['B', 'C', 'D', 'E', 'F', 'G']) {
        if (_dayFromLabel(cells['$column$row']) != null) return row;
      }
    }
    return null;
  }

  static Map<String, DayOfWeek> _readDayColumns(
    Map<String, String> cells,
    int headerRow,
  ) {
    final columns = <String, DayOfWeek>{};

    for (final column in ['B', 'C', 'D', 'E', 'F', 'G', 'H']) {
      final label = cells['$column$headerRow'];
      final day = _dayFromLabel(label);
      if (day != null) columns[column] = day;
    }

    // Fall back to positional order (B..G = Mon..Sat) when labels are unusable.
    if (columns.isEmpty) {
      for (var i = 0; i < 6; i++) {
        columns[String.fromCharCode(66 + i)] = _weekdayOrder[i];
      }
    }

    return columns;
  }

  static DayOfWeek? _dayFromLabel(String? label) {
    if (label == null) return null;
    final normalized = label.trim().toLowerCase();

    for (final day in _weekdayOrder) {
      if (day.name.toLowerCase() == normalized) return day;
      // Tolerate abbreviations such as "Mon" / "Wed".
      if (normalized.length >= 3 &&
          day.name.toLowerCase().startsWith(normalized.substring(0, 3))) {
        return day;
      }
    }
    return null;
  }

  static bool _isBreak(String value) {
    final normalized = value.trim().toUpperCase();
    return _breakLabels.contains(normalized);
  }

  static _Lesson? _parseLessonCell(
    String raw,
    DayOfWeek day,
    _TimeRange range,
  ) {
    final lines = raw
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) return null;

    final code = lines.first;
    String? teacherCode;
    String? room;

    if (lines.length > 1) {
      // Second line is "TEACHER · ROOM" (or "TEACHER - ROOM"); tolerate a
      // missing separator by treating the whole line as the room.
      final parts = _splitTeacherRoom(lines[1]);

      if (parts.length >= 2) {
        teacherCode = parts.first;
        room = parts.last;
      } else if (parts.length == 1) {
        room = parts.first;
      }
    }

    return _Lesson(
      code: code,
      day: day,
      start: range.start,
      end: range.end,
      teacherCode: teacherCode,
      room: room,
    );
  }

  static String _normalizeDashes(String value) {
    var result = value;
    for (final dash in _dashVariants) {
      result = result.replaceAll(dash, '-');
    }
    return result;
  }

  /// Splits a lesson's second line into `[teacher, room]`.
  ///
  /// Accepts either a middle-dot style separator (`Dr.SMM · CR 57`) or a dash
  /// (`Dr.SMM - CR 57`). Returns a single element when no separator is present,
  /// which the caller treats as a room-only line.
  static List<String> _splitTeacherRoom(String value) {
    var normalized = _normalizeDashes(value);
    for (final separator in _teacherRoomSeparators) {
      normalized = normalized.replaceAll(separator, '-');
    }
    return normalized
        .split('-')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Time parsing
  // ---------------------------------------------------------------------------

  static _TimeRange? _parseTimeRange(String raw) {
    final normalized = _normalizeDashes(raw);
    final parts = normalized
        .split('-')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length < 2) return null;

    final start = _parseTimeOfDay(parts.first);
    final end = _parseTimeOfDay(parts.last);
    if (start == null || end == null) return null;

    return _TimeRange(start, end);
  }

  /// Parses `H:MM` / `HH:MM`.
  ///
  /// These departmental timetables use a 12-hour clock with **no AM/PM marker**,
  /// so hours 1–7 are read as afternoon (a 1:45 class means 13:45). Hours 8–12
  /// are left as-is. This matches how the sheets are read by hand; it is the one
  /// genuinely ambiguous assumption in the format.
  static TimeOfDay? _parseTimeOfDay(String raw) {
    final text = raw.trim();
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
    if (match == null) return null;

    final rawHour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (rawHour == null || minute == null) return null;
    if (minute < 0 || minute > 59) return null;

    var hour = rawHour;
    if (hour <= 7) hour += 12;
    if (hour < 0 || hour > 23) return null;

    return TimeOfDay(hour: hour, minute: minute);
  }

  // ---------------------------------------------------------------------------
  // Package assembly
  // ---------------------------------------------------------------------------

  static ParsedTimetableImportPackage _buildPackage(
    List<_Lesson> lessons,
    _KeyMaps keyMaps,
    Set<Color> usedColors,
  ) {
    // Group by code so each subject (including each lab) becomes its own entry.
    final grouped = <String, List<_Lesson>>{};
    for (final lesson in lessons) {
      grouped.putIfAbsent(lesson.code, () => <_Lesson>[]).add(lesson);
    }

    final colorsInUse = Set<Color>.from(usedColors);
    final subjects = <Subject>[];

    for (final entry in grouped.entries) {
      final code = entry.key;
      final fullName = keyMaps.subjectNames[code];
      final color = TimetableImportUtils.getRandomUnusedColor(colorsInUse);
      colorsInUse.add(color);

      final slots = entry.value
          .map(
            (lesson) => TimeSlot(
              day: lesson.day,
              startTime: lesson.start,
              endTime: lesson.end,
              room: lesson.room,
            ),
          )
          .toList();

      subjects.add(
        Subject(
          name: fullName ?? code,
          acronym: code,
          color: color,
          schedule: slots,
        ),
      );
    }

    // Stable, predictable ordering for previews and tests.
    subjects.sort((a, b) {
      final aCode = a.acronym ?? a.name;
      final bCode = b.acronym ?? b.name;
      return aCode.toLowerCase().compareTo(bCode.toLowerCase());
    });

    return ParsedTimetableImportPackage(
      standardSubjects: subjects,
      electiveSlots: const [],
      specialClasses: const [],
    );
  }

  static int _rowOf(String ref) {
    final digits = RegExp(r'\d+').firstMatch(ref)?.group(0);
    return digits == null ? 0 : (int.tryParse(digits) ?? 0);
  }
}

class _Lesson {
  final String code;
  final DayOfWeek day;
  final TimeOfDay start;
  final TimeOfDay end;
  final String? teacherCode;
  final String? room;

  const _Lesson({
    required this.code,
    required this.day,
    required this.start,
    required this.end,
    this.teacherCode,
    this.room,
  });
}

class _TimeRange {
  final TimeOfDay start;
  final TimeOfDay end;

  const _TimeRange(this.start, this.end);
}

class _KeyMaps {
  final Map<String, String> subjectNames;
  final Map<String, String> teacherNames;

  const _KeyMaps({
    required this.subjectNames,
    required this.teacherNames,
  });

  const _KeyMaps.empty()
      : subjectNames = const {},
        teacherNames = const {};
}
