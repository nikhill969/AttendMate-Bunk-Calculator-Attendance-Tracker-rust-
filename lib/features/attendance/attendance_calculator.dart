import '../semester/semester_model.dart';
import '../subject/subject_model.dart';
import 'attendance_model.dart';
import 'attendance_status_style.dart';

/// Role of a future lecture in the greedy Can bunk plan.
enum LecturePlanRole {
  none,
  skippable,
  mustAttend,
  fixedPresent,
  fixedAbsent,
  excluded,
}

/// Role of a future lecture in a manual Simulate bunk plan.
enum LectureSimulationRole {
  none,
  plannedBunk,
  mustAttend,
  optional,
  fixedPresent,
  fixedAbsent,
  excluded,
}

/// One concrete lecture occurrence in the semester.
class AttendanceLecture {
  final Subject subject;
  final DateTime date;
  final TimeSlot slot;
  final DateTime start;
  final DateTime end;

  /// The raw slot key stored on attendance records.
  final String slotKey;

  /// Unique key for this lecture occurrence (date + slot key, with an
  /// occurrence suffix for identical duplicate slots).
  final String key;

  /// Effective status after resolving explicit records and automatic Sunday.
  /// Null means unmarked.
  final AttendanceStatus? status;

  /// Whether a real attendance record produced [status].
  final bool isExplicit;

  final bool isPast;
  final bool isFuture;
  final bool isExcluded;
  final bool isFixedFuture;
  final bool isUnmarkedFuture;
  final bool isExtra;

  const AttendanceLecture({
    required this.subject,
    required this.date,
    required this.slot,
    required this.start,
    required this.end,
    required this.slotKey,
    required this.key,
    required this.status,
    required this.isExplicit,
    required this.isPast,
    required this.isFuture,
    required this.isExcluded,
    required this.isFixedFuture,
    required this.isUnmarkedFuture,
    required this.isExtra,
  });

  bool get isUnmarked => status == null;
}

/// Semester metrics for one subject (or an aggregate of subjects).
class AttendanceSummary {
  final int held;
  final int attended;
  final int remaining;
  final int excludedCount;
  final int pastHeld;
  final int pastAttended;
  final int fixedFutureHeld;
  final int fixedFutureAttended;
  final int unmarkedPastCount;
  final double targetPercentage;
  final double currentPercentage;
  final double maxPercentage;
  final double slackPercentage;
  final int needed;
  final int targetAttendedTotal;
  final int totalLectures;
  final bool hasHeldLectures;
  final bool reachable;
  final bool atOrAboveTarget;

  const AttendanceSummary({
    required this.held,
    required this.attended,
    required this.remaining,
    required this.excludedCount,
    required this.pastHeld,
    required this.pastAttended,
    required this.fixedFutureHeld,
    required this.fixedFutureAttended,
    required this.unmarkedPastCount,
    required this.targetPercentage,
    required this.currentPercentage,
    required this.maxPercentage,
    required this.slackPercentage,
    required this.needed,
    required this.targetAttendedTotal,
    required this.totalLectures,
    required this.hasHeldLectures,
    required this.reachable,
    required this.atOrAboveTarget,
  });
}

class CanBunkPlan {
  final int skippableCount;
  final int mustAttendCount;
  final Map<String, LecturePlanRole> roles;
  final int projectedHeld;
  final int projectedAttended;
  final double projectedPercentage;

  const CanBunkPlan({
    required this.skippableCount,
    required this.mustAttendCount,
    required this.roles,
    required this.projectedHeld,
    required this.projectedAttended,
    required this.projectedPercentage,
  });
}

class SimulationResult {
  final Set<String> plannedBunkKeys;
  final int plannedBunkCount;
  final int mustAttendCount;
  final int optionalCount;
  final int fixedPresentCount;
  final int fixedAbsentCount;
  final Map<String, LectureSimulationRole> roles;
  final int projectedHeld;
  final int projectedAttended;
  final int projectedAbsent;
  final double projectedPercentage;
  final double maxPercentage;
  final bool recoveryPossible;
  final bool hasPlannedBunks;

  const SimulationResult({
    required this.plannedBunkKeys,
    required this.plannedBunkCount,
    required this.mustAttendCount,
    required this.optionalCount,
    required this.fixedPresentCount,
    required this.fixedAbsentCount,
    required this.roles,
    required this.projectedHeld,
    required this.projectedAttended,
    required this.projectedAbsent,
    required this.projectedPercentage,
    required this.maxPercentage,
    required this.recoveryPossible,
    required this.hasPlannedBunks,
  });
}

