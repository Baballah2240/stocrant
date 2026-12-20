import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// One palette for the floating island and the workspace: navy to teal surfaces, dark controls,
/// green for actions and selection, purple as the second accent.
const appFont = 'Segoe UI Variable Display';
const islandGreen = Color(0xff86efac);
const islandPurple = Color(0xff8b7cf6);
const islandMuted = Color(0xffb6bccb);
const clayBase = Color(0xff151a30);
const clayMint = islandGreen;
const clayMuted = islandMuted;
const clayText = Color(0xfff5f7ff);
const clayMintInk = Color(0xff0d2b1b);
const clayLilac = Color(0xffbdb3ff);
const clayDanger = Color(0xffffb4ab);
const clayWell = Color(0xff10142a);
const clayEdge = Color(0x29ffffff);
const clayFaint = Color(0xff9ba3b7); // quieter text
const deskRaised = Color(0xff262c44);
const deskLine = Color(0x1fffffff);
const deskSoft = clayMuted;
const deskLavender = clayLilac;
const selectedFill = Color(0xff24483f);
const selectedEdge = Color(0xb386efac);

/// Shared by the hover card and the workspace window.
const islandColors = [Color(0xff111528), Color(0xff1f294b), Color(0xff24483f)];
const islandStops = [0.0, .55, 1.0];
const shellGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: islandColors, stops: islandStops);

/// The surfaces. Each is a gradient plus the light it catches on top and the shadow it casts.
enum ClayTone {
  card([Color(0xff1b2140), Color(0xff1a2a3c)], clayText),
  control([Color(0xff262a3a), Color(0xff20222c)], clayText),
  alt([Color(0xff234640), Color(0xff1b3436)], clayText),
  selected([Color(0xff2c5549), selectedFill], islandGreen),
  action([Color(0xffa5f5c2), Color(0xff74e09c)], clayMintInk),
  peach([Color(0xffffd9c2), Color(0xfff0ab8f)], Color(0xff4a2618)),
  well([clayWell, Color(0xff131a30)], clayText);

  const ClayTone(this.colors, this.ink);
  final List<Color> colors;
  final Color ink;
}

/// Motion that respects "Gentler motion" in Settings and the Windows reduced-motion setting.
abstract final class Motion {
  static bool reduced = false;
  static const spring = Cubic(.22, 1.12, .36, 1);
  static const easeOut = Cubic(.2, .8, .2, 1);
  static Duration press = const Duration(milliseconds: 110);
  static Duration fast = const Duration(milliseconds: 160);
  static Duration base = const Duration(milliseconds: 260);
  static Duration open = const Duration(milliseconds: 420);
  static Duration of(Duration d) => reduced ? Duration.zero : d;
}

List<BoxShadow> clayShadow({bool deep = false, bool lifted = false}) => [
  BoxShadow(color: const Color(0x4d000010), blurRadius: deep ? 26 : (lifted ? 14 : 8), offset: Offset(0, deep ? 12 : (lifted ? 7 : 4))),
];

/// A clay surface: gradient body, a light lip on top and a soft shade underneath.
class Clay extends StatelessWidget {
  final Widget? child;
  final ClayTone tone;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool deep, lifted;
  final double? width, height;
  const Clay({super.key, this.child, this.tone = ClayTone.card, this.radius = 18, this.padding, this.deep = false, this.lifted = false, this.width, this.height});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final well = tone == ClayTone.well;
    return AnimatedContainer(
      duration: Motion.of(Motion.fast),
      curve: Motion.easeOut,
      width: width,
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: tone.colors, stops: const [0, .7]),
        border: Border.all(color: tone == ClayTone.selected ? selectedEdge : clayEdge),
        boxShadow: well ? null : clayShadow(deep: deep, lifted: lifted),
      ),
      // Inner light and shade: a lip along the top edge, shade at the bottom (or the reverse for a recessed well).
      foregroundDecoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: well
              ? const [Color(0x33000008), Color(0x00000008), Color(0x08ffffff)]
              : const [Color(0x12ffffff), Color(0x00ffffff), Color(0x14000008)],
          stops: const [0, .35, 1],
        ),
      ),
      child: child,
    );
  }
}

