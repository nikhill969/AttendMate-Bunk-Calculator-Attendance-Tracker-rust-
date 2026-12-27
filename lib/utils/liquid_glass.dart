/// Liquid Glass design system for AttendMate.
///
/// This is a deliberately *minimal* translation of the refraction-based
/// material described in `LIQUID_GLASS_REPORT.md` into Flutter terms.
///
/// The report's reference implementation is Jetpack Compose and relies on
/// `GraphicsLayer` backdrop capture plus an AGSL runtime shader to bend sample
/// coordinates through a signed-distance-field lens. Flutter has no equivalent
/// for arbitrary per-pixel refraction behind a widget, so this system
/// implements the *visual language* of that material — layered translucency,
/// specular rim highlights, off-white/off-black tints, and spring-based press
/// feedback — while honouring the report's performance rules:
///
///  * **No gravity sensors, no chromatic aberration, no infinite animations.**
///  * **Blur is opt-in and used sparingly.** Flutter's [BackdropFilter] forces
///    an offscreen saveLayer per instance, so it is only correct where the
///    surface genuinely floats over scrolling content.
///  * **The default surface is a cheap translucent gradient.** Where real
///    refraction is unnecessary, a simple translucent surface reads the same
///    and costs nothing.
///  * **Press feedback animates draw-time properties only** (scale), never
///    layout, so a bouncing value never triggers a re-layout or a re-blur.
///  * **Colours are off-white / off-black**, never pure `#FFF` / `#000`, so the
///    translucent surface stays visible against the scaffold.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Resolved glass palette for one brightness.
///
/// Mirrors the report's "material recipes": every surface is the same material
/// at different settings, so one palette drives the whole app.
@immutable
class GlassPalette {
  /// Base translucent fill behind every glass surface.
  final Color fill;

  /// Second gradient stop — a subtle vertical sheen across the surface.
  final Color fillTop;

  /// Hairline border that reads as the ground edge of the glass slab.
  final Color border;

  /// Specular highlight along the top/left rim (see report §2.5).
  final Color highlight;

  /// Directional shadow. Kept very soft and subtle per report §3 ("no shadows
  /// anywhere" in the reference — we retain a whisper of it so surfaces stay
  /// legible over busy content, at a fraction of the cost).
  final Color shadow;

  /// Colour used for the selected navigation pill.
  final Color selection;

  /// Selected / unselected foreground inks.
  final Color ink;
  final Color inkMuted;

  const GlassPalette({
    required this.fill,
    required this.fillTop,
    required this.border,
    required this.highlight,
    required this.shadow,
    required this.selection,
    required this.ink,
    required this.inkMuted,
  });
}

/// Centralised glass tokens.
///
/// This is the single source of truth for glass colours, radii, blur strengths
/// and motion specs. Screens should read from here rather than hand-rolling
/// their own values, so surfaces cannot drift apart.
abstract final class GlassTokens {
  // ---------------------------------------------------------------- radii
  /// Small chips and inline controls.
  static const double radiusSm = 12;

  /// Default card radius.
  static const double radiusMd = 20;

  /// Large panels and sheets.
  static const double radiusLg = 28;

  /// Fully rounded capsule (nav dock, pills).
  static const double radiusCapsule = 999;

  // ------------------------------------------------------------- blur
  /// Blur for surfaces that genuinely float over live, scrolling content.
  /// Deliberately modest: a large sigma is the single most expensive thing in
  /// this file, and past ~8 it stops reading as glass and starts reading as fog.
  static const double blurFloating = 12;

  /// Blur for large scrollable panels.
  static const double blurPanel = 10;

  // ------------------------------------------------------------ motion
  /// Finger-down. Lands fast, barely overshoots (report §4.1 `pressIn`).
  static const SpringDescription pressIn = SpringDescription(
    mass: 1,
    stiffness: 900,
    damping: 30,
  );

