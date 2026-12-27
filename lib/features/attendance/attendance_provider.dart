import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/backup_service.dart';
import '../../services/database_service.dart';
import '../../services/notification_service.dart';
import 'attendance_model.dart';
import 'attendance_status_style.dart';
import '../planner/planned_leave_model.dart';
import '../subject/subject_model.dart';

class AttendanceProvider with ChangeNotifier {
  List<Attendance> _attendanceRecords = [];
  final DatabaseService _databaseService = DatabaseService();
  bool _isLoading = true;

  List<Attendance> get attendanceRecords => _attendanceRecords;
  bool get isLoading => _isLoading;

  bool _shouldCancelPreClassReminder(AttendanceStatus status) {
    return status == AttendanceStatus.absent ||
        status == AttendanceStatus.plannedAbsent ||
        status.isExcludedFromAttendance;
  }

  Future<void> _cancelRemindersForRecords(List<Attendance> records) async {
    try {
      final notifService = NotificationService();
      for (final record in records) {
        await notifService.cancelEndOfClassReminder(
          subjectId: record.subjectId,
          date: record.date,
          slotKey: record.slotKey,
        );
        if (_shouldCancelPreClassReminder(record.status)) {
          await notifService.cancelPreClassReminder(
            subjectId: record.subjectId,
            date: record.date,
            slotKey: record.slotKey,
          );
        }
      }
    } catch (e) {
      // Silently fail - notification cancellation error
    }
  }

  AttendanceProvider() {
    _loadAttendance();
  }

