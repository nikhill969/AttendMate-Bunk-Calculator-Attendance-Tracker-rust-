import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendmate/utils/liquid_glass.dart';

/// Regression tests for the shared Liquid Glass design system.
///
/// These lock in the contract that every glass surface depends on: the
/// off-white/off-black palette (per the reference report, glass on pure
/// `#FFF`/`#000` visually vanishes), brightness resolution, and the
/// performance-critical invariant that the default surface does NOT allocate
/// a backdrop blur.
void main() {
  group('GlassTheme palette resolution', () {
    testWidgets('resolves the light palette under a light theme', (
      tester,
    ) async {
      late GlassPalette resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: Builder(
            builder: (context) {
              resolved = GlassTheme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(resolved, equals(GlassTheme.light));
      expect(resolved.ink, equals(const Color(0xFF111111)));
    });

    testWidgets('resolves the dark palette under a dark theme', (tester) async {
      late GlassPalette resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) {
              resolved = GlassTheme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(resolved, equals(GlassTheme.dark));
    });

    testWidgets('exposes brightness through the GlassContextX extension', (
      tester,
    ) async {
      late bool dark;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) {
              dark = context.isDarkMode;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(dark, isTrue);
    });
  });

  group('GlassPalette is off-white / off-black, never pure', () {
    // A translucent surface painted over pure white or pure black disappears;
    // the reference report calls this out explicitly. Guard against a future
    // "cleanup" that replaces these with Colors.white / Colors.black.
    test('light palette never uses pure white or black fills', () {
      const p = GlassTheme.light;
      expect(p.fill, isNot(equals(Colors.white)));
      expect(p.fillTop, isNot(equals(Colors.white)));
      expect(p.fill, isNot(equals(Colors.black)));
    });

    test('dark palette never uses pure black or white fills', () {
      const p = GlassTheme.dark;
      expect(p.fill, isNot(equals(Colors.black)));
      expect(p.fillTop, isNot(equals(Colors.black)));
      expect(p.fill, isNot(equals(Colors.white)));
    });
  });

  group('GlassSurface rendering', () {
    testWidgets('tinted surface renders its child without a backdrop blur', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: GlassSurface(child: Text('panel'))),
        ),
      );

      expect(find.text('panel'), findsOneWidget);
      // The cheap tier must not allocate an offscreen backdrop layer.
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('floating surface renders its child with a backdrop blur', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GlassSurface(
              kind: GlassSurfaceKind.floating,
              child: Text('floating'),
            ),
          ),
        ),
      );

      expect(find.text('floating'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('renders in both light and dark themes', (tester) async {
      for (final theme in [ThemeData.light(), ThemeData.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(body: GlassSurface(child: Text('themed'))),
          ),
        );
        expect(find.text('themed'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('GlassPress interaction', () {
    testWidgets('invokes onTap when tapped', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GlassPress(
              onTap: () => taps++,
              child: const SizedBox(
                width: 100,
                height: 100,
                child: Text('press'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('press'));
      await tester.pumpAndSettle();

      expect(taps, equals(1));
    });

    testWidgets('is inert when onTap is null', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GlassPress(
              child: SizedBox(width: 100, height: 100, child: Text('inert')),
            ),
          ),
        ),
      );

      // No GestureDetector should be installed for a non-interactive surface.
      expect(
        find.descendant(
          of: find.byType(GlassPress),
          matching: find.byType(GestureDetector),
        ),
        findsNothing,
      );
      expect(find.text('inert'), findsOneWidget);
    });

    testWidgets('press animation does not throw and settles back', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: GlassPress(
                haptic: false,
                onTap: () {},
                child: const SizedBox(
                  width: 120,
                  height: 60,
                  child: Text('springy'),
                ),
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('springy')),
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('springy'), findsOneWidget);
    });
  });

  group('GlassTokens', () {
    test('radii are ordered small < medium < large', () {
      expect(GlassTokens.radiusSm, lessThan(GlassTokens.radiusMd));
      expect(GlassTokens.radiusMd, lessThan(GlassTokens.radiusLg));
      expect(GlassTokens.radiusLg, lessThan(GlassTokens.radiusCapsule));
    });

    test('blur strengths stay modest to protect the frame budget', () {
      // Beyond roughly this range a backdrop blur stops reading as glass and
      // starts costing real frames, especially on lower-end Android devices.
      expect(GlassTokens.blurFloating, lessThanOrEqualTo(16.0));
      expect(GlassTokens.blurPanel, lessThanOrEqualTo(16.0));
    });
  });
}