  /// Finger-up. One overshoot past rest (report §4.1 `pressOut`).
  static const SpringDescription pressOut = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 22,
  );

  /// How long a press is held even on an instantaneous tap, so a fast tap is
  /// never swallowed (report §4.2 `MinPressMillis`).
  static const Duration minPressDuration = Duration(milliseconds: 90);

  /// Reduced-motion toggle. When true, [GlassPress] skips its animation
  /// entirely — mirrors the report's `LocalReducedGlassMotion`.
  static const bool reduceMotion = false;
}

/// Builds light and dark [GlassPalette]s.
///
/// Per report §3, the base surfaces are deliberately **off-white
/// (`0xFFFAFAFA`) and off-black (`0xFF1E1E1E`)** rather than pure `#FFF`/`#000`:
/// a translucent surface on pure white or pure black simply vanishes.
abstract final class GlassTheme {
  /// Whether the ambient theme is dark.
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static const GlassPalette light = GlassPalette(
    fill: Color(0xCCFAFAFA),
    fillTop: Color(0xE6FFFFFF),
    border: Color(0x14000000),
    highlight: Color(0xB3FFFFFF),
    shadow: Color(0x0F000000),
    selection: Color(0x1A000000),
    ink: Color(0xFF111111),
    inkMuted: Color(0x6B000000),
  );

  static const GlassPalette dark = GlassPalette(
    fill: Color(0xB31E1E1E),
    fillTop: Color(0xCC2E2E2E),
    border: Color(0x1FFFFFFF),
    highlight: Color(0x1FFFFFFF),
    shadow: Color(0x38000000),
    selection: Color(0x2EFFFFFF),
    ink: Color(0xFFFFFFFF),
    inkMuted: Color(0x73FFFFFF),
  );

  static GlassPalette of(BuildContext context) =>
      isDark(context) ? dark : light;
}

/// The kind of glass surface to render, following the report's tiering (§3).
enum GlassSurfaceKind {
  /// Cheap translucent gradient. No offscreen layer. The default.
  ///
  /// Correct for cards and panels that sit *inside* the scrolling content:
  /// blurring there would sample the content the card is drawn over anyway,
  /// which is what the report warns produces "grey cards".
  tinted,

  /// Adds a real backdrop blur. Only for surfaces that float *above* live
  /// content: the navigation dock, bottom sheets, dialogs.
  ///
  /// Every instance forces an offscreen `saveLayer`, so use it deliberately.
  floating,
}

/// Applies the Liquid Glass material to a child.
///
/// ```dart
/// GlassSurface(
///   kind: GlassSurfaceKind.floating,
///   child: Text('Floating'),
/// )
/// ```
class GlassSurface extends StatelessWidget {
  final Widget child;

  /// Which tier of the material to draw. Defaults to the cheap tier.
  final GlassSurfaceKind kind;

  /// Corner radius. Defaults to [GlassTokens.radiusMd].
  final double? borderRadius;

  /// Overrides the translucent fill (e.g. a tinted status card).
  final Color? fill;

  /// Padding applied inside the surface. When null the child supplies its own.
  final EdgeInsetsGeometry? padding;

  /// Optional hairline border override.
  final Color? borderColor;

  /// When true, no rim highlight is painted. Useful for very small chips where
  /// the highlight would crowd the content.
  final bool showHighlight;

