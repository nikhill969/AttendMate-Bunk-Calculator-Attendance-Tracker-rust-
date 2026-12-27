import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/responsive_scale.dart';
import '../attendance/attendance_model.dart';
import '../attendance/attendance_status_style.dart';

/// Result of the shared attendance status picker.
///
/// A null result means the picker was dismissed. A non-null result with a
/// null [status] means the user chose Clear (remove the explicit record).
class AttendanceStatusChoice {
  final AttendanceStatus? status;

  const AttendanceStatusChoice(this.status);

  bool get isClear => status == null;
}

/// Opens the shared status picker used by the full-screen calendar day sheet
/// and by the embedded subject calendar.
///
/// Exposes every status in [AttendanceStatusStyles.selectableStatuses] plus a
/// Clear action. Returns null when dismissed.
Future<AttendanceStatusChoice?> showAttendanceStatusPicker(
  BuildContext context, {
  AttendanceStatus? currentStatus,
  String? title,
  String? subtitle,
}) {
  return showModalBottomSheet<AttendanceStatusChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(context.rs.scale(24)),
      ),
    ),
    builder: (sheetContext) => _AttendanceStatusPickerSheet(
      currentStatus: currentStatus,
      title: title,
      subtitle: subtitle,
    ),
  );
}

class _AttendanceStatusPickerSheet extends StatelessWidget {
  final AttendanceStatus? currentStatus;
  final String? title;
  final String? subtitle;

  const _AttendanceStatusPickerSheet({
    required this.currentStatus,
    this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final currentLabel = currentStatus == null
        ? 'Currently unmarked'
        : 'Current: ${currentStatus!.label}';

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: rs.height(8)),
            Container(
              width: rs.width(36),
              height: rs.height(4),
              decoration: BoxDecoration(
                color: theme.dividerColor.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(rs.scale(2)),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                rs.width(16),
                rs.height(10),
                rs.width(8),
                rs.height(6),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title ?? 'Mark attendance',
                          style: TextStyle(
                            fontSize: rs.font(16),
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        SizedBox(height: rs.height(2)),
                        Text(
                          subtitle == null ? currentLabel : '$subtitle · $currentLabel',
                          style: TextStyle(
                            fontSize: rs.font(11),
                            fontWeight: FontWeight.w500,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            if (currentStatus == AttendanceStatus.sunday)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  rs.width(16),
                  0,
                  rs.width(16),
                  rs.height(8),
                ),
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(rs.scale(8)),
                  decoration: BoxDecoration(
                    color: AttendanceStatus.sunday.color.withValues(alpha: isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(rs.scale(10)),
                  ),
                  child: Text(
                    'Sunday is excluded automatically. Mark Present or Absent to record a makeup class.',
                    style: TextStyle(
                      fontSize: rs.font(11),
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  rs.width(12),
                  0,
                  rs.width(12),
                  rs.height(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final status in AttendanceStatusStyles.selectableStatuses)
                      _StatusOptionTile(
                        key: ValueKey('status-option-${status.name}'),
                        label: status.label,
                        icon: status.icon,
                        color: status.color,
                        selected: currentStatus == status,
                        onTap: () => Navigator.of(context).pop(
                          AttendanceStatusChoice(status),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: rs.height(4)),
                      child: Divider(
                        height: 1,
                        color: theme.dividerColor.withValues(alpha: 0.2),
                      ),
                    ),
                    _StatusOptionTile(
                      key: const ValueKey('status-option-clear'),
                      label: 'Clear',
                      subtitle: 'Remove the explicit status (back to unmarked / automatic)',
                      icon: Icons.clear_rounded,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                      selected: false,
                      onTap: () => Navigator.of(context).pop(
                        const AttendanceStatusChoice(null),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusOptionTile extends StatelessWidget {
  final String label;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _StatusOptionTile({
    super.key,
    required this.label,
    this.subtitle,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rs = context.rs;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(bottom: rs.height(6)),
      child: Material(
        color: selected
            ? color.withValues(alpha: isDark ? 0.28 : 0.14)
            : theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: isDark ? 0.22 : 0.32,
              ),
        borderRadius: BorderRadius.circular(rs.scale(12)),
        child: InkWell(
          borderRadius: BorderRadius.circular(rs.scale(12)),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: rs.width(10),
              vertical: rs.height(8),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(rs.scale(12)),
              border: Border.all(
                color: selected
                    ? color
                    : theme.dividerColor.withValues(alpha: 0.16),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: rs.scale(30),
                  height: rs.scale(30),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: rs.scale(16),
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: rs.width(10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: rs.font(13),
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      if (subtitle != null) ...[
                        SizedBox(height: rs.height(1)),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: rs.font(10),
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: rs.width(6)),
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
                  size: rs.scale(18),
                  color: selected ? color : theme.colorScheme.onSurface.withValues(alpha: 0.35),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared status button/chip that opens the status picker.
///
/// A null [status] renders the amber 'Mark' call to action; every other
/// status uses the label, colour and icon from [AttendanceStatusStyles].
class AttendanceStatusChip extends StatelessWidget {
  const AttendanceStatusChip({
    super.key,
    required this.status,
    required this.onTap,
    this.isAuto = false,
    this.compact = true,
    this.tooltip,
    this.enabled = true,
  });

  final AttendanceStatus? status;
  final VoidCallback onTap;

  /// True when the status is the automatic Sunday exclusion (no explicit
  /// record exists yet). Tapping still opens the picker so the student can
  /// override it for a makeup class.
  final bool isAuto;
  final bool compact;
  final String? tooltip;

  /// When false the chip is display-only (for example in an archived semester).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final rs = context.rs;
    final isUnmarked = status == null;
    final color = isUnmarked
        ? const Color(0xFFFFA726)
        : status!.color;
    final label = isUnmarked ? 'Mark' : status!.label;
    final icon = isUnmarked ? Icons.help_outline_rounded : status!.icon;
    final message = !enabled
        ? 'Semester ended — read-only'
        : tooltip ??
            (isAuto
                ? 'Automatic Sunday — tap to override with Present or Absent'
                : isUnmarked
                    ? 'Set status'
                    : 'Change status');

    return Tooltip(
      message: message,
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(rs.scale(20)),
          elevation: 0,
          child: InkWell(
            borderRadius: BorderRadius.circular(rs.scale(20)),
            onTap: enabled
                ? () {
                    HapticFeedback.selectionClick();
                    onTap();
                  }
                : null,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: rs.width(compact ? 9 : 12),
                vertical: rs.height(compact ? 5 : 6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: rs.scale(compact ? 13 : 14), color: Colors.white),
                  SizedBox(width: rs.width(4)),
                  Text(
                    label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: rs.font(compact ? 11 : 12),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