/// A pressable clay button: lifts a little on hover and squashes when pressed.
class ClayButton extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final ClayTone tone;
  final double radius;
  final EdgeInsetsGeometry padding;
  final String? tooltip;
  final double? width, height;
  const ClayButton({super.key, required this.child, this.onTap, this.tone = ClayTone.control, this.radius = 99, this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10), this.tooltip, this.width, this.height});

  @override
  State<ClayButton> createState() => _ClayButtonState();
}

class _ClayButtonState extends State<ClayButton> {
  bool hover = false, down = false;
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    Widget button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => down = true) : null,
        onTapCancel: () => setState(() => down = false),
        onTapUp: enabled ? (_) => setState(() => down = false) : null,
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: down ? .94 : 1,
          duration: Motion.of(Motion.press),
          curve: Motion.spring,
          child: AnimatedSlide(
            offset: hover && !down && enabled ? const Offset(0, -.03) : Offset.zero,
            duration: Motion.of(Motion.fast),
            curve: Motion.easeOut,
            child: Opacity(
              opacity: enabled ? 1 : .45,
              child: Clay(
                tone: widget.tone,
                radius: widget.radius,
                padding: widget.padding,
                lifted: hover && enabled,
                width: widget.width,
                height: widget.height,
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: widget.tone.ink, fontWeight: FontWeight.w600),
                  child: IconTheme.merge(data: IconThemeData(color: widget.tone.ink, size: 17), child: Center(widthFactor: 1, heightFactor: 1, child: widget.child)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.tooltip != null) button = Tooltip(message: widget.tooltip!, child: button);
    return Semantics(button: true, enabled: enabled, label: widget.tooltip, child: button);
  }
}

/// A row of clay choices with an animated selection, like the desktop "segmented" control.
class ClaySegmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  const ClaySegmented({super.key, required this.options, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Clay(
    tone: ClayTone.well,
    radius: 99,
    padding: const EdgeInsets.all(4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (v, label) in options)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: GestureDetector(
              onTap: () => onChanged(v),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: AnimatedContainer(
                  duration: Motion.of(Motion.base),
                  curve: Motion.spring,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: v == value ? LinearGradient(colors: ClayTone.selected.colors, begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                    boxShadow: v == value ? clayShadow() : null,
                  ),
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.of(Motion.fast),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: v == value ? islandGreen : clayMuted, fontFamily: appFont),
                    child: Text(label),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Fades and rises into place the first time it is shown; [index] staggers lists.
class Appear extends StatefulWidget {
  final Widget child;
  final int index;
  const Appear({super.key, required this.child, this.index = 0});
  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(vsync: this, duration: Motion.of(Motion.base));
  late final Animation<double> curve = CurvedAnimation(parent: controller, curve: Motion.easeOut);
  @override
  void initState() {
    super.initState();
    final delay = Motion.reduced ? 0 : (widget.index.clamp(0, 10) * 28);
    Future<void>.delayed(Duration(milliseconds: delay), () {
      if (mounted) controller.forward();
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: curve,
    child: SlideTransition(position: Tween(begin: const Offset(0, .12), end: Offset.zero).animate(curve), child: widget.child),
  );
}

/// Text that rolls when it changes (timer digits, results).
class RollingText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const RollingText(this.text, {super.key, required this.style});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, char) in text.split('').indexed)
        AnimatedSwitcher(
          duration: Motion.of(Motion.base),
          switchInCurve: Motion.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, animation) {
            final incoming = child.key == ValueKey('$i$char');
            return ClipRect(
              child: SlideTransition(
                position: Tween(begin: Offset(0, incoming ? .6 : -.6), end: Offset.zero).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
            );
          },
          child: Text(char, key: ValueKey('$i$char'), style: style),
        ),
    ],
  );
}

const _fieldBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(14)),
  borderSide: BorderSide(color: clayEdge),
);

