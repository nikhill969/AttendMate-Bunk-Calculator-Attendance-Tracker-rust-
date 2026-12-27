import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../features/attendance/attendance_model.dart';
import '../../features/attendance/attendance_calculator.dart';
import '../../features/attendance/attendance_provider.dart';
import '../../features/attendance/attendance_status_style.dart';
import '../../features/planner/planned_leave_model.dart';
import '../../features/semester/semester_provider.dart';
import '../../features/settings/time_format_provider.dart';
import '../../features/subject/subject_model.dart';
import '../../features/subject/subject_provider.dart';
import '../../services/database_service.dart';
import '../../utils/responsive_scale.dart';
import '../../utils/snackbar_utils.dart';
import '../home/add_extra_class_sheet.dart';
import '../tutorial/tutorial_controller.dart';
import '../tutorial/tutorial_overlay.dart';
import 'calendar_range_dialog.dart';
import 'calendar_status_picker.dart';
import 'calendar_utils.dart';

/// Which planning overlay (if any) is active in the embedded subject calendar.
enum CalendarBunkMode { none, canBunk, simulate }

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    this.subjectId,
    this.embedded = false,
  });

  /// When [embedded] is true the calendar is filtered to this subject and
  /// rendered inline (no Scaffold/AppBar/TutorialOverlay).
  final String? subjectId;

  /// Embedded subject mode used inside expanded Subjects / Bunk Meter cards.
  final bool embedded;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _selectedMonth;
  DateTime? _pressedDate;
  DayState? _selectedStateFilter;
  PageController? _monthPageController;
  List<DateTime> _monthPages = [];
  List<PlannedLeave> _plannedLeaves = [];

  // Embedded subject calendar state (never persisted).
  DateTime? _embeddedSelectedDate;
  CalendarBunkMode _bunkMode = CalendarBunkMode.none;
  final Set<String> _plannedBunkKeys = <String>{};

  final GlobalKey _calendarHeaderKey = GlobalKey();
  final GlobalKey _calendarLegendKey = GlobalKey();
  final GlobalKey _calendarGridKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _selectedMonth = DateTime.now();
    _loadPlannedLeaves();

    if (!widget.embedded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final tutorialController = Provider.of<TutorialController>(context, listen: false);
          tutorialController.addListener(_onTutorialStepChanged);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subjectId != widget.subjectId ||
        oldWidget.embedded != widget.embedded) {
      _embeddedSelectedDate = null;
      _bunkMode = CalendarBunkMode.none;
      _plannedBunkKeys.clear();
      if (widget.embedded) {
        _selectedMonth = DateTime.now();
      }
    }
  }

  void _onTutorialStepChanged() {
    if (!mounted) return;
    final tutorialController = Provider.of<TutorialController>(context, listen: false);
    if (tutorialController.isActive && (tutorialController.currentStepIndex < 16 || tutorialController.currentStepIndex >= 19)) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _loadPlannedLeaves() async {
    final leaves = await DatabaseService().loadPlannedLeaves();
    if (mounted) {
      setState(() {
        _plannedLeaves = leaves;
      });
      // Embedded mode is read-only: planned leaves are loaded for display only
      // and never auto-marked from inside an expanded subject card.
      if (!widget.embedded && leaves.isNotEmpty) {
        final subjectProvider = Provider.of<SubjectProvider>(context, listen: false);
        final attendanceProvider = Provider.of<AttendanceProvider>(context, listen: false);
        if (subjectProvider.subjects.isNotEmpty) {
          await _autoMarkPlannedLeaves(leaves, subjectProvider.subjects, attendanceProvider);
        }
      }
    }
  }

  Future<void> _autoMarkPlannedLeaves(
    List<PlannedLeave> plannedLeaves,
    List<Subject> subjects,
    AttendanceProvider attendanceProvider,
  ) async {
    await attendanceProvider.syncPlannedLeavesWithAttendance(
      plannedLeaves: plannedLeaves,
      subjects: subjects,
    );
  }

  @override
  void dispose() {
    try {
      final tutorialController = Provider.of<TutorialController>(context, listen: false);
      tutorialController.removeListener(_onTutorialStepChanged);
    } catch (_) {}
    _monthPageController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semesterProvider = Provider.of<SemesterProvider>(context);
    final subjectProvider = Provider.of<SubjectProvider>(context);
    final attendanceProvider = Provider.of<AttendanceProvider>(context);

    if (semesterProvider.semester == null) {
      if (widget.embedded) {
        return Container(
          padding: const EdgeInsets.all(12),
          child: const Text('Semester not set'),
        );
      }
      return const Scaffold(
        body: Center(child: Text('Semester not set')),
      );
    }

    if (widget.embedded) {
      return _buildEmbedded(context);
    }

    final tutorialController = Provider.of<TutorialController>(context, listen: false);
    tutorialController.registerKey('key_calendar_header', _calendarHeaderKey);
    tutorialController.registerKey('key_calendar_legend', _calendarLegendKey);
    tutorialController.registerKey('key_calendar_grid', _calendarGridKey);

    final startDate = semesterProvider.semester!.startDate;
    final endDate = semesterProvider.semester!.endDate;
    final startMonth = DateTime(startDate.year, startDate.month, 1);
    final endMonth = DateTime(endDate.year, endDate.month, 1);
    final selectedMonthOnly = DateTime(_selectedMonth.year, _selectedMonth.month, 1);

    if (selectedMonthOnly.isBefore(startMonth)) {
      _selectedMonth = startMonth;
    } else if (selectedMonthOnly.isAfter(endMonth)) {
      _selectedMonth = endMonth;
    }

    final rs = context.rs;

    final now = DateTime.now();
    final todayMonth = DateTime(now.year, now.month, 1);
    final targetTodayMonth = todayMonth.isBefore(startMonth)
        ? startMonth
        : (todayMonth.isAfter(endMonth) ? endMonth : todayMonth);
    final isShowingTodayMonth = _isSameMonthYear(_selectedMonth, targetTodayMonth);

    return TutorialOverlay(
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Attendance Calendar',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          elevation: 0,
          centerTitle: false,
          actions: [
            if (!semesterProvider.hasSemesterEnded)
              IconButton(
                icon: const Icon(Icons.date_range_rounded),
                tooltip: 'Apply status to date range',
                onPressed: () => _openRangeDialog(),
              ),
            if (!isShowingTodayMonth)
              IconButton(
                icon: const Icon(Icons.today_rounded),
                tooltip: 'Go to Today',
                onPressed: () => _goToToday(startDate, endDate),
              ),
          ],
        ),
        body: Column(
          children: [
            // Modern Month/Year Header Card with Today Shortcut
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: rs.width(16),
                vertical: rs.height(8),
              ),
              child: KeyedSubtree(
                key: _calendarHeaderKey,
                child: _buildHeaderCard(context, startDate, endDate),
              ),
            ),
            // Horizontal Chip Legend
            Padding(
              padding: EdgeInsets.symmetric(horizontal: rs.width(16)),
              child: KeyedSubtree(
                key: _calendarLegendKey,
                child: _buildLegend(),
              ),
            ),
            SizedBox(height: rs.height(12)),
            // Calendar Grid PageView
            Expanded(
              child: KeyedSubtree(
                key: _calendarGridKey,
                child: Builder(
                  builder: (context) {
                    final monthPages = _getMonthPages(startDate, endDate);
                    final selectedIndex = monthPages.indexWhere(
                      (month) => _isSameMonthYear(month, _selectedMonth),
                    );
                    final safeSelectedIndex = selectedIndex < 0 ? 0 : selectedIndex;
                    _monthPages = monthPages;

                    _monthPageController ??= PageController(
                      initialPage: safeSelectedIndex,
                    );

                    return PageView.builder(
                      controller: _monthPageController,
                      itemCount: monthPages.length,
                      onPageChanged: (index) {
                        setState(() {
                          _selectedMonth = monthPages[index];
                        });
                      },
                      itemBuilder: (context, index) {
                        final month = monthPages[index];
                        return SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          child: Padding(
                            padding: EdgeInsets.all(rs.scale(16)),
                            child: _buildCalendarGrid(
                              month,
                              startDate,
                              endDate,
                              subjectProvider.subjects,
                              attendanceProvider.attendanceRecords,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isSameMonthYear(DateTime first, DateTime second) {
    return first.year == second.year && first.month == second.month;
  }

  // ---------------------------------------------------------------------------
  // Embedded subject calendar
  // ---------------------------------------------------------------------------

  Widget _buildEmbedded(BuildContext context) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final semesterProvider = Provider.of<SemesterProvider>(context);
    final subjectProvider = Provider.of<SubjectProvider>(context);
    final attendanceProvider = Provider.of<AttendanceProvider>(context);
    final timeFormatProvider = Provider.of<TimeFormatProvider>(context);
    final semester = semesterProvider.semester!;
    final semesterEnded = semesterProvider.hasSemesterEnded;
    if (semesterEnded && _bunkMode != CalendarBunkMode.none) {
      // Archived semesters are view-only: drop any local simulation state.
      _bunkMode = CalendarBunkMode.none;
      _plannedBunkKeys.clear();
    }

    final subject = subjectProvider.subjects
        .cast<Subject?>()
        .firstWhere(
          (candidate) => candidate?.id == widget.subjectId,
          orElse: () => null,
        );

    if (subject == null) {
      return _buildEmbeddedNotice(
        context,
        icon: Icons.event_busy_rounded,
        message: 'Subject not available.',
      );
    }
    if (subject.schedule.isEmpty) {
      return _buildEmbeddedNotice(
        context,
        icon: Icons.event_busy_rounded,
        message: 'No schedule configured for this subject.',
      );
    }

    final now = DateTime.now();
    final evaluation = AttendanceCalculator.evaluateSubject(
      subject: subject,
      attendanceRecords: attendanceProvider.attendanceRecords,
      semester: semester,
      now: now,
      targetPercentage: 75,
      plannedBunkKeys: _plannedBunkKeys,
    );

    final startDate = DateTime(
      semester.startDate.year,
      semester.startDate.month,
      semester.startDate.day,
    );
    final endDate = DateTime(
      semester.endDate.year,
      semester.endDate.month,
      semester.endDate.day,
    );
    final startMonth = DateTime(startDate.year, startDate.month, 1);
    final endMonth = DateTime(endDate.year, endDate.month, 1);
    final selectedMonthOnly =
        DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    if (selectedMonthOnly.isBefore(startMonth)) {
      _selectedMonth = startMonth;
    } else if (selectedMonthOnly.isAfter(endMonth)) {
      _selectedMonth = endMonth;
    }
    final month = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    final firstDayOfMonth = DateTime(month.year, month.month, 1);
    final lastDayOfMonth = DateTime(month.year, month.month + 1, 0);
    final displayStart =
        firstDayOfMonth.isBefore(startDate) ? startDate : firstDayOfMonth;
    final displayEnd =
        lastDayOfMonth.isAfter(endDate) ? endDate : lastDayOfMonth;

    if (displayStart.isAfter(displayEnd)) {
      return _buildEmbeddedNotice(
        context,
        icon: Icons.event_busy_rounded,
        message: 'No calendar days in this semester.',
      );
    }

    if (_embeddedSelectedDate == null ||
        _embeddedSelectedDate!.isBefore(displayStart) ||
        _embeddedSelectedDate!.isAfter(displayEnd)) {
      _embeddedSelectedDate = _defaultEmbeddedSelectedDate(
        evaluation,
        displayStart,
        displayEnd,
        now,
      );
    }
    final selectedDate = _embeddedSelectedDate!;
    final selectedLectures = evaluation.lecturesOn(selectedDate);

    return Container(
      key: const ValueKey('subject-calendar-embedded'),
      padding: EdgeInsets.all(rs.scale(12)),
      decoration: BoxDecoration(
        color: isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.26)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(rs.scale(16)),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.16),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildEmbeddedMetrics(context, evaluation),
          if (semesterEnded) ...[
            SizedBox(height: rs.height(8)),
            _buildEmbeddedReadOnlyNote(context),
          ],
          SizedBox(height: rs.height(10)),
          _buildEmbeddedModeToggles(context, readOnly: semesterEnded),
          if (_bunkMode != CalendarBunkMode.none) ...[
            SizedBox(height: rs.height(8)),
            _buildEmbeddedModeSummary(context, evaluation),
          ],
          SizedBox(height: rs.height(8)),
          _buildEmbeddedLegend(context),
          SizedBox(height: rs.height(8)),
          _buildEmbeddedMonthHeader(
            context,
            month: month,
            startMonth: startMonth,
            endMonth: endMonth,
            startDate: startDate,
            endDate: endDate,
          ),
          SizedBox(height: rs.height(6)),
          _buildCalendarGrid(
            month,
            startDate,
            endDate,
            [subject],
            attendanceProvider.attendanceRecords,
            embedded: true,
            selectedDate: selectedDate,
            evaluation: evaluation,
            bunkMode: _bunkMode,
            onSelectDate: _selectEmbeddedDate,
          ),
          SizedBox(height: rs.height(8)),
          _buildEmbeddedSelectedDay(
            context,
            subject: subject,
            evaluation: evaluation,
            selectedDate: selectedDate,
            lectures: selectedLectures,
            attendanceProvider: attendanceProvider,
            timeFormatProvider: timeFormatProvider,
            readOnly: semesterEnded,
          ),
          SizedBox(height: rs.height(8)),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('calendar-apply-range-button'),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(rs.scale(12)),
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: rs.width(12),
                  vertical: rs.height(8),
                ),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: semesterEnded
                  ? null
                  : () => _openRangeDialog(
                        initialSubjectId: subject.id,
                        initialDate: selectedDate,
                        enforceSemesterEnded: true,
                      ),
              icon: Icon(Icons.date_range_rounded, size: rs.scale(16)),
              label: Text(
                'Apply to range',
                style: TextStyle(
                  fontSize: rs.font(12),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmbeddedNotice(
    BuildContext context, {
    required IconData icon,
    required String message,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.all(rs.scale(12)),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(rs.scale(14)),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: rs.scale(18),
            color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
          ),
          SizedBox(width: rs.width(8)),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: rs.font(12),
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmbeddedReadOnlyNote(BuildContext context) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textColor = _overlayTextColor(context, AttendanceOverlayColors.fixed);
    return Container(
      key: const ValueKey('calendar-read-only-note'),
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(8),
        vertical: rs.height(6),
      ),
      decoration: BoxDecoration(
        color: AttendanceOverlayColors.fixed.withValues(
          alpha: isDark ? 0.22 : 0.08,
        ),
        borderRadius: BorderRadius.circular(rs.scale(10)),
        border: Border.all(
          color: AttendanceOverlayColors.fixed.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: rs.scale(14),
            color: textColor,
          ),
          SizedBox(width: rs.width(5)),
          Expanded(
            child: Text(
              'Semester ended — read-only',
              style: TextStyle(
                fontSize: rs.font(11),
                fontWeight: FontWeight.w700,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  DateTime _defaultEmbeddedSelectedDate(
    AttendanceEvaluation evaluation,
    DateTime displayStart,
    DateTime displayEnd,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    if (!today.isBefore(displayStart) && !today.isAfter(displayEnd)) {
      return today;
    }
    var date = displayStart;
    while (!date.isAfter(displayEnd)) {
      if (evaluation.lecturesOn(date).isNotEmpty) {
        return date;
      }
      date = DateTime(date.year, date.month, date.day + 1);
    }
    return displayStart;
  }

  void _selectEmbeddedDate(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    if (_embeddedSelectedDate != null &&
        CalendarUtils.isSameDay(_embeddedSelectedDate!, normalized)) {
      return;
    }
    setState(() {
      _embeddedSelectedDate = normalized;
    });
  }

  void _changeEmbeddedMonth(
    int delta,
    DateTime startMonth,
    DateTime endMonth,
  ) {
    final current = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    var target = DateTime(current.year, current.month + delta, 1);
    if (target.isBefore(startMonth)) target = startMonth;
    if (target.isAfter(endMonth)) target = endMonth;
    if (_isSameMonthYear(target, current)) return;
    setState(() {
      _selectedMonth = target;
      _embeddedSelectedDate = null;
    });
  }

  void _goToTodayEmbedded(DateTime startDate, DateTime endDate) {
    final now = DateTime.now();
    final todayMonth = DateTime(now.year, now.month, 1);
    final startMonth = DateTime(startDate.year, startDate.month, 1);
    final endMonth = DateTime(endDate.year, endDate.month, 1);
    var targetMonth = todayMonth;
    if (targetMonth.isBefore(startMonth)) targetMonth = startMonth;
    if (targetMonth.isAfter(endMonth)) targetMonth = endMonth;
    setState(() {
      _selectedMonth = targetMonth;
      _embeddedSelectedDate = null;
    });
  }

  void _setBunkMode(CalendarBunkMode mode) {
    if (mode == _bunkMode) return;
    if (Provider.of<SemesterProvider>(context, listen: false)
        .hasSemesterEnded) {
      return;
    }
    setState(() {
      _bunkMode = mode;
      if (mode != CalendarBunkMode.simulate) {
        _plannedBunkKeys.clear();
      }
    });
  }

  void _resetPlannedBunks() {
    if (_plannedBunkKeys.isEmpty) return;
    setState(() {
      _plannedBunkKeys.clear();
    });
  }

  void _togglePlannedBunk(String key) {
    if (Provider.of<SemesterProvider>(context, listen: false)
        .hasSemesterEnded) {
      return;
    }
    setState(() {
      if (!_plannedBunkKeys.add(key)) {
        _plannedBunkKeys.remove(key);
      }
    });
  }

  Widget _buildEmbeddedMetrics(
    BuildContext context,
    AttendanceEvaluation evaluation,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final summary = evaluation.summary;
    final hasHeld = summary.hasHeldLectures;
    final currentText = hasHeld
        ? 'Current: ${summary.currentPercentage.toStringAsFixed(1)}%'
        : 'Current: —';
    final currentColor = !hasHeld
        ? theme.colorScheme.onSurface.withValues(alpha: 0.72)
        : summary.atOrAboveTarget
            ? (isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32))
            : (isDark ? const Color(0xFFEF9A9A) : const Color(0xFFC62828));
    final warningColor = isDark
        ? const Color(0xFFEF9A9A)
        : const Color(0xFFC62828);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.analytics_outlined,
              size: rs.scale(16),
              color: theme.colorScheme.primary,
            ),
            SizedBox(width: rs.width(6)),
            Expanded(
              child: Text(
                'Attendance overview',
                style: TextStyle(
                  fontSize: rs.font(13),
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: rs.width(8),
                vertical: rs.height(3),
              ),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary
                    .withValues(alpha: isDark ? 0.22 : 0.1),
                borderRadius: BorderRadius.circular(rs.scale(10)),
              ),
              child: Text(
                '75% goal',
                style: TextStyle(
                  fontSize: rs.font(10),
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: rs.height(6)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                currentText,
                key: const ValueKey('calendar-current-percentage'),
                style: TextStyle(
                  fontSize: rs.font(20),
                  fontWeight: FontWeight.w800,
                  color: currentColor,
                ),
              ),
            ),
            if (hasHeld)
              Text(
                '${summary.held} held · ${summary.attended} attended',
                style: TextStyle(
                  fontSize: rs.font(10),
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              )
            else
              Text(
                'No lectures yet',
                style: TextStyle(
                  fontSize: rs.font(11),
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
          ],
        ),
        SizedBox(height: rs.height(6)),
        Wrap(
          spacing: rs.width(6),
          runSpacing: rs.height(6),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildEmbeddedMetricPill(
              context,
              'H/A: ${summary.held}/${summary.attended}',
              tooltip: 'Held / Attended lectures',
            ),
            _buildEmbeddedMetricPill(
              context,
              'R left: ${summary.remaining}',
              tooltip: 'Remaining unmarked future lectures',
            ),
          ],
        ),
        SizedBox(height: rs.height(6)),
        if (!summary.reachable) ...[
          Text(
            '75% not reachable — max ${summary.maxPercentage.toStringAsFixed(1)}%',
            key: const ValueKey('calendar-unreachable-message'),
            style: TextStyle(
              fontSize: rs.font(12),
              fontWeight: FontWeight.w800,
              color: warningColor,
            ),
          ),
          SizedBox(height: rs.height(2)),
          Text(
            'Contact your HOD.',
            style: TextStyle(
              fontSize: rs.font(12),
              fontWeight: FontWeight.w700,
              color: warningColor,
            ),
          ),
        ] else
          Text(
            'Need ${summary.needed} of ${summary.remaining} to reach 75%',
            key: const ValueKey('calendar-reachable-message'),
            style: TextStyle(
              fontSize: rs.font(12),
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.82),
            ),
          ),
      ],
    );
  }

  Widget _buildEmbeddedMetricPill(
    BuildContext context,
    String label, {
    String? tooltip,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(8),
        vertical: rs.height(4),
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: isDark ? 0.5 : 0.55,
        ),
        borderRadius: BorderRadius.circular(rs.scale(10)),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: rs.font(11),
          fontWeight: FontWeight.w700,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.86),
        ),
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip, child: pill);
  }

  Widget _buildEmbeddedModeToggles(
    BuildContext context, {
    bool readOnly = false,
  }) {
    final rs = context.rs;
    return Row(
      children: [
        Expanded(
          child: _buildEmbeddedToggleChip(
            context,
            mode: CalendarBunkMode.canBunk,
            label: 'Can bunk',
            icon: Icons.event_available_rounded,
            color: AttendanceOverlayColors.skippable,
            enabled: !readOnly,
          ),
        ),
        SizedBox(width: rs.width(8)),
        Expanded(
          child: _buildEmbeddedToggleChip(
            context,
            mode: CalendarBunkMode.simulate,
            label: 'Simulate bunk',
            icon: Icons.event_busy_rounded,
            color: AttendanceOverlayColors.plannedBunk,
            enabled: !readOnly,
          ),
        ),
      ],
    );
  }

  Widget _buildEmbeddedToggleChip(
    BuildContext context, {
    required CalendarBunkMode mode,
    required String label,
    required IconData icon,
    required Color color,
    bool enabled = true,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selected = _bunkMode == mode;
    final foreground = selected
        ? Colors.white
        : _overlayTextColor(context, color);

    final chip = Material(
      color: selected
          ? color
          : color.withValues(alpha: isDark ? 0.16 : 0.08),
      borderRadius: BorderRadius.circular(rs.scale(12)),
      child: InkWell(
        key: ValueKey('calendar-toggle-${mode.name}'),
        borderRadius: BorderRadius.circular(rs.scale(12)),
        onTap: enabled
            ? () => _setBunkMode(selected ? CalendarBunkMode.none : mode)
            : null,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: rs.width(8),
            vertical: rs.height(8),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(rs.scale(12)),
            border: Border.all(
              color: color.withValues(alpha: selected ? 1 : 0.35),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? Icons.check_circle_rounded : icon,
                size: rs.scale(15),
                color: foreground,
              ),
              SizedBox(width: rs.width(4)),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: rs.font(12),
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (enabled) return chip;
    return Tooltip(
      message: 'Semester ended — read-only',
      child: Opacity(opacity: 0.55, child: chip),
    );
  }

  Widget _buildEmbeddedModeSummary(
    BuildContext context,
    AttendanceEvaluation evaluation,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final smallStyle = TextStyle(
      fontSize: rs.font(10),
      fontWeight: FontWeight.w500,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
      height: 1.3,
    );

    if (_bunkMode == CalendarBunkMode.canBunk) {
      final plan = evaluation.canBunk;
      final green = _overlayTextColor(
        context,
        AttendanceOverlayColors.skippable,
      );
      return Container(
        key: const ValueKey('calendar-can-bunk-summary'),
        padding: EdgeInsets.all(rs.scale(10)),
        decoration: BoxDecoration(
          color: AttendanceOverlayColors.skippable.withValues(
            alpha: isDark ? 0.16 : 0.07,
          ),
          borderRadius: BorderRadius.circular(rs.scale(12)),
          border: Border.all(
            color: AttendanceOverlayColors.skippable.withValues(alpha: 0.35),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Can bunk plan',
                    style: TextStyle(
                      fontSize: rs.font(12),
                      fontWeight: FontWeight.w800,
                      color: green,
                    ),
                  ),
                ),
                Text(
                  'Projected: ${plan.projectedPercentage.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: rs.font(11),
                    fontWeight: FontWeight.w700,
                    color: green,
                  ),
                ),
              ],
            ),
            SizedBox(height: rs.height(5)),
            Wrap(
              spacing: rs.width(6),
              runSpacing: rs.height(5),
              children: [
                _buildOverlayCountChip(
                  context,
                  'Skippable: ${plan.skippableCount}',
                  AttendanceOverlayColors.skippable,
                ),
                _buildOverlayCountChip(
                  context,
                  'Must attend: ${plan.mustAttendCount}',
                  AttendanceOverlayColors.mustAttend,
                ),
              ],
            ),
            SizedBox(height: rs.height(5)),
            Text(
              'Skippable lectures can be skipped and you would still stay at or above the 75% goal. Highlighting only — nothing is saved.',
              style: smallStyle,
            ),
          ],
        ),
      );
    }

    final sim = evaluation.simulation;
    final recoveryPossible = sim.recoveryPossible;
    final statusColor = recoveryPossible
        ? (isDark ? const Color(0xFF81C784) : const Color(0xFF2E7D32))
        : (isDark ? const Color(0xFFEF9A9A) : const Color(0xFFC62828));
    final warningColor = isDark
        ? const Color(0xFFEF9A9A)
        : const Color(0xFFC62828);

    return Container(
      key: const ValueKey('calendar-simulate-summary'),
      padding: EdgeInsets.all(rs.scale(10)),
      decoration: BoxDecoration(
        color: AttendanceOverlayColors.plannedBunk.withValues(
          alpha: isDark ? 0.16 : 0.06,
        ),
        borderRadius: BorderRadius.circular(rs.scale(12)),
        border: Border.all(
          color: AttendanceOverlayColors.plannedBunk.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Simulated projection',
                  style: TextStyle(
                    fontSize: rs.font(12),
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              Text(
                'Projected: ${sim.projectedPercentage.toStringAsFixed(1)}%',
                key: const ValueKey('calendar-simulated-projection'),
                style: TextStyle(
                  fontSize: rs.font(12),
                  fontWeight: FontWeight.w800,
                  color: statusColor,
                ),
              ),
            ],
          ),
          SizedBox(height: rs.height(5)),
          Wrap(
            spacing: rs.width(6),
            runSpacing: rs.height(5),
            children: [
              _buildOverlayCountChip(
                context,
                'Projected attended/held: ${sim.projectedAttended}/${sim.projectedHeld}',
                AttendanceOverlayColors.plannedBunk,
              ),
              _buildOverlayCountChip(
                context,
                'Planned bunks: ${sim.plannedBunkCount}',
                AttendanceOverlayColors.plannedBunk,
              ),
              _buildOverlayCountChip(
                context,
                'Must attend: ${sim.mustAttendCount}',
                AttendanceOverlayColors.mustAttend,
              ),
              _buildOverlayCountChip(
                context,
                'Optional: ${sim.optionalCount}',
                AttendanceOverlayColors.optional,
              ),
            ],
          ),
          if (!recoveryPossible) ...[
            SizedBox(height: rs.height(6)),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(rs.scale(8)),
              decoration: BoxDecoration(
                color: const Color(0xFFC62828).withValues(
                  alpha: isDark ? 0.22 : 0.08,
                ),
                borderRadius: BorderRadius.circular(rs.scale(8)),
                border: Border.all(
                  color: const Color(0xFFC62828).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'Recovery impossible — even attending every remaining lecture, maximum attendance is ${sim.maxPercentage.toStringAsFixed(1)}%. Contact your HOD.',
                key: const ValueKey('calendar-recovery-impossible'),
                style: TextStyle(
                  fontSize: rs.font(11),
                  fontWeight: FontWeight.w700,
                  color: warningColor,
                  height: 1.35,
                ),
              ),
            ),
          ] else ...[
            SizedBox(height: rs.height(5)),
            Text(
              'Recovery possible — attend every must-attend lecture to stay at or above 75%.',
              style: TextStyle(
                fontSize: rs.font(10),
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ],
          SizedBox(height: rs.height(4)),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tap an unmarked future lecture below to plan a bunk. Nothing is saved.',
                  style: smallStyle,
                ),
              ),
              SizedBox(width: rs.width(4)),
              TextButton.icon(
                key: const ValueKey('calendar-reset-simulation'),
                onPressed: _resetPlannedBunks,
                icon: Icon(Icons.restart_alt_rounded, size: rs.scale(15)),
                label: Text(
                  'Reset',
                  style: TextStyle(
                    fontSize: rs.font(11),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.symmetric(
                    horizontal: rs.width(8),
                    vertical: rs.height(2),
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOverlayCountChip(
    BuildContext context,
    String label,
    Color color,
  ) {
    final rs = context.rs;
    final textColor = _overlayTextColor(context, color);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(6),
        vertical: rs.height(3),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(rs.scale(8)),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: rs.font(10),
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }

  Widget _buildEmbeddedLegend(BuildContext context) {
    final rs = context.rs;
    final children = <Widget>[
      for (final status in AttendanceStatusStyles.legendStatuses)
        _buildEmbeddedLegendDot(context, status.shortLabel, status.color),
      if (_bunkMode == CalendarBunkMode.canBunk) ...[
        _buildEmbeddedLegendDot(
          context,
          'Skippable',
          AttendanceOverlayColors.skippable,
        ),
        _buildEmbeddedLegendDot(
          context,
          'Must attend',
          AttendanceOverlayColors.mustAttend,
        ),
        _buildEmbeddedLegendDot(
          context,
          'Fixed',
          AttendanceOverlayColors.fixed,
        ),
      ],
      if (_bunkMode == CalendarBunkMode.simulate) ...[
        _buildEmbeddedLegendDot(
          context,
          'Planned bunk',
          AttendanceOverlayColors.plannedBunk,
        ),
        _buildEmbeddedLegendDot(
          context,
          'Must attend',
          AttendanceOverlayColors.mustAttend,
        ),
        _buildEmbeddedLegendDot(
          context,
          'Optional',
          AttendanceOverlayColors.optional,
        ),
        _buildEmbeddedLegendDot(
          context,
          'Fixed',
          AttendanceOverlayColors.fixed,
        ),
      ],
    ];
    return Wrap(
      spacing: rs.width(8),
      runSpacing: rs.height(5),
      children: children,
    );
  }

  Widget _buildEmbeddedLegendDot(
    BuildContext context,
    String label,
    Color color,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: rs.scale(8),
          height: rs.scale(8),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: rs.width(3)),
        Text(
          label,
          style: TextStyle(
            fontSize: rs.font(10),
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
          ),
        ),
      ],
    );
  }

  Widget _buildEmbeddedMonthHeader(
    BuildContext context, {
    required DateTime month,
    required DateTime startMonth,
    required DateTime endMonth,
    required DateTime startDate,
    required DateTime endDate,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final atStart = _isSameMonthYear(month, startMonth);
    final atEnd = _isSameMonthYear(month, endMonth);
    final iconButtonStyle = IconButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      minimumSize: Size(rs.scale(34), rs.scale(34)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Row(
      children: [
        IconButton(
          key: const ValueKey('calendar-prev-month'),
          tooltip: 'Previous month',
          style: iconButtonStyle,
          icon: Icon(Icons.chevron_left_rounded, size: rs.scale(22)),
          onPressed: atStart
              ? null
              : () => _changeEmbeddedMonth(-1, startMonth, endMonth),
        ),
        Expanded(
          child: Text(
            '${_getMonthName(month.month)} ${month.year}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: rs.font(15),
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('calendar-next-month'),
          tooltip: 'Next month',
          style: iconButtonStyle,
          icon: Icon(Icons.chevron_right_rounded, size: rs.scale(22)),
          onPressed: atEnd
              ? null
              : () => _changeEmbeddedMonth(1, startMonth, endMonth),
        ),
        IconButton(
          key: const ValueKey('calendar-today'),
          tooltip: 'Go to Today',
          style: iconButtonStyle,
          icon: Icon(Icons.today_rounded, size: rs.scale(18)),
          onPressed: () => _goToTodayEmbedded(startDate, endDate),
        ),
      ],
    );
  }

  Widget _buildEmbeddedSelectedDay(
    BuildContext context, {
    required Subject subject,
    required AttendanceEvaluation evaluation,
    required DateTime selectedDate,
    required List<AttendanceLecture> lectures,
    required AttendanceProvider attendanceProvider,
    required TimeFormatProvider timeFormatProvider,
    bool readOnly = false,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isToday = CalendarUtils.isSameDay(selectedDate, DateTime.now());
    final dateLabel = _formatDate(selectedDate);

    return Column(
      key: const ValueKey('calendar-selected-day'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.event_note_rounded,
              size: rs.scale(15),
              color: theme.colorScheme.primary,
            ),
            SizedBox(width: rs.width(5)),
            Expanded(
              child: Text(
                isToday ? 'Today · $dateLabel' : dateLabel,
                style: TextStyle(
                  fontSize: rs.font(12),
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (lectures.isNotEmpty)
              Text(
                '${lectures.length} lecture${lectures.length == 1 ? '' : 's'}',
                style: TextStyle(
                  fontSize: rs.font(10),
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
          ],
        ),
        SizedBox(height: rs.height(6)),
        if (lectures.isEmpty)
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: rs.width(10),
              vertical: rs.height(8),
            ),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: isDark ? 0.3 : 0.4,
              ),
              borderRadius: BorderRadius.circular(rs.scale(10)),
            ),
            child: Text(
              'No lectures on this day.',
              key: const ValueKey('calendar-empty-selected-day'),
              style: TextStyle(
                fontSize: rs.font(11),
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
          )
        else
          ...lectures.map(
            (lecture) => _buildEmbeddedLectureRow(
              context,
              subject: subject,
              lecture: lecture,
              evaluation: evaluation,
              attendanceProvider: attendanceProvider,
              timeFormatProvider: timeFormatProvider,
              readOnly: readOnly,
            ),
          ),
      ],
    );
  }

  Widget _buildEmbeddedLectureRow(
    BuildContext context, {
    required Subject subject,
    required AttendanceLecture lecture,
    required AttendanceEvaluation evaluation,
    required AttendanceProvider attendanceProvider,
    required TimeFormatProvider timeFormatProvider,
    bool readOnly = false,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final color = _embeddedLectureColor(context, lecture, evaluation, _bunkMode);
    final timeSlot = lecture.slot;
    final room = subject.getEffectiveRoom(timeSlot);
    final block = subject.getEffectiveBlock(timeSlot);
    final locSuffix = room != null && room.isNotEmpty
        ? ' • $room${block != null && block.isNotEmpty ? ' ($block)' : ''}'
        : '';
    final timeText = '${timeSlot.formatTimeRange(timeFormatProvider.timeFormat)}$locSuffix';
    final canTogglePlan = !readOnly &&
        _bunkMode == CalendarBunkMode.simulate &&
        lecture.isUnmarkedFuture;
    final isPlanned = _plannedBunkKeys.contains(lecture.key);
    final roleBadge = _embeddedRoleBadge(context, lecture, evaluation, _bunkMode);
    final isLocked = CalendarUtils.isLockedByManualOverride(subject, lecture.date);
    final isAutoSunday =
        lecture.status == AttendanceStatus.sunday && !lecture.isExplicit;

    return Container(
      key: ValueKey('calendar-lecture-${lecture.key}'),
      margin: EdgeInsets.only(bottom: rs.height(6)),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.06),
        borderRadius: BorderRadius.circular(rs.scale(10)),
        border: Border.all(
          color: color.withValues(alpha: 0.42),
          width: isPlanned ? 1.5 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(rs.scale(10)),
          onTap: canTogglePlan ? () => _togglePlannedBunk(lecture.key) : null,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: rs.width(8),
              vertical: rs.height(7),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: rs.scale(4),
                  height: rs.scale(36),
                  margin: EdgeInsets.only(top: rs.height(2)),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(rs.scale(2)),
                  ),
                ),
                SizedBox(width: rs.width(7)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.access_time_rounded,
                            size: rs.scale(12),
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.6),
                          ),
                          SizedBox(width: rs.width(3)),
                          Flexible(
                            child: Text(
                              timeText,
                              style: TextStyle(
                                fontSize: rs.font(11),
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          if (timeSlot.isExtra) ...[
                            SizedBox(width: rs.width(4)),
                            const ExtraClassBadge(),
                          ],
                        ],
                      ),
                      SizedBox(height: rs.height(5)),
                      Wrap(
                        spacing: rs.width(5),
                        runSpacing: rs.height(4),
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AttendanceStatusChip(
                            key: ValueKey('calendar-status-chip-${lecture.key}'),
                            status: lecture.status,
                            isAuto: isAutoSunday,
                            enabled: !readOnly,
                            onTap: isLocked
                                ? () {}
                                : () => _pickStatusForEmbeddedLecture(
                                      context,
                                      subject: subject,
                                      lecture: lecture,
                                      attendanceProvider: attendanceProvider,
                                      timeFormatProvider: timeFormatProvider,
                                    ),
                          ),
                          ?roleBadge,
                          if (isLocked)
                            _buildRoleBadge(
                              context,
                              label: 'Locked',
                              color: AttendanceOverlayColors.fixed,
                              icon: Icons.lock_outline,
                            ),
                        ],
                      ),
                      if (canTogglePlan) ...[
                        SizedBox(height: rs.height(3)),
                        Text(
                          isPlanned
                              ? 'Planned bunk · tap to undo'
                              : 'Tap to plan a bunk',
                          style: TextStyle(
                            fontSize: rs.font(9.5),
                            fontWeight: FontWeight.w600,
                            color: _overlayTextColor(
                              context,
                              isPlanned
                                  ? AttendanceOverlayColors.plannedBunk
                                  : AttendanceOverlayColors.optional,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (canTogglePlan) ...[
                  SizedBox(width: rs.width(4)),
                  Icon(
                    isPlanned
                        ? Icons.check_circle_rounded
                        : Icons.add_circle_outline_rounded,
                    size: rs.scale(19),
                    color: _overlayTextColor(
                      context,
                      isPlanned
                          ? AttendanceOverlayColors.plannedBunk
                          : AttendanceOverlayColors.optional,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickStatusForEmbeddedLecture(
    BuildContext context, {
    required Subject subject,
    required AttendanceLecture lecture,
    required AttendanceProvider attendanceProvider,
    required TimeFormatProvider timeFormatProvider,
  }) async {
    if (Provider.of<SemesterProvider>(context, listen: false)
        .hasSemesterEnded) {
      return;
    }
    final choice = await showAttendanceStatusPicker(
      context,
      currentStatus: lecture.status,
      title: subject.name,
      subtitle:
          '${_formatShortDate(lecture.date)} · ${lecture.slot.formatTimeRange(timeFormatProvider.timeFormat)}',
    );
    if (choice == null || !mounted) return;
    await _applyStatusChoice(
      subject: subject,
      date: lecture.date,
      slotKey: lecture.slotKey,
      choice: choice,
      attendanceProvider: attendanceProvider,
      lectureKey: lecture.key,
    );
  }

  Future<void> _applyStatusChoice({
    required Subject subject,
    required DateTime date,
    required String slotKey,
    required AttendanceStatusChoice choice,
    required AttendanceProvider attendanceProvider,
    String? lectureKey,
  }) async {
    if (!mounted) return;
    if (Provider.of<SemesterProvider>(context, listen: false)
        .hasSemesterEnded) {
      return;
    }
    final normalizedDate = DateTime(date.year, date.month, date.day);
    if (choice.isClear) {
      await attendanceProvider.deleteRecordForSubjectOnDate(
        subject.id,
        normalizedDate,
        slotKey: slotKey,
      );
    } else {
      await attendanceProvider.markAttendance(
        subject.id,
        normalizedDate,
        choice.status!,
        slotKey: slotKey,
      );
    }
    if (lectureKey != null) {
      _plannedBunkKeys.remove(lectureKey);
    }
    if (mounted) {
      setState(() {});
    }
  }

  Widget _buildEmbeddedDayCell(
    BuildContext context,
    CalendarDayInfo dayInfo,
    AttendanceEvaluation evaluation,
    DateTime? selectedDate,
    CalendarBunkMode bunkMode,
    ValueChanged<DateTime>? onSelectDate,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final date = dayInfo.date;
    final lectures = evaluation.lecturesOn(date);
    final isSelected =
        selectedDate != null && CalendarUtils.isSameDay(selectedDate, date);
    final isToday = CalendarUtils.isSameDay(date, DateTime.now());
    final hasLectures = lectures.isNotEmpty;
    final primary = theme.colorScheme.primary;
    final dayNumberColor = isSelected
        ? primary
        : theme.colorScheme.onSurface.withValues(alpha: hasLectures ? 0.9 : 0.55);

    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '${date.day} ${_getMonthName(date.month)} ${date.year}, ${CalendarUtils.getStateLabel(dayInfo.state)}',
      child: GestureDetector(
        key: ValueKey('calendar-day-${AttendanceCalculator.dateKey(date)}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onSelectDate?.call(date);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(
            horizontal: rs.width(1.5),
            vertical: rs.height(3),
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? primary.withValues(alpha: isDark ? 0.30 : 0.14)
                : (hasLectures
                    ? (isDark
                        ? theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.32)
                        : theme.colorScheme.surface)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(rs.scale(9)),
            border: Border.all(
              color: isSelected
                  ? primary
                  : isToday
                      ? primary.withValues(alpha: 0.55)
                      : theme.dividerColor.withValues(
                          alpha: hasLectures ? 0.22 : 0.06,
                        ),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: rs.font(11),
                      fontWeight: isSelected || isToday
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: dayNumberColor,
                      height: 1.1,
                    ),
                  ),
                  if (hasLectures) ...[
                    SizedBox(height: rs.height(2)),
                    for (final lecture in lectures)
                      _buildEmbeddedCellLecture(
                        context,
                        lecture,
                        evaluation,
                        bunkMode,
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmbeddedCellLecture(
    BuildContext context,
    AttendanceLecture lecture,
    AttendanceEvaluation evaluation,
    CalendarBunkMode bunkMode,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final color = _embeddedLectureColor(context, lecture, evaluation, bunkMode);
    final startLabel =
        '${lecture.start.hour.toString().padLeft(2, '0')}:${lecture.start.minute.toString().padLeft(2, '0')}';

    return Container(
      key: ValueKey('calendar-cell-lecture-${lecture.key}'),
      margin: EdgeInsets.only(top: rs.height(2)),
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(3),
        vertical: rs.height(1.5),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.38 : 0.16),
        borderRadius: BorderRadius.circular(rs.scale(4)),
        border: Border.all(color: color.withValues(alpha: 0.65), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: rs.scale(5),
            height: rs.scale(5),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: rs.width(2.5)),
          Text(
            startLabel,
            style: TextStyle(
              fontSize: rs.font(8),
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : Colors.black87,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }

  Color _embeddedLectureColor(
    BuildContext context,
    AttendanceLecture lecture,
    AttendanceEvaluation evaluation,
    CalendarBunkMode mode,
  ) {
    if (lecture.isExcluded) {
      return lecture.status?.color ??
          AttendanceStatusStyles.of(AttendanceStatus.sunday).color;
    }
    if (mode == CalendarBunkMode.canBunk) {
      final role = evaluation.canBunk.roles[lecture.key];
      switch (role) {
        case LecturePlanRole.skippable:
          return AttendanceOverlayColors.skippable;
        case LecturePlanRole.mustAttend:
          return AttendanceOverlayColors.mustAttend;
        case LecturePlanRole.fixedPresent:
        case LecturePlanRole.fixedAbsent:
          return _statusOrUnmarkedColor(lecture);
        default:
          break;
      }
    } else if (mode == CalendarBunkMode.simulate) {
      final role = evaluation.simulation.roles[lecture.key];
      switch (role) {
        case LectureSimulationRole.plannedBunk:
          return AttendanceOverlayColors.plannedBunk;
        case LectureSimulationRole.mustAttend:
          return AttendanceOverlayColors.mustAttend;
        case LectureSimulationRole.optional:
          return AttendanceOverlayColors.optional;
        case LectureSimulationRole.fixedPresent:
        case LectureSimulationRole.fixedAbsent:
          return _statusOrUnmarkedColor(lecture);
        default:
          break;
      }
    }
    return _statusOrUnmarkedColor(lecture);
  }

  Color _statusOrUnmarkedColor(AttendanceLecture lecture) {
    if (lecture.status != null) return lecture.status!.color;
    if (lecture.isFuture) {
      return CalendarUtils.getStateColor(DayState.futureClasses);
    }
    return CalendarUtils.getStateColor(DayState.classesNotMarked);
  }

  Widget? _embeddedRoleBadge(
    BuildContext context,
    AttendanceLecture lecture,
    AttendanceEvaluation evaluation,
    CalendarBunkMode mode,
  ) {
    if (lecture.isExcluded) return null;
    if (mode == CalendarBunkMode.canBunk) {
      final role = evaluation.canBunk.roles[lecture.key];
      switch (role) {
        case LecturePlanRole.skippable:
          return _buildRoleBadge(
            context,
            label: 'Skippable',
            color: AttendanceOverlayColors.skippable,
            icon: Icons.event_available_rounded,
          );
        case LecturePlanRole.mustAttend:
          return _buildRoleBadge(
            context,
            label: 'Must attend',
            color: AttendanceOverlayColors.mustAttend,
            icon: Icons.priority_high_rounded,
          );
        case LecturePlanRole.fixedPresent:
          return _buildRoleBadge(
            context,
            label: 'Fixed present',
            color: AttendanceOverlayColors.fixed,
            icon: Icons.lock_clock_rounded,
          );
        case LecturePlanRole.fixedAbsent:
          return _buildRoleBadge(
            context,
            label: 'Fixed absent',
            color: AttendanceOverlayColors.fixed,
            icon: Icons.lock_clock_rounded,
          );
        default:
          return null;
      }
    }
    if (mode == CalendarBunkMode.simulate) {
      final role = evaluation.simulation.roles[lecture.key];
      switch (role) {
        case LectureSimulationRole.plannedBunk:
          return _buildRoleBadge(
            context,
            label: 'Planned bunk',
            color: AttendanceOverlayColors.plannedBunk,
            icon: Icons.event_busy_rounded,
          );
        case LectureSimulationRole.mustAttend:
          return _buildRoleBadge(
            context,
            label: 'Must attend',
            color: AttendanceOverlayColors.mustAttend,
            icon: Icons.priority_high_rounded,
          );
        case LectureSimulationRole.optional:
          return _buildRoleBadge(
            context,
            label: 'Optional',
            color: AttendanceOverlayColors.optional,
            icon: Icons.remove_circle_outline_rounded,
          );
        case LectureSimulationRole.fixedPresent:
          return _buildRoleBadge(
            context,
            label: 'Fixed present',
            color: AttendanceOverlayColors.fixed,
            icon: Icons.lock_clock_rounded,
          );
        case LectureSimulationRole.fixedAbsent:
          return _buildRoleBadge(
            context,
            label: 'Fixed absent',
            color: AttendanceOverlayColors.fixed,
            icon: Icons.lock_clock_rounded,
          );
        default:
          return null;
      }
    }
    return null;
  }

  Widget _buildRoleBadge(
    BuildContext context, {
    required String label,
    required Color color,
    required IconData icon,
  }) {
    final rs = context.rs;
    final textColor = _overlayTextColor(context, color);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(6),
        vertical: rs.height(3),
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(rs.scale(8)),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: rs.scale(10), color: textColor),
          SizedBox(width: rs.width(3)),
          Text(
            label,
            style: TextStyle(
              fontSize: rs.font(9.5),
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Color _overlayTextColor(BuildContext context, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? Color.lerp(color, Colors.white, 0.45)! : color;
  }

  Future<void> _openRangeDialog({
    String? initialSubjectId,
    DateTime? initialDate,
    bool enforceSemesterEnded = true,
  }) async {
    final subjectProvider = Provider.of<SubjectProvider>(context, listen: false);
    final semesterProvider =
        Provider.of<SemesterProvider>(context, listen: false);
    final semester = semesterProvider.semester;
    if (semester == null) return;
    if (enforceSemesterEnded && semesterProvider.hasSemesterEnded) return;

    final startDate = DateTime(
      semester.startDate.year,
      semester.startDate.month,
      semester.startDate.day,
    );
    final endDate = DateTime(
      semester.endDate.year,
      semester.endDate.month,
      semester.endDate.day,
    );
    final now = DateTime.now();
    var initial = initialDate == null
        ? DateTime(now.year, now.month, now.day)
        : DateTime(initialDate.year, initialDate.month, initialDate.day);
    if (initial.isBefore(startDate)) {
      initial = startDate;
    } else if (initial.isAfter(endDate)) {
      initial = endDate;
    }

    final request = await showAttendanceRangeDialog(
      context,
      initialStartDate: initial,
      initialEndDate: initial,
      semesterStartDate: startDate,
      semesterEndDate: endDate,
      subjects: subjectProvider.subjects,
      initialSubjectId: initialSubjectId,
    );
    if (request == null || !mounted) return;

    final written = await subjectProvider.applyAttendanceStatusToRange(
      startDate: request.startDate,
      endDate: request.endDate,
      status: request.status,
      subjectId: request.subjectId,
    );
    if (!mounted) return;

    String scopeLabel;
    if (request.subjectId == null) {
      scopeLabel = 'all subjects';
    } else {
      final scoped = subjectProvider.subjects.cast<Subject?>().firstWhere(
            (subject) => subject?.id == request.subjectId,
            orElse: () => null,
          );
      scopeLabel = scoped?.name ?? 'the selected subject';
    }
    final message = written == 0
        ? 'No scheduled lectures found for $scopeLabel in that range.'
        : 'Applied ${request.status.label} to $written lecture${written == 1 ? '' : 's'} ($scopeLabel).';
    _showCalendarSnackBar(context, message);
  }

  void _showCalendarSnackBar(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showReplacingSnackBar(SnackBar(content: Text(message)));
  }

  void _goToNextMonth(DateTime endDate) {
    if (_isSameMonthYear(_selectedMonth, endDate) ||
        _monthPageController == null ||
        _monthPages.isEmpty) {
      return;
    }

    final currentIndex = _monthPages.indexWhere(
      (month) => _isSameMonthYear(month, _selectedMonth),
    );
    final targetIndex = currentIndex + 1;

    if (currentIndex >= 0 && targetIndex < _monthPages.length) {
      _monthPageController!.animateToPage(
        targetIndex,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _goToPreviousMonth(DateTime startDate) {
    if (_isSameMonthYear(_selectedMonth, startDate) ||
        _monthPageController == null ||
        _monthPages.isEmpty) {
      return;
    }

    final currentIndex = _monthPages.indexWhere(
      (month) => _isSameMonthYear(month, _selectedMonth),
    );
    final targetIndex = currentIndex - 1;

    if (currentIndex >= 0 && targetIndex >= 0) {
      _monthPageController!.animateToPage(
        targetIndex,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _goToToday(DateTime startDate, DateTime endDate) {
    final now = DateTime.now();
    final todayMonth = DateTime(now.year, now.month, 1);
    final startMonth = DateTime(startDate.year, startDate.month, 1);
    final endMonth = DateTime(endDate.year, endDate.month, 1);

    DateTime targetMonth = todayMonth;
    if (targetMonth.isBefore(startMonth)) targetMonth = startMonth;
    if (targetMonth.isAfter(endMonth)) targetMonth = endMonth;

    if (_monthPageController != null && _monthPages.isNotEmpty) {
      final targetIndex = _monthPages.indexWhere(
        (month) => _isSameMonthYear(month, targetMonth),
      );
      if (targetIndex >= 0) {
        _monthPageController!.animateToPage(
          targetIndex,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOutCubic,
        );
      }
    }
  }

  List<DateTime> _getMonthPages(DateTime startDate, DateTime endDate) {
    final months = <DateTime>[];
    var current = DateTime(startDate.year, startDate.month, 1);
    final last = DateTime(endDate.year, endDate.month, 1);

    while (!current.isAfter(last)) {
      months.add(current);
      current = DateTime(current.year, current.month + 1, 1);
    }

    return months;
  }

  Widget _buildHeaderCard(
    BuildContext context,
    DateTime startDate,
    DateTime endDate,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(12),
        vertical: rs.height(8),
      ),
      decoration: BoxDecoration(
        color: isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(rs.scale(16)),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: rs.scale(8),
            offset: Offset(0, rs.scale(2)),
          ),
        ],
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            iconSize: rs.scale(26),
            onPressed: _isSameMonthYear(_selectedMonth, startDate)
                ? null
                : () => _goToPreviousMonth(startDate),
          ),
          Expanded(
            child: Text(
              '${_getMonthName(_selectedMonth.month)} ${_selectedMonth.year}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: rs.font(18),
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            iconSize: rs.scale(26),
            onPressed: _isSameMonthYear(_selectedMonth, endDate)
                ? null
                : () => _goToNextMonth(endDate),
          ),
        ],
      ),
    );
  }

  Widget _buildLegend() {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final legendItems = [
      (DayState.attendedFullDay, 'Attended'),
      (DayState.bunkedFullDay, 'Bunked'),
      (DayState.plannedLeave, 'Planned Leave'),
      (DayState.locked, 'Locked'),
      (DayState.classesNotMarked, 'Not Marked'),
      (DayState.classesMarked, 'Mixed'),
      (DayState.holiday, 'Holiday'),
      (DayState.preparationLeave, 'Prep Leave'),
      (DayState.midSemesterExam, 'Mid-Sem'),
      (DayState.endSemesterExam, 'End-Sem'),
      (DayState.labPoeExam, 'Lab PoE'),
      (DayState.sunday, 'Sunday'),
      (DayState.futureClasses, 'Upcoming'),
      (DayState.noClasses, 'No Classes'),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: rs.width(10),
        vertical: rs.height(8),
      ),
      decoration: BoxDecoration(
        color: isDark
            ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3)
            : theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(rs.scale(14)),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        children: [
          Wrap(
            spacing: rs.width(6),
            runSpacing: rs.height(6),
            alignment: WrapAlignment.center,
            children: legendItems
                .map((item) => _buildLegendItem(item.$1, item.$2))
                .toList(),
          ),
          if (_selectedStateFilter != null) ...[
            SizedBox(height: rs.height(6)),
            InkWell(
              onTap: () {
                setState(() {
                  _selectedStateFilter = null;
                });
              },
              borderRadius: BorderRadius.circular(rs.scale(10)),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: rs.width(6),
                  vertical: rs.height(2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.clear_rounded,
                      size: rs.scale(12),
                      color: theme.colorScheme.primary,
                    ),
                    SizedBox(width: rs.width(2)),
                    Text(
                      'Clear Filter',
                      style: TextStyle(
                        fontSize: rs.font(11),
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLegendItem(DayState state, String label) {
    final rs = context.rs;
    final color = CalendarUtils.getStateColor(state);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final isSelected = _selectedStateFilter == state;
    final isAnyFilterActive = _selectedStateFilter != null;

    return Tooltip(
      message: isSelected ? 'Tap to clear filter' : 'Filter by ${CalendarUtils.getStateLabel(state)}',
      child: GestureDetector(
        onTap: () {
          setState(() {
            if (_selectedStateFilter == state) {
              _selectedStateFilter = null;
            } else {
              _selectedStateFilter = state;
            }
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(
            horizontal: rs.width(8),
            vertical: rs.height(4),
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? color
                : isAnyFilterActive
                    ? color.withValues(alpha: isDark ? 0.08 : 0.05)
                    : color.withValues(alpha: isDark ? 0.2 : 0.12),
            borderRadius: BorderRadius.circular(rs.scale(12)),
            border: Border.all(
              color: isSelected
                  ? Colors.white
                  : color.withValues(alpha: isAnyFilterActive ? 0.2 : 0.35),
              width: isSelected ? 2 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.4),
                      blurRadius: rs.scale(6),
                      offset: Offset(0, rs.scale(2)),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: rs.scale(14),
                height: rs.scale(14),
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : color,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isSelected ? Icons.check_rounded : CalendarUtils.getStateIcon(state),
                  size: rs.scale(9),
                  color: isSelected ? color : Colors.white,
                ),
              ),
              SizedBox(width: rs.width(4)),
              Text(
                label,
                style: TextStyle(
                  fontSize: rs.font(11),
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                  color: isSelected
                      ? Colors.white
                      : isAnyFilterActive
                          ? (isDark ? Colors.white38 : Colors.black38)
                          : (isDark ? Colors.white.withValues(alpha: 0.85) : Colors.black87),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCalendarGrid(
    DateTime month,
    DateTime startDate,
    DateTime endDate,
    List<Subject> subjects,
    List<Attendance> attendanceRecords,
    {
    bool embedded = false,
    DateTime? selectedDate,
    AttendanceEvaluation? evaluation,
    CalendarBunkMode bunkMode = CalendarBunkMode.none,
    ValueChanged<DateTime>? onSelectDate,
  }) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final firstDayOfMonth = DateTime(month.year, month.month, 1);
    final lastDayOfMonth = DateTime(month.year, month.month + 1, 0);

    final displayStartDate = firstDayOfMonth.isBefore(startDate)
        ? startDate
        : firstDayOfMonth;
    final displayEndDate =
        lastDayOfMonth.isAfter(endDate) ? endDate : lastDayOfMonth;

    final int daysInMonth = displayEndDate.difference(displayStartDate).inDays + 1;
    final int firstWeekday = displayStartDate.weekday;

    final Map<DateTime, List<Attendance>> indexedRecords = {};
    for (final record in attendanceRecords) {
      final normalizedDate = DateTime(record.date.year, record.date.month, record.date.day);
      indexedRecords.putIfAbsent(normalizedDate, () => []).add(record);
    }

    return Column(
      children: [
        // Styled Weekday Headers
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
              .map((day) {
                final isWeekend = day == 'Sat' || day == 'Sun';
                return Expanded(
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      vertical: embedded ? rs.height(2) : rs.height(6),
                    ),
                    child: Text(
                      day,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: rs.font(embedded ? 10 : 12),
                        color: isWeekend
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                );
              })
              .toList(),
        ),
        SizedBox(height: embedded ? rs.height(3) : rs.height(8)),
        // Calendar grid day cells
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: embedded ? rs.height(5) : rs.height(8),
            crossAxisSpacing: embedded ? rs.width(4) : rs.width(8),
            childAspectRatio: embedded ? 0.78 : 1.0,
          ),
          itemCount: (firstWeekday - 1) + daysInMonth,
          itemBuilder: (context, index) {
            if (index < firstWeekday - 1) {
              return const SizedBox.shrink();
            }

            final dayOffset = index - (firstWeekday - 1);
            final date = displayStartDate.add(Duration(days: dayOffset));

            final dayInfo = CalendarUtils.getDayState(
              date: date,
              subjects: subjects,
              attendanceRecords: attendanceRecords,
              indexedRecords: indexedRecords,
              plannedLeaves: _plannedLeaves,
            );

            if (embedded && evaluation != null) {
              return _buildEmbeddedDayCell(
                context,
                dayInfo,
                evaluation,
                selectedDate,
                bunkMode,
                onSelectDate,
              );
            }
            return _buildDayCell(context, dayInfo);
          },
        ),
      ],
    );
  }

  Widget _buildDayCell(BuildContext context, CalendarDayInfo dayInfo) {
    final rs = context.rs;
    final now = DateTime.now();
    final isToday = CalendarUtils.isSameDay(dayInfo.date, now);
    final isPressed = _pressedDate != null && CalendarUtils.isSameDay(_pressedDate!, dayInfo.date);

    final matchesFilter = _selectedStateFilter == null || dayInfo.state == _selectedStateFilter;

    final baseColor = CalendarUtils.getStateColor(dayInfo.state);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final displayColor = isPressed
        ? _darkenColor(baseColor)
        : matchesFilter
            ? baseColor
            : (isDark
                ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.2)
                : Colors.grey[200]!);

    final textColor = matchesFilter
        ? Colors.white
        : (isDark ? Colors.white24 : Colors.black26);

    final iconColor = matchesFilter
        ? Colors.white.withValues(alpha: 0.9)
        : (isDark ? Colors.white12 : Colors.black12);

    return GestureDetector(
      key: ValueKey('calendar-day-${AttendanceCalculator.dateKey(dayInfo.date)}'),
      onTapDown: (_) {
        HapticFeedback.vibrate();
        setState(() {
          _pressedDate = dayInfo.date;
        });
      },
      onTapUp: (_) {
        setState(() {
          _pressedDate = null;
        });
        _showDayDetailsDialog(context, dayInfo);
      },
      onTapCancel: () {
        setState(() {
          _pressedDate = null;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: displayColor,
          borderRadius: BorderRadius.circular(rs.scale(12)),
          border: isToday
              ? Border.all(
                  color: matchesFilter ? Colors.white : theme.colorScheme.primary.withValues(alpha: 0.4),
                  width: rs.scale(2.5),
                )
              : matchesFilter
                  ? null
                  : Border.all(
                      color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
                    ),
          boxShadow: (isPressed || !matchesFilter)
              ? []
              : [
                  BoxShadow(
                    color: displayColor.withValues(alpha: 0.3),
                    blurRadius: rs.scale(4),
                    offset: Offset(0, rs.scale(2)),
                  ),
                ],
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    dayInfo.date.day.toString(),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: textColor,
                      fontSize: rs.font(13),
                    ),
                  ),
                  SizedBox(height: rs.height(2)),
                  Icon(
                    CalendarUtils.getStateIcon(dayInfo.state),
                    size: rs.scale(15),
                    color: iconColor,
                  ),
                ],
              ),
            ),
            if (isToday)
              Positioned(
                top: rs.scale(4),
                right: rs.scale(4),
                child: Container(
                  width: rs.scale(6),
                  height: rs.scale(6),
                  decoration: BoxDecoration(
                    color: matchesFilter ? Colors.white : theme.colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showDayDetailsDialog(BuildContext context, CalendarDayInfo dayInfo) {
    final attendanceProvider = Provider.of<AttendanceProvider>(
      context,
      listen: false,
    );
    final subjectProvider = Provider.of<SubjectProvider>(
      context,
      listen: false,
    );
    final semesterProvider = Provider.of<SemesterProvider>(
      context,
      listen: false,
    );

    if (semesterProvider.semester == null) {
      return;
    }

    final startDate = semesterProvider.semester!.startDate;
    final endDate = semesterProvider.semester!.endDate;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      barrierColor: Theme.of(context).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.12)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.rs.scale(24)),
        ),
      ),
      sheetAnimationStyle: AnimationStyle(
        duration: const Duration(milliseconds: 300),
        reverseDuration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
      builder: (context) => _buildDayDetailsModal(
        context,
        dayInfo,
        subjectProvider,
        attendanceProvider,
        startDate,
        endDate,
      ),
    );
  }

  Future<void> _copyTimetableIntoDate({
    required BuildContext context,
    required DateTime targetDate,
    required DateTime startDate,
    required DateTime endDate,
    required SubjectProvider subjectProvider,
    required VoidCallback refreshModal,
  }) async {
    final normalizedTarget = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final candidateInitial = normalizedTarget.subtract(const Duration(days: 1));
    final normalizedStart = DateTime(startDate.year, startDate.month, startDate.day);
    final normalizedEnd = DateTime(endDate.year, endDate.month, endDate.day);

    DateTime initialDate = candidateInitial;
    if (initialDate.isBefore(normalizedStart)) {
      initialDate = normalizedStart;
    } else if (initialDate.isAfter(normalizedEnd)) {
      initialDate = normalizedEnd;
    }

    final sourceDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: normalizedStart,
      lastDate: normalizedEnd,
      helpText: 'Copy classes from date',
    );

    if (!context.mounted) {
      return;
    }

    if (sourceDate == null) {
      return;
    }

    final normalizedSource = DateTime(sourceDate.year, sourceDate.month, sourceDate.day);
    if (CalendarUtils.isSameDay(normalizedSource, normalizedTarget)) {
      ScaffoldMessenger.of(context).showReplacingSnackBar(
        const SnackBar(
          content: Text('Choose a different source date.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final result = await subjectProvider.copyDayTimetable(
      sourceDate: normalizedSource,
      targetDate: normalizedTarget,
    );

    if (!context.mounted) {
      return;
    }

    if (!result.hasSourceClasses) {
      ScaffoldMessenger.of(context).showReplacingSnackBar(
        const SnackBar(
          content: Text('No classes found on source date.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    refreshModal();

    final replacementText = result.replacedExistingClasses
        ? 'Replaced ${result.replacedClasses} class(es) on target date.'
        : 'Target date had no classes; copied directly.';
    ScaffoldMessenger.of(context).showReplacingSnackBar(
      SnackBar(
        content: Text('Copied ${result.copiedClasses} class(es). $replacementText'),
      ),
    );
  }

  Widget _buildDayDetailsModal(
    BuildContext context,
    CalendarDayInfo dayInfo,
    SubjectProvider subjectProvider,
    AttendanceProvider attendanceProvider,
    DateTime startDate,
    DateTime endDate,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final timeFormatProvider = Provider.of<TimeFormatProvider>(context);
    final swipableDates = _getSwipableDayDates(
      currentDate: dayInfo.date,
      startDate: startDate,
      endDate: endDate,
      subjects: subjectProvider.subjects,
      attendanceRecords: attendanceProvider.attendanceRecords,
    );
    final initialPageIndex = swipableDates.indexWhere(
      (date) => CalendarUtils.isSameDay(date, dayInfo.date),
    );
    final dayPageController = PageController(
      initialPage: initialPageIndex < 0 ? 0 : initialPageIndex,
    );

    return StatefulBuilder(
      builder: (context, setState) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.9,
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
            left: rs.width(16),
            right: rs.width(16),
            top: rs.height(12),
          ),
          child: Column(
            children: [
              // Top Drag Handle
              Container(
                width: rs.width(36),
                height: rs.height(4),
                margin: EdgeInsets.only(bottom: rs.height(12)),
                decoration: BoxDecoration(
                  color: theme.dividerColor.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(rs.scale(2)),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: dayPageController,
                  itemCount: swipableDates.length,
                  itemBuilder: (context, pageIndex) {
                    final pageDate = swipableDates[pageIndex];
                    final pageDayInfo = CalendarUtils.getDayState(
                      date: pageDate,
                      subjects: subjectProvider.subjects,
                      attendanceRecords: attendanceProvider.attendanceRecords,
                      plannedLeaves: _plannedLeaves,
                    );
                    final classesForDay = _expandSubjectsBySlotForDay(
                      pageDayInfo.subjectsWithClassesToday,
                      pageDate,
                    );
                    final dateFormatter = _formatDate(pageDate);
                    final stateColor = CalendarUtils.getStateColor(pageDayInfo.state);

                    final activeLeave = _plannedLeaves.cast<PlannedLeave?>().firstWhere(
                      (l) => l != null &&
                             !pageDate.isBefore(DateTime(l.startDate.year, l.startDate.month, l.startDate.day)) &&
                             !pageDate.isAfter(DateTime(l.endDate.year, l.endDate.month, l.endDate.day)),
                      orElse: () => null,
                    );

                    return Column(
                      mainAxisSize: MainAxisSize.max,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Modal Header
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  dateFormatter,
                                  style: TextStyle(
                                    fontSize: rs.font(18),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                SizedBox(height: rs.height(4)),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: rs.width(8),
                                    vertical: rs.height(3),
                                  ),
                                  decoration: BoxDecoration(
                                    color: stateColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(rs.scale(8)),
                                    border: Border.all(
                                      color: stateColor.withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Text(
                                    CalendarUtils.getStateLabel(pageDayInfo.state),
                                    style: TextStyle(
                                      color: stateColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: rs.font(11),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ],
                        ),
                        SizedBox(height: rs.height(12)),
                        const Divider(),
                        SizedBox(height: rs.height(8)),
                        if (activeLeave != null) ...[
                          Container(
                            padding: rs.insetsAll(10),
                            margin: EdgeInsets.only(bottom: rs.height(10)),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF7043).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(rs.scale(12)),
                              border: Border.all(color: const Color(0xFFFF7043).withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.event_busy_rounded, color: const Color(0xFFFF7043), size: rs.scale(20)),
                                SizedBox(width: rs.width(8)),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Planned Leave: ${activeLeave.name}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: rs.font(12),
                                          color: const Color(0xFFFF7043),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        'Classes on this day are automatically marked as Absent.',
                                        style: TextStyle(
                                          fontSize: rs.font(11),
                                          color: theme.brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        // Bulk Action Buttons Row
                        if (pageDayInfo.classesCount > 0)
                          Builder(
                            builder: (context) {
                              final scaffoldMessenger = ScaffoldMessenger.of(context);
                              final navigator = Navigator.of(context);
                              final attendanceProvider =
                                  Provider.of<AttendanceProvider>(context, listen: false);
                              final editableClasses = classesForDay
                                  .where((subject) => !_isLockedByManualOverride(subject, pageDate))
                                  .toList();
                              final lockedCount = classesForDay.length - editableClasses.length;

                              Future<void> applyBulkStatus(
                                AttendanceStatus targetStatus,
                                String successMessage,
                              ) async {
                                if (editableClasses.isEmpty) {
                                  scaffoldMessenger.showReplacingSnackBar(
                                    const SnackBar(
                                      content: Text('Classes on this date are locked due to manual count update.'),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                  return;
                                }

                                final records = <Attendance>[];
                                for (final subject in editableClasses) {
                                  for (final slot in subject.schedule) {
                                    records.add(Attendance(
                                      subjectId: subject.id,
                                      date: pageDate,
                                      status: targetStatus,
                                      slotKey: slot.slotKey,
                                    ));
                                  }
                                }
                                await attendanceProvider.markMultipleAttendance(records);

                                final now = DateTime.now();
                                final today = DateTime(now.year, now.month, now.day);
                                final isFuture = pageDate.isAfter(today);

                                String finalSuccessMessage = successMessage;
                                if (isFuture) {
                                  if (targetStatus == AttendanceStatus.attended) {
                                    finalSuccessMessage = 'All classes pre-marked as present';
                                  } else if (targetStatus == AttendanceStatus.absent) {
                                    finalSuccessMessage = 'All classes pre-marked as absent';
                                  } else if (targetStatus == AttendanceStatus.cancelled) {
                                    finalSuccessMessage = 'Day pre-marked as holiday';
                                  }
                                }

                                final message = lockedCount > 0
                                    ? 'Marked ${records.length} class(es). $lockedCount locked.'
                                    : finalSuccessMessage;
                                scaffoldMessenger.showReplacingSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                                navigator.pop();
                              }

                              return Padding(
                                padding: EdgeInsets.only(bottom: rs.height(12)),
                                child: Row(
                                  children: [
                                    _buildBulkActionButton(
                                      context: context,
                                      icon: AttendanceStatus.attended.icon,
                                      label: AttendanceStatus.attended.label,
                                      color: AttendanceStatus.attended.color,
                                      onPressed: () => applyBulkStatus(
                                        AttendanceStatus.attended,
                                        'All classes marked as present',
                                      ),
                                    ),
                                    SizedBox(width: rs.width(8)),
                                    _buildBulkActionButton(
                                      context: context,
                                      icon: AttendanceStatus.absent.icon,
                                      label: 'Skip Day',
                                      color: AttendanceStatus.absent.color,
                                      onPressed: () => applyBulkStatus(
                                        AttendanceStatus.absent,
                                        'All classes marked as absent',
                                      ),
                                    ),
                                    SizedBox(width: rs.width(8)),
                                    _buildBulkActionButton(
                                      context: context,
                                      icon: AttendanceStatus.cancelled.icon,
                                      label: AttendanceStatus.cancelled.label,
                                      color: AttendanceStatus.cancelled.color,
                                      onPressed: () => applyBulkStatus(
                                        AttendanceStatus.cancelled,
                                        'Day marked as holiday',
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        // Copy Timetable Button
                        if (pageDayInfo.state != DayState.futureClasses)
                          Padding(
                            padding: EdgeInsets.only(bottom: rs.height(12)),
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(rs.scale(12)),
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    vertical: rs.height(12),
                                  ),
                                ),
                                onPressed: () async {
                                  await _copyTimetableIntoDate(
                                    context: context,
                                    targetDate: pageDate,
                                    startDate: startDate,
                                    endDate: endDate,
                                    subjectProvider: subjectProvider,
                                    refreshModal: () => setState(() {}),
                                  );
                                },
                                icon: const Icon(Icons.copy_all_rounded, size: 18),
                                label: const Text(
                                  'Copy Timetable To This Day',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                          ),
                        // Subject list or Empty State
                        if (pageDayInfo.classesCount == 0)
                          Expanded(
                            child: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    pageDayInfo.state == DayState.holiday
                                        ? Icons.celebration_rounded
                                        : Icons.event_available_rounded,
                                    size: rs.scale(48),
                                    color: theme.disabledColor,
                                  ),
                                  SizedBox(height: rs.height(8)),
                                  Text(
                                    pageDayInfo.state == DayState.holiday
                                        ? 'Marked as Holiday'
                                        : 'No classes scheduled',
                                    style: TextStyle(
                                      color: theme.textTheme.bodySmall?.color,
                                      fontSize: rs.font(14),
                                    ),
                                  ),
                                  if (!Provider.of<SemesterProvider>(context).hasSemesterEnded) ...[
                                    SizedBox(height: rs.height(16)),
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(rs.scale(12)),
                                        ),
                                        padding: EdgeInsets.symmetric(
                                          vertical: rs.height(12),
                                          horizontal: rs.width(20),
                                        ),
                                      ),
                                      onPressed: () async {
                                        await showAddExtraClassSheet(
                                          context: context,
                                          date: pageDate,
                                        );
                                        setState(() {});
                                      },
                                      icon: const Icon(Icons.add_circle_outline, size: 18),
                                      label: const Text(
                                        'Add Extra Class',
                                        style: TextStyle(fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        else ...[
                          Expanded(
                            child: ListView.builder(
                              physics: const BouncingScrollPhysics(),
                              itemCount: classesForDay.length + (!Provider.of<SemesterProvider>(context).hasSemesterEnded ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (index == classesForDay.length) {
                                  return Padding(
                                    padding: EdgeInsets.only(top: rs.height(10), bottom: rs.height(8)),
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(rs.scale(12)),
                                          ),
                                          padding: EdgeInsets.symmetric(vertical: rs.height(12)),
                                        ),
                                        onPressed: () async {
                                          await showAddExtraClassSheet(
                                            context: context,
                                            date: pageDate,
                                          );
                                          setState(() {});
                                        },
                                        icon: const Icon(Icons.add_circle_outline, size: 18),
                                        label: const Text(
                                          'Add Extra Class',
                                          style: TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    ),
                                  );
                                }

                                final subject = classesForDay[index];
                                final slotKey = subject.schedule.first.slotKey;
                                final attendance = attendanceProvider.getAttendanceForSubjectOnDate(
                                  subject.id,
                                  pageDate,
                                  slotKey: slotKey,
                                );

                                return _buildSubjectAttendanceRow(
                                  context,
                                  subject,
                                  attendance,
                                  pageDate,
                                  pageDayInfo.state,
                                  attendanceProvider,
                                  setState,
                                  timeFormatProvider,
                                  slotKey,
                                );
                              },
                            ),
                          ),
                        ],
                        SizedBox(height: rs.height(16)),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBulkActionButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    final rs = context.rs;
    return Expanded(
      child: Material(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(rs.scale(12)),
        child: InkWell(
          onTap: () {
            HapticFeedback.vibrate();
            onPressed();
          },
          borderRadius: BorderRadius.circular(rs.scale(12)),
          child: Container(
            padding: EdgeInsets.symmetric(
              vertical: rs.height(10),
              horizontal: rs.width(4),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(rs.scale(12)),
              border: Border.all(
                color: color.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: rs.scale(16), color: color),
                SizedBox(width: rs.width(4)),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: rs.font(12),
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<DateTime> _getSwipableDayDates({
    required DateTime currentDate,
    required DateTime startDate,
    required DateTime endDate,
    required List<Subject> subjects,
    required List<Attendance> attendanceRecords,
  }) {
    final classDates = <DateTime>[];
    var date = DateTime(startDate.year, startDate.month, startDate.day);
    final normalizedEndDate = DateTime(endDate.year, endDate.month, endDate.day);

    while (!date.isAfter(normalizedEndDate)) {
      int classesCount = 0;
      for (final subject in subjects) {
        for (final slot in subject.schedule) {
          if (slot.occursOnDate(date)) {
            classesCount++;
          }
        }
      }

      if (classesCount > 0) {
        classDates.add(date);
      }

      date = date.add(const Duration(days: 1));
    }

    final normalizedCurrent = DateTime(
      currentDate.year,
      currentDate.month,
      currentDate.day,
    );

    if (classDates.any((d) => CalendarUtils.isSameDay(d, normalizedCurrent))) {
      return classDates;
    }

    if (classDates.isEmpty) {
      return [normalizedCurrent];
    }

    final combined = [...classDates, normalizedCurrent];
    combined.sort((a, b) => a.compareTo(b));

    final uniqueDates = <DateTime>[];
    for (final entry in combined) {
      if (uniqueDates.isEmpty || !CalendarUtils.isSameDay(uniqueDates.last, entry)) {
        uniqueDates.add(entry);
      }
    }

    return uniqueDates;
  }

  List<Subject> _expandSubjectsBySlotForDay(List<Subject> subjects, DateTime date) {
    final expandedSubjects = <Subject>[];

    for (final subject in subjects) {
      final slotsForDay = subject.schedule.where((slot) => slot.occursOnDate(date));
      for (final slot in slotsForDay) {
        expandedSubjects.add(subject.copyWith(schedule: [slot]));
      }
    }

    expandedSubjects.sort((a, b) {
      final aSlot = a.schedule.first;
      final bSlot = b.schedule.first;
      final aMinutes = aSlot.startTime.hour * 60 + aSlot.startTime.minute;
      final bMinutes = bSlot.startTime.hour * 60 + bSlot.startTime.minute;
      return aMinutes.compareTo(bMinutes);
    });

    return expandedSubjects;
  }

  Widget _buildSubjectAttendanceRow(
    BuildContext context,
    Subject subject,
    Attendance? attendance,
    DateTime date,
    DayState dayState,
    AttendanceProvider attendanceProvider,
    Function setState,
    TimeFormatProvider timeFormatProvider,
    String slotKey,
  ) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final effectiveStatus = attendance?.status ??
        (date.weekday == DateTime.sunday ? AttendanceStatus.sunday : null);
    final isAutoSunday =
        attendance == null && date.weekday == DateTime.sunday;
    final isLockedByManualOverride = _isLockedByManualOverride(subject, date);
    final overrideDate = subject.manualAttendanceOverride?.effectiveFrom;
    final timeSlot = CalendarUtils.getTimeSlotForDate(subject, date);
    final effectiveRoom = timeSlot != null ? subject.getEffectiveRoom(timeSlot) : null;
    final effectiveBlock = timeSlot != null ? subject.getEffectiveBlock(timeSlot) : null;
    final locSuffix = effectiveRoom != null
        ? ' • $effectiveRoom${effectiveBlock != null && effectiveBlock.isNotEmpty ? " ($effectiveBlock)" : ""}'
        : '';
    final timeText = timeSlot != null
        ? '${timeSlot.formatTimeRange(timeFormatProvider.timeFormat)}$locSuffix'
        : '';

    return Container(
      margin: EdgeInsets.only(bottom: rs.height(10)),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(rs.scale(12)),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.12),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: rs.scale(6),
            offset: Offset(0, rs.scale(2)),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          dense: true,
          contentPadding: rs.insetsSymmetric(horizontal: 12, vertical: 4),
        leading: Container(
          width: rs.scale(40),
          height: rs.scale(40),
          decoration: BoxDecoration(
            color: subject.color,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              subject.acronym ?? '',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 11,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        title: Text(
          subject.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: (timeText.isNotEmpty || (isLockedByManualOverride && overrideDate != null))
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (timeText.isNotEmpty || timeSlot?.isExtra == true)
                    Padding(
                      padding: EdgeInsets.only(top: rs.height(2)),
                      child: Row(
                        children: [
                          if (timeSlot?.isExtra == true) ...[
                            const ExtraClassBadge(),
                            SizedBox(width: rs.width(6)),
                          ],
                          if (timeText.isNotEmpty) ...[
                            Icon(
                              Icons.access_time_rounded,
                              size: rs.scale(12),
                              color: theme.textTheme.bodySmall?.color,
                            ),
                            SizedBox(width: rs.width(4)),
                            Flexible(
                              child: Text(
                                timeText,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: rs.font(11),
                                  color: theme.textTheme.bodySmall?.color,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (isLockedByManualOverride && overrideDate != null)
                    Padding(
                      padding: EdgeInsets.only(top: rs.height(2)),
                      child: Text(
                        'Locked before ${_formatShortDate(overrideDate)}',
                        style: TextStyle(
                          fontSize: rs.font(11),
                          color: Colors.orange.shade800,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (timeSlot?.isExtra == true && !isLockedByManualOverride)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Remove extra class',
                color: Colors.red.shade400,
                visualDensity: VisualDensity.compact,
                onPressed: () async {
                  final removed = await confirmAndRemoveExtraClass(
                    context: context,
                    subjectId: subject.id,
                    subjectName: subject.name,
                    date: date,
                    slotKey: slotKey,
                  );
                  if (removed) {
                    setState(() {});
                  }
                },
              ),
            isLockedByManualOverride
            ? _buildLockedStatusButton()
            : AttendanceStatusChip(
                key: ValueKey('calendar-status-chip-${subject.id}-${AttendanceCalculator.dateKey(date)}-$slotKey'),
                status: effectiveStatus,
                isAuto: isAutoSunday,
                onTap: () => _pickStatusForFullScreenLecture(
                  context,
                  subject: subject,
                  currentStatus: effectiveStatus,
                  date: date,
                  slotKey: slotKey,
                  attendanceProvider: attendanceProvider,
                  setState: setState,
                ),
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildLockedStatusButton() {
    final rs = context.rs;
    return Container(
      padding: rs.insetsSymmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.blueGrey,
        borderRadius: BorderRadius.circular(rs.scale(20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline, size: rs.scale(14), color: Colors.white),
          SizedBox(width: rs.width(4)),
          Text(
            'Locked',
            style: TextStyle(
              color: Colors.white,
              fontSize: rs.font(12),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the shared status picker for a lecture in the full-screen day
  /// sheet. Replaces the old Present -> Absent -> Holiday cycling.
  Future<void> _pickStatusForFullScreenLecture(
    BuildContext context, {
    required Subject subject,
    required AttendanceStatus? currentStatus,
    required DateTime date,
    required String slotKey,
    required AttendanceProvider attendanceProvider,
    required Function setState,
  }) async {
    final timeFormat =
        Provider.of<TimeFormatProvider>(context, listen: false).timeFormat;
    final timeSlot = CalendarUtils.getTimeSlotForDate(subject, date);
    final choice = await showAttendanceStatusPicker(
      context,
      currentStatus: currentStatus,
      title: subject.name,
      subtitle: timeSlot == null
          ? _formatShortDate(date)
          : '${_formatShortDate(date)} · ${timeSlot.formatTimeRange(timeFormat)}',
    );
    if (choice == null || !context.mounted) return;
    final normalizedDate = DateTime(date.year, date.month, date.day);
    if (choice.isClear) {
      await attendanceProvider.deleteRecordForSubjectOnDate(
        subject.id,
        normalizedDate,
        slotKey: slotKey,
      );
    } else {
      await attendanceProvider.markAttendance(
        subject.id,
        normalizedDate,
        choice.status!,
        slotKey: slotKey,
      );
    }
    if (context.mounted) {
      setState(() {});
    }
  }

  String _getMonthName(int month) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return months[month - 1];
  }

  String _formatDate(DateTime date) {
    final months = [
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
    final weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return '${weekdays[date.weekday - 1]}, ${date.day} ${months[date.month - 1]} ${date.year}';
  }

  bool _isLockedByManualOverride(Subject subject, DateTime date) {
    return CalendarUtils.isLockedByManualOverride(subject, date);
  }

  String _formatShortDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Color _darkenColor(Color color) {
    final hslColor = HSLColor.fromColor(color);
    final darkerHsl = hslColor.withLightness((hslColor.lightness - 0.15).clamp(0.0, 1.0));
    return darkerHsl.toColor();
  }
}
