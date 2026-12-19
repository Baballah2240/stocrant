import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Clay palette, from the desktop island's tokens (src/tokens.css): violet clay surfaces with
/// soft highlights and shadows, mint for actions, lilac for selection, peach for warmth.
const clayBase = Color(0xff27223f);
const clayMint = Color(0xffb6ebd4);
const clayMuted = Color(0xffd3c5e1);
const clayText = Color(0xfffcf4ff);
const clayInk = Color(0xff2a1c3d);
const clayMintInk = Color(0xff16372c);
const clayLilac = Color(0xffdac7ff);
const clayPeach = Color(0xffffcdb8);
const clayDanger = Color(0xffffbcb5);
const clayWell = Color(0xff302840);
const clayEdge = Color(0x64a597bf);
const clayFaint = Color(0xffb3a5c6); // quieter text
const clayFocus = Color(0xfff2d49f);

// Names used by older code.
const deskBackground = clayBase;
const deskPanel = clayWell;
const deskRaised = Color(0xff3c3355);
const deskBorder = clayEdge;
const deskLine = Color(0x40a597bf);
const deskText = clayText;
const deskSoft = clayMuted;
const deskLavender = clayLilac;

const shellGradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff4e426d), Color(0xff302849)], stops: [0, .72]);

/// The clay surfaces. Each is a gradient plus the light it catches on top and the shadow it casts.
enum ClayTone {
  card([Color(0xff534468), Color(0xff3c3355)], clayText),
  control([Color(0xff65547f), Color(0xff484062)], clayText),
  alt([Color(0xff45635e), Color(0xff304943)], clayText),
  selected([Color(0xffd8c4ff), Color(0xffb49ae7)], clayInk),
  action([Color(0xffd4ffe9), Color(0xffa4dac3)], clayMintInk),
  peach([Color(0xffffe2d2), Color(0xffe8ad9b)], Color(0xff4a2618)),
  well([Color(0xff2b2440), Color(0xff332b48)], clayText);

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
  BoxShadow(color: const Color(0x75140e2c), blurRadius: deep ? 26 : (lifted ? 14 : 8), offset: Offset(0, deep ? 12 : (lifted ? 7 : 4))),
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
        border: Border.all(color: well ? const Color(0x30a597bf) : clayEdge),
        boxShadow: well ? null : clayShadow(deep: deep, lifted: lifted),
      ),
      // Inner light and shade: a lip along the top edge, shade at the bottom (or the reverse for a recessed well).
      foregroundDecoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: well
              ? const [Color(0x40201232), Color(0x00201232), Color(0x10fff0ff)]
              : const [Color(0x30fff0ff), Color(0x00fff0ff), Color(0x2a201232)],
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
  const ClayButton({super.key, required this.child, this.onTap, this.tone = ClayTone.control, this.radius = 14, this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10), this.tooltip, this.width, this.height});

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
    radius: 14,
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
                    borderRadius: BorderRadius.circular(10),
                    gradient: v == value ? LinearGradient(colors: ClayTone.selected.colors, begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                    boxShadow: v == value ? clayShadow() : null,
                  ),
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.of(Motion.fast),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: v == value ? clayInk : clayMuted, fontFamily: 'Segoe UI Variable Display'),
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
  borderSide: BorderSide(color: Color(0x30a597bf)),
);