/// Complete evaluation of one subject. Metrics, Can bunk and Simulate bunk
/// are all derived from this single result.
class AttendanceEvaluation {
  final Subject subject;
  final AttendanceSummary summary;
  final CanBunkPlan canBunk;
  final SimulationResult simulation;
  final List<AttendanceLecture> lectures;
  final Map<String, AttendanceLecture> byKey;
  final Map<DateTime, List<AttendanceLecture>> lecturesByDate;
  final DateTime now;
  final DateTime countingStart;

  const AttendanceEvaluation({
    required this.subject,
    required this.summary,
    required this.canBunk,
    required this.simulation,
    required this.lectures,
    required this.byKey,
    required this.lecturesByDate,
    required this.now,
    required this.countingStart,
  });

  AttendanceLecture? lectureByKey(String key) => byKey[key];

  List<AttendanceLecture> lecturesOn(DateTime date) {
    final normalized = AttendanceCalculator.normalizeDate(date);
    return lecturesByDate[normalized] ?? const <AttendanceLecture>[];
  }

  List<AttendanceLecture> get futureLectures =>
      lectures.where((lecture) => lecture.isFuture).toList(growable: false);

  List<AttendanceLecture> get pastLectures =>
      lectures.where((lecture) => lecture.isPast).toList(growable: false);
}

/// Single source of truth for attendance counting, percentages, Can bunk and
/// Simulate bunk. All UI screens should consume an [AttendanceEvaluation]
/// instead of doing their own maths.
class AttendanceCalculator {
  static const double defaultTargetPercentage = 75.0;

  static DateTime normalizeDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// Single percentage function used by all screens and calculations.
  /// Returns 100 when no lectures are held (matching the app's historical
  /// behaviour); use [AttendanceSummary.hasHeldLectures] to show an empty state.
  static double percentage(int attended, int held) {
    if (held <= 0) return 100.0;
    return (attended / held) * 100.0;
  }

  /// Exact integer comparison for the fixed 75% target, with a tolerant
  /// fallback for any other configured target.
  static bool isAtOrAboveTarget({
    required int attended,
    required int held,
    required double targetPercentage,
  }) {
    if (held <= 0) return true;
    if (targetPercentage == 75.0) {
      return attended * 4 >= held * 3;
    }
    return (attended / held) * 100.0 >= targetPercentage - 1e-9;
  }

  /// ceil(targetPercentage / 100 * totalLectures), exact for 75%.
  static int targetAttendedCount({
    required int totalLectures,
    required double targetPercentage,
  }) {
    if (totalLectures <= 0) return 0;
    if (targetPercentage == 75.0) {
      return (3 * totalLectures + 3) ~/ 4;
    }
    var result = (targetPercentage / 100.0 * totalLectures - 1e-9).ceil();
    if (result < 0) result = 0;
    if (result > totalLectures) result = totalLectures;
    return result;
  }

  static AttendanceSummary _buildSummary({
    required int held,
    required int attended,
    required int remaining,
    required int excludedCount,
    required int pastHeld,
    required int pastAttended,
    required int fixedFutureHeld,
    required int fixedFutureAttended,
    required int unmarkedPastCount,
    required double targetPercentage,
  }) {
    final totalLectures = held + remaining;
    final targetTotal = targetAttendedCount(
      totalLectures: totalLectures,
      targetPercentage: targetPercentage,
    );
    var needed = targetTotal - attended;
    if (needed < 0) needed = 0;
    final reachable = needed <= remaining;
    final current = percentage(attended, held);
    final maxPercentage = totalLectures <= 0
        ? 100.0
        : percentage(attended + remaining, totalLectures);
    return AttendanceSummary(
      held: held,
      attended: attended,
      remaining: remaining,
      excludedCount: excludedCount,
      pastHeld: pastHeld,
      pastAttended: pastAttended,
      fixedFutureHeld: fixedFutureHeld,
      fixedFutureAttended: fixedFutureAttended,
      unmarkedPastCount: unmarkedPastCount,
      targetPercentage: targetPercentage,
      currentPercentage: current,
      maxPercentage: maxPercentage,
      slackPercentage: current - targetPercentage,
      needed: needed,
      targetAttendedTotal: targetTotal,
      totalLectures: totalLectures,
      hasHeldLectures: held > 0,
      reachable: reachable,
      atOrAboveTarget: isAtOrAboveTarget(
        attended: attended,
        held: held,
        targetPercentage: targetPercentage,
      ),
    );
  }

