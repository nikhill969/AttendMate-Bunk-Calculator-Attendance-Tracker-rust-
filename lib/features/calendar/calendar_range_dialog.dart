import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/responsive_scale.dart';
import '../attendance/attendance_model.dart';
import '../attendance/attendance_status_style.dart';
import '../subject/subject_model.dart';

/// What the range dialog returns: an excluded status applied to every
/// scheduled lecture for one subject (or all subjects) on an inclusive range.
class AttendanceRangeRequest {
  final AttendanceStatus status;
  final DateTime startDate;
  final DateTime endDate;
  final String? subjectId;

  const AttendanceRangeRequest({
    required this.status,
    required this.startDate,
    required this.endDate,
    this.subjectId,
  });
}

DateTime _dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

String _formatDay(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

/// Opens the shared 'Apply status to date range' dialog.
///
/// [initialSubjectId] preselects one subject (used by the embedded subject
/// calendar); null defaults the scope to All subjects (full-screen calendar).
Future<AttendanceRangeRequest?> showAttendanceRangeDialog(
  BuildContext context, {
  required DateTime initialStartDate,
  required DateTime initialEndDate,
  required DateTime semesterStartDate,
  required DateTime semesterEndDate,
  required List<Subject> subjects,
  String? initialSubjectId,
  String? title,
}) {
  var firstDate = _dateOnly(semesterStartDate);
  var lastDate = _dateOnly(semesterEndDate);
  if (firstDate.isAfter(lastDate)) {
    final swap = firstDate;
    firstDate = lastDate;
    lastDate = swap;
  }

  DateTime clamp(DateTime date) {
    final normalized = _dateOnly(date);
    if (normalized.isBefore(firstDate)) return firstDate;
    if (normalized.isAfter(lastDate)) return lastDate;
    return normalized;
  }

  var start = clamp(initialStartDate);
  var end = clamp(initialEndDate);
  if (start.isAfter(end)) {
    final swap = start;
    start = end;
    end = swap;
  }

  final hasInitialSubject = initialSubjectId != null &&
      subjects.any((subject) => subject.id == initialSubjectId);

  return showDialog<AttendanceRangeRequest>(
    context: context,
    builder: (dialogContext) => _RangeApplyDialog(
      firstDate: firstDate,
      lastDate: lastDate,
      initialStartDate: start,
      initialEndDate: end,
      subjects: subjects,
      initialSubjectId: hasInitialSubject ? initialSubjectId : null,
      title: title,
    ),
  );
}

class _RangeApplyDialog extends StatefulWidget {
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime initialStartDate;
  final DateTime initialEndDate;
  final List<Subject> subjects;
  final String? initialSubjectId;
  final String? title;

  const _RangeApplyDialog({
    required this.firstDate,
    required this.lastDate,
    required this.initialStartDate,
    required this.initialEndDate,
    required this.subjects,
    required this.initialSubjectId,
    this.title,
  });

  @override
  State<_RangeApplyDialog> createState() => _RangeApplyDialogState();
}

class _RangeApplyDialogState extends State<_RangeApplyDialog> {
  static const String _allSubjectsValue = '__all_subjects__';

  AttendanceStatus _status = AttendanceStatus.cancelled;
  late DateTime _startDate;
  late DateTime _endDate;
  late String _scopeValue;

  @override
  void initState() {
    super.initState();
    _startDate = widget.initialStartDate;
    _endDate = widget.initialEndDate;
    _scopeValue = widget.initialSubjectId ?? _allSubjectsValue;
  }

  String? get _selectedSubjectId =>
      _scopeValue == _allSubjectsValue ? null : _scopeValue;

  Subject? get _selectedSubject {
    final subjectId = _selectedSubjectId;
    if (subjectId == null) return null;
    for (final subject in widget.subjects) {
      if (subject.id == subjectId) return subject;
    }
    return null;
  }

  int get _inclusiveDays => _endDate.difference(_startDate).inDays + 1;

  Future<void> _pickDate({required bool isStart}) async {
    final current = isStart ? _startDate : _endDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: widget.firstDate,
      lastDate: widget.lastDate,
      helpText: isStart ? 'Select start date' : 'Select end date',
    );
    if (picked == null || !mounted) return;
    final normalized = _dateOnly(picked);
    setState(() {
      if (isStart) {
        _startDate = normalized;
        if (_endDate.isBefore(normalized)) _endDate = normalized;
      } else {
        _endDate = normalized;
        if (_startDate.isAfter(normalized)) _startDate = normalized;
      }
    });
  }

  void _submit() {
    Navigator.of(context).pop(
      AttendanceRangeRequest(
        status: _status,
        startDate: _startDate,
        endDate: _endDate,
        subjectId: _selectedSubjectId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedSubject = _selectedSubject;
    final days = _inclusiveDays;
    final sectionStyle = TextStyle(
      fontSize: rs.font(11),
      fontWeight: FontWeight.w800,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
      letterSpacing: 0.2,
    );

    return AlertDialog(
      key: const ValueKey('attendance-range-dialog'),
      backgroundColor: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(rs.scale(20)),
      ),
      titlePadding: EdgeInsets.fromLTRB(20, 18, 20, 0),
      contentPadding: EdgeInsets.fromLTRB(20, 10, 20, 0),
      actionsPadding: EdgeInsets.fromLTRB(12, 4, 12, 10),
      title: Row(
        children: [
          Icon(
            Icons.date_range_rounded,
            size: rs.scale(20),
            color: theme.colorScheme.primary,
          ),
          SizedBox(width: rs.width(8)),
          Expanded(
            child: Text(
              widget.title ?? 'Apply status to date range',
              style: TextStyle(
                fontSize: rs.font(16),
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('STATUS', style: sectionStyle),
              SizedBox(height: rs.height(6)),
              Wrap(
                spacing: rs.width(6),
                runSpacing: rs.height(6),
                children: [
                  for (final status in AttendanceStatusStyles.rangeStatuses)
                    ChoiceChip(
                      key: ValueKey('range-status-${status.name}'),
                      label: Text(status.label),
                      avatar: Icon(
                        status.icon,
                        size: rs.scale(15),
                        color: _status == status ? Colors.white : status.color,
                      ),
                      selected: _status == status,
                      showCheckmark: false,
                      selectedColor: status.color,
                      backgroundColor: status.color.withValues(
                        alpha: isDark ? 0.18 : 0.08,
                      ),
                      labelStyle: TextStyle(
                        fontSize: rs.font(11),
                        fontWeight: FontWeight.w700,
                        color: _status == status
                            ? Colors.white
                            : theme.colorScheme.onSurface,
                      ),
                      side: BorderSide(
                        color: status.color.withValues(
                          alpha: _status == status ? 1 : 0.35,
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) => setState(() => _status = status),
                    ),
                ],
              ),
              SizedBox(height: rs.height(12)),
              Text('DATES (INCLUSIVE)', style: sectionStyle),
              SizedBox(height: rs.height(6)),
              Row(
                children: [
                  Expanded(
                    child: _buildDateButton(
                      context,
                      key: const ValueKey('range-start-date'),
                      label: 'Start date',
                      date: _startDate,
                      onTap: () => _pickDate(isStart: true),
                    ),
                  ),
                  SizedBox(width: rs.width(8)),
                  Expanded(
                    child: _buildDateButton(
                      context,
                      key: const ValueKey('range-end-date'),
                      label: 'End date',
                      date: _endDate,
                      onTap: () => _pickDate(isStart: false),
                    ),
                  ),
                ],
              ),
              SizedBox(height: rs.height(12)),
              Text('SCOPE', style: sectionStyle),
              SizedBox(height: rs.height(6)),
              DropdownButtonFormField<String>(
                key: const ValueKey('range-scope-dropdown'),
                initialValue: _scopeValue,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: rs.width(10),
                    vertical: rs.height(10),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(rs.scale(10)),
                  ),
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: _allSubjectsValue,
                    child: Text('All subjects'),
                  ),
                  for (final subject in widget.subjects)
                    DropdownMenuItem<String>(
                      value: subject.id,
                      child: Text(
                        subject.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _scopeValue = value);
                },
              ),
              SizedBox(height: rs.height(6)),
              Text(
                selectedSubject == null
                    ? 'Applies to every subject in the semester.'
                    : 'Applies only to ${selectedSubject.name}.',
                style: TextStyle(
                  fontSize: rs.font(11),
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
              SizedBox(height: rs.height(4)),
              Text(
                'Inclusive range: ${_formatDay(_startDate)} – ${_formatDay(_endDate)} ($days day${days == 1 ? '' : 's'}). Existing records in this range are replaced.',
                style: TextStyle(
                  fontSize: rs.font(10),
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('range-cancel-button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const ValueKey('range-apply-button'),
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Apply'),
        ),
      ],
    );
  }

  Widget _buildDateButton(
    BuildContext context, {
    required Key key,
    required String label,
    required DateTime date,
    required VoidCallback onTap,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(
        alpha: isDark ? 0.32 : 0.5,
      ),
      borderRadius: BorderRadius.circular(rs.scale(10)),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(rs.scale(10)),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: rs.width(9),
            vertical: rs.height(7),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rs.scale(10)),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: rs.font(10),
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
              SizedBox(height: rs.height(3)),
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: rs.scale(12),
                    color: theme.colorScheme.primary,
                  ),
                  SizedBox(width: rs.width(4)),
                  Flexible(
                    child: Text(
                      _formatDay(date),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: rs.font(12),
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}