  Future<void> _loadAttendance() async {
    try {
      _attendanceRecords = await _databaseService.loadAttendance();
    } catch (e) {
      // Silently fail - will use empty list as default
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
  
  /// Reload attendance from database (useful after clearing data or resuming from background)
  Future<void> reloadAttendance({bool showLoading = false}) async {
    if (showLoading) {
      _isLoading = true;
      notifyListeners();
    }
    await _loadAttendance();
  }

  Future<void> markAttendance(
    String subjectId,
    DateTime date,
    AttendanceStatus status, {
    String? slotKey,
  }) async {
    try {
      // Remove any existing record for this subject on this day to avoid duplicates
      _attendanceRecords.removeWhere(
        (record) =>
            record.subjectId == subjectId &&
            record.date == date &&
            (record.slotKey ?? '') == (slotKey ?? ''),
      );

      final newRecord = Attendance(
        subjectId: subjectId,
        date: date,
        status: status,
        slotKey: slotKey,
      );
      _attendanceRecords.add(newRecord);

      await _databaseService.saveSingleAttendance(newRecord);
      await BackupService().notifyDataChanged();

      await _cancelRemindersForRecords([newRecord]);

      notifyListeners();
    } catch (e) {
      rethrow;
    }
  }

  Future<void> markMultipleAttendance(List<Attendance> records) async {
    if (records.isEmpty) return;
    try {
      for (final record in records) {
        _attendanceRecords.removeWhere(
          (r) =>
              r.subjectId == record.subjectId &&
              r.date == record.date &&
              (r.slotKey ?? '') == (record.slotKey ?? ''),
        );
        _attendanceRecords.add(record);
      }
      await _databaseService.saveMultipleAttendanceIncremental(records);
      await BackupService().notifyDataChanged();

      await _cancelRemindersForRecords(records);

      notifyListeners();
    } catch (e) {
      rethrow;
    }
  }

  Attendance? getAttendanceForSubjectOnDate(
    String subjectId,
    DateTime date, {
    String? slotKey,
  }) {
    try {
      if (slotKey != null) {
        return _attendanceRecords.firstWhere(
          (record) =>
              record.subjectId == subjectId &&
              record.date == date &&
              (record.slotKey ?? '') == slotKey,
        );
      }

      return _attendanceRecords.firstWhere((record) {
        return record.subjectId == subjectId &&
            record.date == date &&
            ((record.slotKey ?? '').isEmpty);
      });
    } catch (e) {
      return null; // No record found
    }
  }

  bool isHoliday(DateTime date) {
    // A day is an excluded/holiday day when every record for that day is an
    // excluded status (Holiday, Sunday, Preparation Leave or an exam).
    final target = DateTime(date.year, date.month, date.day);
    final recordsForDay = _attendanceRecords.where((record) {
      return DateTime(record.date.year, record.date.month, record.date.day) == target;
    }).toList();
    if (recordsForDay.isEmpty) return false;
    return recordsForDay.every((record) => record.status.isExcludedFromAttendance);
  }

  Future<void> deleteRecordsForSubject(String subjectId) async {
    _attendanceRecords.removeWhere((record) => record.subjectId == subjectId);
    await _databaseService.deleteAttendanceForSubject(subjectId);
    notifyListeners();
  }

  /// Replace every attendance record for [subjectId] on dates in the inclusive
  /// range [startDate]..[endDate] with [records].
  ///
  /// Used by the date-range status action (Preparation Leave / exams / holiday).
  /// Records outside the range are never touched.
  Future<void> replaceAttendanceForSubjectRange({
    required String subjectId,
    required DateTime startDate,
    required DateTime endDate,
    required List<Attendance> records,
  }) async {
    final normalizedStart = DateTime(startDate.year, startDate.month, startDate.day);
    final normalizedEnd = DateTime(endDate.year, endDate.month, endDate.day);
    _attendanceRecords.removeWhere((record) {
      if (record.subjectId != subjectId) return false;
      final recordDate = DateTime(record.date.year, record.date.month, record.date.day);
      return !recordDate.isBefore(normalizedStart) && !recordDate.isAfter(normalizedEnd);
    });

    for (final record in records) {
      _attendanceRecords.add(record);
    }

    await _databaseService.deleteAttendanceForSubjectInRange(
      subjectId,
      normalizedStart,
      normalizedEnd,
    );
    if (records.isNotEmpty) {
      await _databaseService.saveMultipleAttendanceIncremental(records);
      await BackupService().notifyDataChanged();
    }
    await _cancelRemindersForRecords(records);
    notifyListeners();
  }

  /// Delete attendance records for a specific subject on or after a given date
  Future<void> deleteRecordsForSubjectFromDate(String subjectId, DateTime fromDate) async {
    final normFromDate = DateTime(fromDate.year, fromDate.month, fromDate.day);
    _attendanceRecords.removeWhere((record) {
      if (record.subjectId != subjectId) return false;
      final normRecordDate = DateTime(record.date.year, record.date.month, record.date.day);
      return !normRecordDate.isBefore(normFromDate);
    });
    await _databaseService.deleteAttendanceForSubjectFromDate(subjectId, normFromDate);
    notifyListeners();
  }


  /// Delete all attendance records for a specific date
  Future<void> deleteRecordsForDate(DateTime date) async {
    _attendanceRecords.removeWhere((record) => record.date == date);
    await _databaseService.deleteAttendanceForDate(date);
    notifyListeners();
  }

  /// Delete attendance record for a specific subject on a specific date
  Future<void> deleteRecordForSubjectOnDate(
    String subjectId,
    DateTime date, {
    String? slotKey,
  }) async {
    _attendanceRecords.removeWhere(
      (record) =>
          record.subjectId == subjectId &&
          record.date == date &&
          (slotKey == null || (record.slotKey ?? '') == slotKey),
    );
    await _databaseService.deleteSingleAttendance(
      subjectId: subjectId,
      date: date,
      slotKey: slotKey,
    );
    await BackupService().notifyDataChanged();
    notifyListeners();
  }

  /// Mark all class slots falling within active planned leaves as absent across the entire leave duration (including future dates).
  Future<void> syncPlannedLeavesWithAttendance({
    required List<PlannedLeave> plannedLeaves,
    required List<Subject> subjects,
  }) async {
    if (plannedLeaves.isEmpty || subjects.isEmpty) return;

    final recordsToMark = <Attendance>[];

    for (final leave in plannedLeaves) {
      DateTime current = DateTime(leave.startDate.year, leave.startDate.month, leave.startDate.day);
      final end = DateTime(leave.endDate.year, leave.endDate.month, leave.endDate.day);

      while (!current.isAfter(end)) {
        // Sunday is an automatic excluded day; planned-leave sync should not
        // create explicit absent records that would override it.
        if (current.weekday == DateTime.sunday) {
          current = current.add(const Duration(days: 1));
          continue;
        }
        for (final subject in subjects) {
          if (leave.affectedSubjectIds.isNotEmpty && !leave.affectedSubjectIds.contains(subject.id)) {
            continue;
          }

          for (final slot in subject.schedule) {
            if (slot.occursOnDate(current)) {
              final slotStart = DateTime(current.year, current.month, current.day, slot.startTime.hour, slot.startTime.minute);
              final slotEnd = DateTime(current.year, current.month, current.day, slot.endTime.hour, slot.endTime.minute);

              if (slotStart.isBefore(leave.endDate) && slotEnd.isAfter(leave.startDate)) {
                final hasRecord = _attendanceRecords.any(
                  (r) =>
                      r.subjectId == subject.id &&
                      r.date.year == current.year &&
                      r.date.month == current.month &&
                      r.date.day == current.day &&
                      (r.slotKey == null || r.slotKey == slot.slotKey || r.slotKey!.isEmpty),
                );

                if (!hasRecord) {
                  recordsToMark.add(Attendance(
                    subjectId: subject.id,
                    date: current,
                    status: AttendanceStatus.absent,
                    slotKey: slot.slotKey,
                  ));
                }
              }
            }
          }
        }
        current = current.add(const Duration(days: 1));
      }
    }

    if (recordsToMark.isNotEmpty) {
      await markMultipleAttendance(recordsToMark);
    }
  }

  /// Cleans up absent records that were tied to a removed/edited planned leave (if not covered by other remaining leaves).
  Future<void> cleanupPlannedLeaveAttendance({
    required PlannedLeave deletedLeave,
    required List<PlannedLeave> remainingLeaves,
    required List<Subject> subjects,
  }) async {
    if (subjects.isEmpty) return;

    DateTime current = DateTime(deletedLeave.startDate.year, deletedLeave.startDate.month, deletedLeave.startDate.day);
    final end = DateTime(deletedLeave.endDate.year, deletedLeave.endDate.month, deletedLeave.endDate.day);

    while (!current.isAfter(end)) {
      for (final subject in subjects) {
        if (deletedLeave.affectedSubjectIds.isNotEmpty && !deletedLeave.affectedSubjectIds.contains(subject.id)) {
          continue;
        }

        for (final slot in subject.schedule) {
          if (slot.occursOnDate(current)) {
            final slotStart = DateTime(current.year, current.month, current.day, slot.startTime.hour, slot.startTime.minute);
            final slotEnd = DateTime(current.year, current.month, current.day, slot.endTime.hour, slot.endTime.minute);

            if (slotStart.isBefore(deletedLeave.endDate) && slotEnd.isAfter(deletedLeave.startDate)) {
              final isCoveredByOtherLeave = remainingLeaves.any((l) =>
                  (l.affectedSubjectIds.isEmpty || l.affectedSubjectIds.contains(subject.id)) &&
                  slotStart.isBefore(l.endDate) &&
                  slotEnd.isAfter(l.startDate));

              if (!isCoveredByOtherLeave) {
                final existingRecord = getAttendanceForSubjectOnDate(
                  subject.id,
                  current,
                  slotKey: slot.slotKey,
                );
                if (existingRecord != null && existingRecord.status == AttendanceStatus.absent) {
                  await deleteRecordForSubjectOnDate(
                    subject.id,
                    current,
                    slotKey: slot.slotKey,
                  );
                }
              }
            }
          }
        }
      }
      current = current.add(const Duration(days: 1));
    }
  }
}