  const GlassSurface({
    super.key,
    required this.child,
    this.kind = GlassSurfaceKind.tinted,
    this.borderRadius,
    this.fill,
    this.padding,
    this.borderColor,
    this.showHighlight = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = GlassTheme.of(context);
    final radius = borderRadius ?? GlassTokens.radiusMd;
    final shape = BorderRadius.circular(radius);

    // The visible material. A translucent gradient plus a hairline border gives
    // the "thick slab" read; the gradient does the work that a second blur pass
    // would otherwise be needed for.
    final decoration = BoxDecoration(
      borderRadius: shape,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [fill ?? palette.fillTop, fill ?? palette.fill],
      ),
      border: Border.all(color: borderColor ?? palette.border, width: 0.9),
      boxShadow: [
        BoxShadow(
          color: palette.shadow,
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    );

    Widget content = Container(
      decoration: decoration,
      padding: padding,
      child: child,
    );

    // Specular rim: a bright hairline along the top-left edge, mirroring the
    // report's SDF-gradient highlight (§2.5) at a tiny fraction of the cost.
    // Painted as a foreground border so it sits above the fill.
    if (showHighlight) {
      content = Stack(
        children: [
          content,
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  border: Border(
                    top: BorderSide(color: palette.highlight, width: 1.1),
                    left: BorderSide(color: palette.highlight, width: 0.7),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (kind == GlassSurfaceKind.tinted) {
      return content;
    }

    // Floating tier: one clipped backdrop blur behind the material. The blur
    // must be clipped to the same shape, otherwise the sampled region bleeds
    // outside the rounded corners and the edge darkens.
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: GlassTokens.blurFloating,
          sigmaY: GlassTokens.blurFloating,
        ),
        child: content,
      ),
    );
  }
}

/// Wraps [child] in a spring-based press effect.
///
/// Implements the report's two hard-won invariants (§4.2):
///  1. A minimum press duration, so a fast tap still plays the full press.
///  2. The animation drives **scale only** — a draw-time property. Animating
///     layout size would re-run the surface's blur on every overshoot frame.
class GlassPress extends StatefulWidget {
  final Widget child;

  /// Called on tap. When null the widget is not interactive.
  final VoidCallback? onTap;

  /// How far the surface shrinks while held. Kept small — glass is rigid.
  final double pressedScale;

  /// Whether to fire a haptic tick on press.
  final bool haptic;

  const GlassPress({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.965,
    this.haptic = true,
  });

  @override
  State<GlassPress> createState() => _GlassPressState();
}

class _GlassPressState extends State<GlassPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 0,
  );

  /// Timestamp of the last press, used to enforce the minimum press duration.
  int _pressStartMs = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    if (GlassTokens.reduceMotion) return;
    _pressStartMs = DateTime.now().millisecondsSinceEpoch;
    _controller.animateTo(
      1,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
    );
    if (widget.haptic) {
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _onTapUp(TapUpDetails _) async {
    if (GlassTokens.reduceMotion) return;
    // Hold the pressed state until MinPressMillis has elapsed, so an
    // instantaneous tap is not swallowed.
    final elapsed = DateTime.now().millisecondsSinceEpoch - _pressStartMs;
    final remaining = GlassTokens.minPressDuration.inMilliseconds - elapsed;
    if (remaining > 0) {
      await Future<void>.delayed(Duration(milliseconds: remaining));
    }
    if (!mounted) return;
    _controller.animateBack(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
    );
  }

  void _onTapCancel() {
    if (GlassTokens.reduceMotion) return;
    _controller.animateBack(
      0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null;

    Widget content = AnimatedBuilder(
      animation: _controller,
      // The builder closure only reads the animation, and the scale is applied
      // through a Transform — a draw-time property — so the child is never
      // re-laid-out while the press animates.
      builder: (context, child) {
        final t = Curves.easeOut.transform(_controller.value);
        final scale = 1.0 - ((1.0 - widget.pressedScale) * t);
        return Transform.scale(scale: scale, child: child);
      },
      child: widget.child,
    );

    if (!interactive) return content;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      onTap: widget.onTap,
      child: content,
    );
  }
}

/// Convenience builders for the common glass shapes, so call sites stay short.
extension GlassContextX on BuildContext {
  /// The resolved glass palette for the current brightness.
  GlassPalette get glass => GlassTheme.of(this);

  /// Whether the ambient theme is dark.
  bool get isDarkMode => GlassTheme.isDark(this);
}