final clayTheme = ThemeData(
  fontFamily: appFont,
  fontFamilyFallback: const ['Segoe UI', 'Arial'],
  colorScheme: const ColorScheme.dark(
    primary: clayMint,
    onPrimary: clayMintInk,
    secondary: clayLilac,
    onSecondary: clayBase,
    secondaryContainer: deskRaised,
    onSecondaryContainer: clayText,
    surface: Color(0xff1b2140),
    onSurface: clayText,
    onSurfaceVariant: clayMuted,
    surfaceContainerHighest: deskRaised,
    outline: clayEdge,
    outlineVariant: deskLine,
    error: clayDanger,
  ),
  scaffoldBackgroundColor: Colors.transparent,
  canvasColor: clayBase,
  dividerTheme: const DividerThemeData(color: deskLine, thickness: 1, space: 1),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontSize: 13, color: clayText),
    bodySmall: TextStyle(fontSize: 11, color: clayMuted),
    titleMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
  ),
  pageTransitionsTheme: const PageTransitionsTheme(builders: {
    TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
  }),
  appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, foregroundColor: clayText, surfaceTintColor: Colors.transparent, elevation: 0),
  dialogTheme: const DialogThemeData(
    backgroundColor: Color(0xff1b2140),
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24)), side: BorderSide(color: clayEdge)),
  ),
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: selectedFill,
    contentTextStyle: TextStyle(color: clayText, fontSize: 12),
    actionTextColor: clayMint,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)), side: BorderSide(color: clayEdge)),
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: clayWell,
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    hintStyle: TextStyle(color: clayFaint),
    labelStyle: TextStyle(color: clayMuted),
    border: _fieldBorder,
    enabledBorder: _fieldBorder,
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)), borderSide: BorderSide(color: islandGreen, width: 1.5)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: clayMint,
      foregroundColor: clayMintInk,
      elevation: 3,
      shadowColor: const Color(0xff000010),
      textStyle: const TextStyle(fontFamily: appFont, fontWeight: FontWeight.w700, fontSize: 12),
      minimumSize: const Size(40, 40),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: const StadiumBorder(),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      backgroundColor: const Color(0xff20222c),
      foregroundColor: clayText,
      textStyle: const TextStyle(fontFamily: appFont, fontSize: 12, fontWeight: FontWeight.w600),
      minimumSize: const Size(40, 40),
      side: const BorderSide(color: clayEdge),
      shape: const StadiumBorder(),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: clayMuted,
      textStyle: const TextStyle(fontFamily: appFont, fontSize: 12, fontWeight: FontWeight.w600),
      shape: const StadiumBorder(),
    ),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(foregroundColor: clayMuted, shape: const StadiumBorder()),
  ),
  segmentedButtonTheme: SegmentedButtonThemeData(
    style: SegmentedButton.styleFrom(
      backgroundColor: clayWell,
      selectedBackgroundColor: selectedFill,
      selectedForegroundColor: islandGreen,
      foregroundColor: clayMuted,
      side: const BorderSide(color: clayEdge),
      textStyle: const TextStyle(fontFamily: appFont, fontSize: 11, fontWeight: FontWeight.w600),
      shape: const StadiumBorder(),
    ),
  ),
  checkboxTheme: CheckboxThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)), side: const BorderSide(color: clayMuted)),
  sliderTheme: const SliderThemeData(activeTrackColor: clayMint, thumbColor: clayMint, inactiveTrackColor: clayWell),
  progressIndicatorTheme: const ProgressIndicatorThemeData(color: clayMint, linearTrackColor: clayWell),
  switchTheme: SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? clayMintInk : clayMuted),
    trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? clayMint : clayWell),
  ),
  tooltipTheme: const TooltipThemeData(
    decoration: BoxDecoration(color: deskRaised, borderRadius: BorderRadius.all(Radius.circular(10))),
    textStyle: TextStyle(color: clayText, fontSize: 11),
  ),
);

/// A clay card for list rows.
class ClayCard extends StatelessWidget {
  const ClayCard({super.key, required this.child, this.margin});
  final Widget child;
  final EdgeInsetsGeometry? margin;
  @override
  Widget build(BuildContext context) => Padding(
    padding: margin ?? const EdgeInsets.symmetric(vertical: 4),
    child: Clay(radius: 18, child: Material(type: MaterialType.transparency, borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias, child: child)),
  );
}

/// iOS-style liquid glass for the island. The window is see-through (Windows cannot clip its blur
/// to a pill, so the desktop shows clear); this paints a tint, the bright rim, the lensing sheen
/// across the top and a soft light that follows the pointer.
class LiquidGlass extends StatefulWidget {
  final Widget child;
  final double radius;
  final bool open;
  const LiquidGlass({super.key, required this.child, required this.radius, this.open = false});
  @override
  State<LiquidGlass> createState() => _LiquidGlassState();
}

