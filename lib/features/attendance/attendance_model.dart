enum AttendanceStatus {
  attended,
  absent,
  cancelled,
  plannedAbsent,
  preparationLeave,
  sunday,
  midSemesterExam,
  endSemesterExam,
  labPoeExam,
}

class Attendance {
  final String subjectId;
  final DateTime date;
  final AttendanceStatus status;
  final String? slotKey;

  Attendance({
    required this.subjectId,
    required this.date,
    required this.status,
    this.slotKey,
  });

  factory Attendance.fromJson(Map<String, dynamic> json) {
    final rawStatus = json['status'];
    final statusIndex = rawStatus is int ? rawStatus : int.tryParse('$rawStatus');
    final status = statusIndex != null &&
            statusIndex >= 0 &&
            statusIndex < AttendanceStatus.values.length
        ? AttendanceStatus.values[statusIndex]
        : AttendanceStatus.absent;
    return Attendance(
      subjectId: json['subjectId'],
      date: DateTime.parse(json['date']),
      status: status,
      slotKey: json['slotKey'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'subjectId': subjectId,
      'date': date.toIso8601String(),
      'status': status.index,
      'slotKey': slotKey,
    };
  }
}
