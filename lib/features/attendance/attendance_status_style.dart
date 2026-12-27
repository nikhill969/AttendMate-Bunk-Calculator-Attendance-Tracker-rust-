import 'package:flutter/material.dart';

import 'attendance_model.dart';

/// Presentation metadata for an attendance status.
///
/// Keep labels, colours, icons and the excluded-from-attendance rule here so
/// every screen (calendar, subject panel, legends, pickers, notifications)
/// stays consistent.
class AttendanceStatusStyle {
  final String label;
  final String shortLabel;
  final Color color;
  final IconData icon;
  final bool excludedFromAttendance;
  final bool selectable;

  const AttendanceStatusStyle({
    required this.label,
    required this.shortLabel,
    required this.color,
    required this.icon,
    required this.excludedFromAttendance,
    this.selectable = true,
  });
}

extension AttendanceStatusX on AttendanceStatus {
  AttendanceStatusStyle get style => AttendanceStatusStyles.of(this);

  String get label => style.label;

  String get shortLabel => style.shortLabel;

  Color get color => style.color;

  IconData get icon => style.icon;

  /// Holiday, Sunday, Preparation Leave and all exam days do not count
  /// towards held, attended or remaining lectures.
  bool get isExcludedFromAttendance => style.excludedFromAttendance;

  bool get isCountingStatus => !isExcludedFromAttendance;

  bool get isPresent => this == AttendanceStatus.attended;

  bool get isAbsent =>
      this == AttendanceStatus.absent || this == AttendanceStatus.plannedAbsent;

  /// True for statuses that can be selected directly by the user.
  bool get isUserSelectable => style.selectable;
}

class AttendanceStatusStyles {
  static const Map<AttendanceStatus, AttendanceStatusStyle> _styles = {
    AttendanceStatus.attended: AttendanceStatusStyle(
      label: 'Present',
      shortLabel: 'Present',
      color: Color(0xFF4CAF50),
      icon: Icons.check_circle_rounded,
      excludedFromAttendance: false,
    ),
    AttendanceStatus.absent: AttendanceStatusStyle(
      label: 'Absent',
      shortLabel: 'Absent',
      color: Color(0xFFEF5350),
      icon: Icons.cancel_rounded,
      excludedFromAttendance: false,
    ),
    AttendanceStatus.cancelled: AttendanceStatusStyle(
      label: 'Holiday',
      shortLabel: 'Holiday',
      color: Color(0xFFAB47BC),
      icon: Icons.celebration_rounded,
      excludedFromAttendance: true,
    ),
    AttendanceStatus.plannedAbsent: AttendanceStatusStyle(
      label: 'Planned Absent',
      shortLabel: 'Planned Absent',
      color: Color(0xFFE57373),
      icon: Icons.event_busy_rounded,
      excludedFromAttendance: false,
      selectable: false,
    ),
    AttendanceStatus.preparationLeave: AttendanceStatusStyle(
      label: 'Preparation Leave',
      shortLabel: 'Prep Leave',
      color: Color(0xFFFB8C00),
      icon: Icons.event_note_rounded,
      excludedFromAttendance: true,
    ),
    AttendanceStatus.sunday: AttendanceStatusStyle(
      label: 'Sunday',
      shortLabel: 'Sunday',
      color: Color(0xFF78909C),
      icon: Icons.weekend_rounded,
      excludedFromAttendance: true,
      selectable: false,
    ),
    AttendanceStatus.midSemesterExam: AttendanceStatusStyle(
      label: 'Mid-Semester Exam',
      shortLabel: 'Mid-Sem',
      color: Color(0xFF3F51B5),
      icon: Icons.assignment_rounded,
      excludedFromAttendance: true,
    ),
    AttendanceStatus.endSemesterExam: AttendanceStatusStyle(
      label: 'End-Semester Exam',
      shortLabel: 'End-Sem',
      color: Color(0xFFD81B60),
      icon: Icons.school_rounded,
      excludedFromAttendance: true,
    ),
    AttendanceStatus.labPoeExam: AttendanceStatusStyle(
      label: 'Lab PoE Exam',
      shortLabel: 'Lab PoE',
      color: Color(0xFF00897B),
      icon: Icons.science_rounded,
      excludedFromAttendance: true,
    ),
  };

  static AttendanceStatusStyle of(AttendanceStatus status) {
    return _styles[status] ??
        const AttendanceStatusStyle(
          label: 'Unknown',
          shortLabel: 'Unknown',
          color: Color(0xFF9E9E9E),
          icon: Icons.help_outline_rounded,
          excludedFromAttendance: false,
          selectable: false,
        );
  }

  /// Statuses exposed in the status picker for an individual lecture.
  static const List<AttendanceStatus> selectableStatuses = [
    AttendanceStatus.attended,
    AttendanceStatus.absent,
    AttendanceStatus.cancelled,
    AttendanceStatus.preparationLeave,
    AttendanceStatus.midSemesterExam,
    AttendanceStatus.endSemesterExam,
    AttendanceStatus.labPoeExam,
  ];

  /// Statuses that make sense when applied to a whole date range.
  static const List<AttendanceStatus> rangeStatuses = [
    AttendanceStatus.cancelled,
    AttendanceStatus.preparationLeave,
    AttendanceStatus.midSemesterExam,
    AttendanceStatus.endSemesterExam,
    AttendanceStatus.labPoeExam,
  ];

  /// All statuses shown in the status legend (automatic Sunday included).
  static const List<AttendanceStatus> legendStatuses = [
    AttendanceStatus.attended,
    AttendanceStatus.absent,
    AttendanceStatus.cancelled,
    AttendanceStatus.preparationLeave,
    AttendanceStatus.midSemesterExam,
    AttendanceStatus.endSemesterExam,
    AttendanceStatus.labPoeExam,
    AttendanceStatus.sunday,
  ];
}

/// Overlay colours used by the Can bunk / Simulate bunk modes. These are
/// deliberately paired with icons and labels, not used as the only signal.
class AttendanceOverlayColors {
  static const Color skippable = Color(0xFF2E7D32);
  static const Color plannedBunk = Color(0xFFE65100);
  static const Color mustAttend = Color(0xFF1565C0);
  static const Color optional = Color(0xFF607D8B);
  static const Color fixed = Color(0xFF546E7A);
}