class _LiquidGlassState extends State<LiquidGlass> {
  Offset? pointer;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (e) => setState(() => pointer = e.localPosition),
    onExit: (_) => setState(() => pointer = null),
    child: LayoutBuilder(
      builder: (context, size) {
        final r = BorderRadius.circular(math.min(widget.radius, size.maxHeight / 2));
        final p = pointer;
        final align = p == null || size.maxWidth == 0
            ? const Alignment(0, -1.4)
            : Alignment(p.dx / size.maxWidth * 2 - 1, p.dy / size.maxHeight * 2 - 1);
        return ClipRRect(
          borderRadius: r,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Pure black pill; the open card fades to navy and teal.
              AnimatedContainer(
                duration: Motion.of(Motion.open),
                curve: Motion.easeOut,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: widget.open ? islandColors : const [Colors.black, Colors.black, Colors.black],
                    stops: islandStops,
                  ),
                ),
              ),
              // Pointer light: slides with the mouse, like light through a lens.
              AnimatedAlign(
                alignment: align,
                duration: Motion.of(const Duration(milliseconds: 380)),
                curve: Motion.easeOut,
                child: FractionallySizedBox(
                  widthFactor: .9,
                  heightFactor: 1.6,
                  child: AnimatedOpacity(
                    opacity: p == null ? .55 : 1,
                    duration: Motion.of(Motion.base),
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(colors: [Color(0x0affffff), Color(0x00ffffff)]),
                      ),
                    ),
                  ),
                ),
              ),
              // Lensing sheen across the top edge.
              Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: .5,
                  widthFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: r,
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x08ffffff), Color(0x00ffffff)],
                      ),
                    ),
                  ),
                ),
              ),
              // Bright rim: light on the top-left, a softer catch on the bottom-right.
              IgnorePointer(child: CustomPaint(painter: _RimPainter(r, widget.open))),
              Material(type: MaterialType.transparency, child: widget.child),
            ],
          ),
        );
      },
    ),
  );
}

/// The purple-to-green edge of the open island, for the workspace window.
class IslandRim extends StatelessWidget {
  final Widget child;
  const IslandRim({super.key, required this.child});
  @override
  Widget build(BuildContext context) => CustomPaint(foregroundPainter: _RimPainter(BorderRadius.circular(8), true), child: child);
}

class _RimPainter extends CustomPainter {
  final BorderRadius radius;
  final bool open;
  _RimPainter(this.radius, this.open);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect.deflate(.75));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = open ? 1.6 : 1
        ..shader = LinearGradient(
          begin: open ? Alignment.centerLeft : Alignment.topLeft,
          end: open ? Alignment.centerRight : Alignment.bottomRight,
          colors: open
              ? const [islandPurple, Color(0xff6f9be8), Color(0xff6fd0b8), islandGreen]
              : const [Color(0x59ffffff), Color(0x14ffffff), Color(0x0affffff), Color(0x2effffff)],
          stops: [0, .35, .65, 1],
        ).createShader(rect),
    );
    // Inner glow just inside the rim gives the glass its thickness.
    canvas.drawRRect(
      radius.toRRect(rect.deflate(3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
        ..color = const Color(0x14ffffff),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.open != open;
}

/// A clay toggle: a sunken track with a raised knob that springs across.
class ClaySwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;
  const ClaySwitch({super.key, required this.value, this.onChanged, this.label});
  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      label: label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: enabled ? () => onChanged!(!value) : null,
          child: Opacity(
            opacity: enabled ? 1 : .45,
            child: AnimatedContainer(
              duration: Motion.of(Motion.base),
              curve: Motion.easeOut,
              width: 48,
              height: 28,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: value ? [const Color(0xff2b5c48), const Color(0xff3a7a5f)] : [clayWell, clayWell],
                ),
                border: Border.all(color: clayEdge),
              ),
              child: AnimatedAlign(
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                duration: Motion.of(Motion.open),
                curve: Motion.spring,
                child: Clay(tone: value ? ClayTone.action : ClayTone.control, radius: 99, width: 20, height: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