  /// The one shared evaluation entry point.
  static AttendanceEvaluation evaluateSubject({
    required Subject subject,
    required List<Attendance> attendanceRecords,
    required Semester semester,
    DateTime? now,
    double targetPercentage = defaultTargetPercentage,
    Set<String> plannedBunkKeys = const <String>{},
  }) {
    final referenceNow = now ?? DateTime.now();
    final semesterStart = normalizeDate(semester.startDate);
    final semesterEnd = normalizeDate(semester.endDate);
    final override = subject.manualAttendanceOverride;
    var countingStart = override?.effectiveFrom ?? semesterStart;
    countingStart = normalizeDate(countingStart);
    if (countingStart.isBefore(semesterStart)) {
      countingStart = semesterStart;
    }

    // Build a lookup of real records. Explicit per-slot records win over
    // legacy day-level records. Provider records win over embedded subject
    // records if both contain the same slot.
    final slotRecords = <String, Attendance>{};
    final dayRecords = <DateTime, Attendance>{};
    final allRecords = <Attendance>[
      ...subject.attendanceRecords,
      ...attendanceRecords,
    ];
    for (final record in allRecords) {
      if (record.subjectId != subject.id) continue;
      final recordDate = normalizeDate(record.date);
      if (recordDate.isBefore(countingStart) ||
          recordDate.isAfter(semesterEnd)) {
        continue;
      }
      final rawSlotKey = record.slotKey ?? '';
      if (rawSlotKey.startsWith('__manual_override')) continue;
      if (rawSlotKey.isEmpty) {
        dayRecords[recordDate] = record;
      } else {
        slotRecords['${dateKey(recordDate)}|$rawSlotKey'] = record;
      }
    }

    final lectures = <AttendanceLecture>[];
    final lecturesByDate = <DateTime, List<AttendanceLecture>>{};
    final byKey = <String, AttendanceLecture>{};
    final baseKeyOccurrences = <String, int>{};

    if (!countingStart.isAfter(semesterEnd)) {
      var date = countingStart;
      while (!date.isAfter(semesterEnd)) {
        for (final slot in subject.schedule) {
          if (!slot.occursOnDate(date)) continue;
          final start = DateTime(
            date.year,
            date.month,
            date.day,
            slot.startTime.hour,
            slot.startTime.minute,
          );
          final end = DateTime(
            date.year,
            date.month,
            date.day,
            slot.endTime.hour,
            slot.endTime.minute,
          );
          final rawSlotKey = slot.slotKey;
          final baseKey = '${dateKey(date)}|$rawSlotKey';
          final occurrence = baseKeyOccurrences.update(
            baseKey,
            (value) => value + 1,
            ifAbsent: () => 0,
          );
          final key = occurrence == 0 ? baseKey : '$baseKey#$occurrence';

          final explicitRecord = slotRecords[baseKey];
          final record = explicitRecord ?? dayRecords[date];
          AttendanceStatus? status;
          var isExplicit = false;
          if (record != null) {
            status = record.status;
            isExplicit = true;
          } else if (date.weekday == DateTime.sunday) {
            // Automatic Sunday holiday, unless an explicit record overrides it.
            status = AttendanceStatus.sunday;
          }

          final isFuture = start.isAfter(referenceNow);
          final isPast = !isFuture;
          final isExcluded = status?.isExcludedFromAttendance ?? false;
          final isFixedFuture =
              isFuture &&
              status != null &&
              !isExcluded &&
              status != AttendanceStatus.sunday;
          final isUnmarkedFuture = isFuture && status == null;
          final lecture = AttendanceLecture(
            subject: subject,
            date: date,
            slot: slot,
            start: start,
            end: end,
            slotKey: rawSlotKey,
            key: key,
            status: status,
            isExplicit: isExplicit,
            isPast: isPast,
            isFuture: isFuture,
            isExcluded: isExcluded,
            isFixedFuture: isFixedFuture,
            isUnmarkedFuture: isUnmarkedFuture,
            isExtra: slot.isExtra,
          );
          lectures.add(lecture);
          byKey[key] = lecture;
          lecturesByDate.putIfAbsent(date, () => []).add(lecture);
        }
        date = DateTime(date.year, date.month, date.day + 1);
      }
    }

    lectures.sort((a, b) {
      final startCompare = a.start.compareTo(b.start);
      if (startCompare != 0) return startCompare;
      final endCompare = a.end.compareTo(b.end);
      if (endCompare != 0) return endCompare;
      return a.key.compareTo(b.key);
    });
    for (final list in lecturesByDate.values) {
      list.sort((a, b) {
        final startCompare = a.start.compareTo(b.start);
        if (startCompare != 0) return startCompare;
        return a.key.compareTo(b.key);
      });
    }

    final baselineHeld = override?.classesHeld ?? 0;
    var baselineAttended = override?.classesAttended ?? 0;
    if (baselineAttended > baselineHeld) baselineAttended = baselineHeld;

    var pastHeld = baselineHeld;
    var pastAttended = baselineAttended;
    var unmarkedPastCount = 0;
    var fixedFutureHeld = 0;
    var fixedFutureAttended = 0;
    var remaining = 0;
    var excludedCount = 0;

    for (final lecture in lectures) {
      if (lecture.isExcluded) {
        excludedCount++;
        continue;
      }
      if (lecture.isPast) {
        pastHeld++;
        if (lecture.status == AttendanceStatus.attended) {
          pastAttended++;
        } else if (lecture.status == null) {
          unmarkedPastCount++;
        }
      } else {
        if (lecture.status == null) {
          remaining++;
        } else if (lecture.status == AttendanceStatus.attended) {
          fixedFutureHeld++;
          fixedFutureAttended++;
        } else {
          fixedFutureHeld++;
        }
      }
    }

    final held = pastHeld + fixedFutureHeld;
    final attended = pastAttended + fixedFutureAttended;
    final summary = _buildSummary(
      held: held,
      attended: attended,
      remaining: remaining,
      excludedCount: excludedCount,
      pastHeld: pastHeld,
      pastAttended: pastAttended,
      fixedFutureHeld: fixedFutureHeld,
      fixedFutureAttended: fixedFutureAttended,
      unmarkedPastCount: unmarkedPastCount,
      targetPercentage: targetPercentage,
    );

    // ---- Can bunk: greedy chronological plan ----
    final planRoles = <String, LecturePlanRole>{};
    var planHeld = pastHeld;
    var planAttended = pastAttended;
    var skippableCount = 0;
    var planMustAttendCount = 0;
    for (final lecture in lectures) {
      if (!lecture.isFuture) continue;
      if (lecture.isExcluded) {
        planRoles[lecture.key] = LecturePlanRole.excluded;
      } else if (lecture.isFixedFuture) {
        planHeld++;
        if (lecture.status == AttendanceStatus.attended) {
          planAttended++;
          planRoles[lecture.key] = LecturePlanRole.fixedPresent;
        } else {
          planRoles[lecture.key] = LecturePlanRole.fixedAbsent;
        }
      } else if (lecture.isUnmarkedFuture) {
        final canSkip = isAtOrAboveTarget(
          attended: planAttended,
          held: planHeld + 1,
          targetPercentage: targetPercentage,
        );
        if (canSkip) {
          planRoles[lecture.key] = LecturePlanRole.skippable;
          planHeld++;
          skippableCount++;
        } else {
          planRoles[lecture.key] = LecturePlanRole.mustAttend;
          planHeld++;
          planAttended++;
          planMustAttendCount++;
        }
      }
    }
    final canBunk = CanBunkPlan(
      skippableCount: skippableCount,
      mustAttendCount: planMustAttendCount,
      roles: planRoles,
      projectedHeld: planHeld,
      projectedAttended: planAttended,
      projectedPercentage: percentage(planAttended, planHeld),
    );

    // ---- Simulate bunk: fixed future decisions + planned bunks ----
    final validUnmarkedFutureKeys = lectures
        .where((lecture) => lecture.isUnmarkedFuture)
        .map((lecture) => lecture.key)
        .toSet();
    final planned = plannedBunkKeys
        .where(validUnmarkedFutureKeys.contains)
        .toSet();
    final simRoles = <String, LectureSimulationRole>{};
    var simHeld = pastHeld;
    var simAttended = pastAttended;
    var plannedBunkCount = 0;
    var simMustAttendCount = 0;
    var optionalCount = 0;
    var fixedPresentCount = 0;
    var fixedAbsentCount = 0;
    for (final lecture in lectures) {
      if (!lecture.isFuture) continue;
      if (lecture.isExcluded) {
        simRoles[lecture.key] = LectureSimulationRole.excluded;
      } else if (lecture.isFixedFuture) {
        simHeld++;
        if (lecture.status == AttendanceStatus.attended) {
          simAttended++;
          fixedPresentCount++;
          simRoles[lecture.key] = LectureSimulationRole.fixedPresent;
        } else {
          fixedAbsentCount++;
          simRoles[lecture.key] = LectureSimulationRole.fixedAbsent;
        }
      } else if (lecture.isUnmarkedFuture) {
        if (planned.contains(lecture.key)) {
          simHeld++;
          plannedBunkCount++;
          simRoles[lecture.key] = LectureSimulationRole.plannedBunk;
        } else {
          final belowBefore = !isAtOrAboveTarget(
            attended: simAttended,
            held: simHeld,
            targetPercentage: targetPercentage,
          );
          if (belowBefore) {
            simMustAttendCount++;
            simRoles[lecture.key] = LectureSimulationRole.mustAttend;
          } else {
            optionalCount++;
            simRoles[lecture.key] = LectureSimulationRole.optional;
          }
          simHeld++;
          simAttended++;
        }
      }
    }
    final projectedPercentage = percentage(simAttended, simHeld);
    final recoveryPossible = isAtOrAboveTarget(
      attended: simAttended,
      held: simHeld,
      targetPercentage: targetPercentage,
    );
    final simulation = SimulationResult(
      plannedBunkKeys: planned,
      plannedBunkCount: plannedBunkCount,
      mustAttendCount: simMustAttendCount,
      optionalCount: optionalCount,
      fixedPresentCount: fixedPresentCount,
      fixedAbsentCount: fixedAbsentCount,
      roles: simRoles,
      projectedHeld: simHeld,
      projectedAttended: simAttended,
      projectedAbsent: simHeld - simAttended,
      projectedPercentage: projectedPercentage,
      maxPercentage: projectedPercentage,
      recoveryPossible: recoveryPossible,
      hasPlannedBunks: plannedBunkCount > 0,
    );

    return AttendanceEvaluation(
      subject: subject,
      summary: summary,
      canBunk: canBunk,
      simulation: simulation,
      lectures: List.unmodifiable(lectures),
      byKey: Map.unmodifiable(byKey),
      lecturesByDate: Map.unmodifiable(lecturesByDate),
      now: referenceNow,
      countingStart: countingStart,
    );
  }