final clayTheme = ThemeData(
  fontFamily: 'Segoe UI Variable Display',
  fontFamilyFallback: const ['Segoe UI', 'Arial'],
  colorScheme: const ColorScheme.dark(
    primary: clayMint,
    onPrimary: clayMintInk,
    secondary: clayLilac,
    onSecondary: clayInk,
    secondaryContainer: Color(0xff65547f),
    onSecondaryContainer: clayText,
    surface: Color(0xff3c3355),
    onSurface: clayText,
    onSurfaceVariant: clayMuted,
    surfaceContainerHighest: Color(0xff484062),
    outline: clayEdge,
    outlineVariant: Color(0x40a597bf),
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
    backgroundColor: Color(0xff3c3355),
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24)), side: BorderSide(color: clayEdge)),
  ),
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Color(0xff45635e),
    contentTextStyle: TextStyle(color: clayText, fontSize: 12),
    actionTextColor: clayMint,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)), side: BorderSide(color: clayEdge)),
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: clayWell,
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    hintStyle: TextStyle(color: Color(0xff9d8fb2)),
    labelStyle: TextStyle(color: clayMuted),
    border: _fieldBorder,
    enabledBorder: _fieldBorder,
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)), borderSide: BorderSide(color: clayFocus, width: 1.5)),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: clayMint,
      foregroundColor: clayMintInk,
      elevation: 3,
      shadowColor: const Color(0xff140e2c),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
      minimumSize: const Size(40, 40),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      backgroundColor: const Color(0xff534468),
      foregroundColor: clayText,
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      minimumSize: const Size(40, 40),
      side: const BorderSide(color: clayEdge),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: clayMuted,
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(foregroundColor: clayMuted, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
  ),
  segmentedButtonTheme: SegmentedButtonThemeData(
    style: SegmentedButton.styleFrom(
      backgroundColor: clayWell,
      selectedBackgroundColor: clayLilac,
      selectedForegroundColor: clayInk,
      foregroundColor: clayMuted,
      side: const BorderSide(color: clayEdge),
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
    decoration: BoxDecoration(color: Color(0xff65547f), borderRadius: BorderRadius.all(Radius.circular(10))),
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
  const LiquidGlass({super.key, required this.child, required this.radius});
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
              // Tint: dark enough to read on any wallpaper, clear enough to see the blur.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [const Color(0xff2a2240).withValues(alpha: .62), const Color(0xff1c1630).withValues(alpha: .76)],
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
                        gradient: RadialGradient(colors: [Color(0x2effffff), Color(0x00ffffff)]),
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
                        colors: [Color(0x26ffffff), Color(0x00ffffff)],
                      ),
                    ),
                  ),
                ),
              ),
              // Bright rim: light on the top-left, a softer catch on the bottom-right.
              IgnorePointer(child: CustomPaint(painter: _RimPainter(r))),
              Material(type: MaterialType.transparency, child: widget.child),
            ],
          ),
        );
      },
    ),
  );
}

class _RimPainter extends CustomPainter {
  final BorderRadius radius;
  _RimPainter(this.radius);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect.deflate(.75));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xb3ffffff), Color(0x1fffffff), Color(0x14ffffff), Color(0x66ffffff)],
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
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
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
                  colors: value ? [const Color(0xff2f5a4c), const Color(0xff3f7563)] : [const Color(0xff251f36), clayWell],
                ),
                border: Border.all(color: clayEdge),
              ),
              child: AnimatedAlign(
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                duration: Motion.of(Motion.open),
                curve: Motion.spring,
                child: Clay(tone: value ? ClayTone.action : ClayTone.selected, radius: 99, width: 20, height: 20),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small glass button for the island: a clear pill with a bright rim that brightens on hover.
class GlassChip extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool round;
  const GlassChip({super.key, required this.child, this.onTap, this.tooltip}) : round = false;
  const GlassChip.icon({super.key, required this.child, this.onTap, this.tooltip}) : round = true;
  @override
  State<GlassChip> createState() => _GlassChipState();
}

class _GlassChipState extends State<GlassChip> {
  bool hover = false, down = false;
  @override
  Widget build(BuildContext context) {
    Widget chip = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => down = true),
        onTapCancel: () => setState(() => down = false),
        onTapUp: (_) => setState(() => down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: down ? .92 : hover ? 1.05 : 1,
          duration: Motion.of(Motion.fast),
          curve: Motion.spring,
          child: AnimatedContainer(
            duration: Motion.of(Motion.fast),
            width: widget.round ? 38 : null,
            height: widget.round ? 38 : null,
            padding: widget.round ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: Colors.white.withValues(alpha: hover ? .2 : .1),
              border: Border.all(color: Colors.white.withValues(alpha: hover ? .5 : .28)),
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: clayText, fontSize: 12, fontWeight: FontWeight.w600),
                child: IconTheme.merge(data: const IconThemeData(color: clayText, size: 20), child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.tooltip != null) chip = Tooltip(message: widget.tooltip!, child: chip);
    return Semantics(button: true, label: widget.tooltip, child: chip);
  }
}