  /// Aggregate per-subject summaries for overall semester metrics.
  ///
  /// Build the records for applying [status] to [subject] across the inclusive
  /// [startDate]..[endDate] range. Dates before [effectiveFrom] (a manual
  /// baseline lock) are skipped. Only scheduled lecture slots get records.
  static List<Attendance> buildRangeRecords({
    required Subject subject,
    required DateTime startDate,
    required DateTime endDate,
    required AttendanceStatus status,
    DateTime? effectiveFrom,
  }) {
    var start = normalizeDate(startDate);
    final end = normalizeDate(endDate);
    if (start.isAfter(end)) {
      start = end;
    }
    if (effectiveFrom != null) {
      final lock = normalizeDate(effectiveFrom);
      if (lock.isAfter(start)) start = lock;
    }
    if (start.isAfter(end)) return const <Attendance>[];

    final records = <Attendance>[];
    var date = start;
    while (!date.isAfter(end)) {
      for (final slot in subject.schedule) {
        if (!slot.occursOnDate(date)) continue;
        records.add(
          Attendance(
            subjectId: subject.id,
            date: date,
            status: status,
            slotKey: slot.slotKey,
          ),
        );
      }
      date = DateTime(date.year, date.month, date.day + 1);
    }
    return records;
  }

  static AttendanceSummary aggregateSummaries(
    Iterable<AttendanceSummary> summaries, {
    double targetPercentage = defaultTargetPercentage,
  }) {
    var held = 0;
    var attended = 0;
    var remaining = 0;
    var excluded = 0;
    var pastHeld = 0;
    var pastAttended = 0;
    var fixedFutureHeld = 0;
    var fixedFutureAttended = 0;
    var unmarkedPast = 0;
    for (final summary in summaries) {
      held += summary.held;
      attended += summary.attended;
      remaining += summary.remaining;
      excluded += summary.excludedCount;
      pastHeld += summary.pastHeld;
      pastAttended += summary.pastAttended;
      fixedFutureHeld += summary.fixedFutureHeld;
      fixedFutureAttended += summary.fixedFutureAttended;
      unmarkedPast += summary.unmarkedPastCount;
    }
    return _buildSummary(
      held: held,
      attended: attended,
      remaining: remaining,
      excludedCount: excluded,
      pastHeld: pastHeld,
      pastAttended: pastAttended,
      fixedFutureHeld: fixedFutureHeld,
      fixedFutureAttended: fixedFutureAttended,
      unmarkedPastCount: unmarkedPast,
      targetPercentage: targetPercentage,
    );
  }
}
