import 'package:material_ui/material_ui.dart';

/// The desk palette, matching the Electron island (src/style.css, src/tokens.css):
/// near-black panels, quiet grey text, mint and lavender accents.
const deskBackground = Color(0xff09090b);
const deskPanel = Color(0xff141416);
const deskRaised = Color(0xff1d1d23);
const deskBorder = Color(0xff28282c);
const deskLine = Color(0xff222225);
const deskText = Color(0xfff4f4f6);
const deskSoft = Color(0xffb5b5bb);
const deskLavender = Color(0xffdac7ff);

// Older names, still used across the pages.
const clayBase = deskBackground;
const clayMint = Color(0xffb6ebd4);
const clayMuted = Color(0xff888891);

const _fieldBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(9)),
  borderSide: BorderSide(color: Color(0xff2c2c30)),
);

final clayTheme = ThemeData(
  fontFamily: 'Segoe UI Variable Display',
  fontFamilyFallback: const ['Segoe UI', 'Arial'],
  colorScheme: const ColorScheme.dark(
    primary: clayMint,
    onPrimary: Color(0xff17251b),
    secondary: deskLavender,
    onSecondary: Color(0xff1b1530),
    secondaryContainer: Color(0xff2a2a2f),
    onSecondaryContainer: deskText,
    surface: deskPanel,
    onSurface: deskText,
    onSurfaceVariant: clayMuted,
    surfaceContainerHighest: deskRaised,
    outline: Color(0xff35353e),
    outlineVariant: deskBorder,
    error: Color(0xffe8aa94),
  ),
  scaffoldBackgroundColor: deskBackground,
  canvasColor: deskBackground,
  dividerTheme: const DividerThemeData(color: deskLine, thickness: 1, space: 1),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(fontSize: 13, color: deskText),
    bodySmall: TextStyle(fontSize: 11, color: clayMuted),
    titleMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: deskBackground,
    foregroundColor: deskText,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
  ),
  navigationDrawerTheme: const NavigationDrawerThemeData(
    backgroundColor: deskPanel,
    indicatorColor: Color(0xff2a2a2f),
  ),
  dialogTheme: const DialogThemeData(
    backgroundColor: Color(0xff161619),
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      side: BorderSide(color: deskBorder),
    ),
  ),
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: Color(0xff29352e),
    contentTextStyle: TextStyle(color: Color(0xffd9efdf), fontSize: 12),
    actionTextColor: clayMint,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      side: BorderSide(color: Color(0xff435949)),
    ),
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: Color(0xff19191c),
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    hintStyle: TextStyle(color: Color(0xff696970)),
    labelStyle: TextStyle(color: clayMuted),
    border: _fieldBorder,
    enabledBorder: _fieldBorder,
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(9)),
      borderSide: BorderSide(color: clayMint),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: clayMint,
      foregroundColor: const Color(0xff17251b),
      textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
      minimumSize: const Size(40, 40),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      backgroundColor: const Color(0xff1e1e26),
      foregroundColor: deskText,
      textStyle: const TextStyle(fontSize: 12),
      minimumSize: const Size(40, 40),
      side: const BorderSide(color: Color(0xff35353f)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xffa7a7af),
      textStyle: const TextStyle(fontSize: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(
      foregroundColor: const Color(0xff85858e),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
  ),
  segmentedButtonTheme: SegmentedButtonThemeData(
    style: SegmentedButton.styleFrom(
      backgroundColor: const Color(0xff17171d),
      selectedBackgroundColor: const Color(0xff30303a),
      selectedForegroundColor: const Color(0xffe4e3f0),
      foregroundColor: clayMuted,
      side: const BorderSide(color: Color(0xff29292f)),
      textStyle: const TextStyle(fontSize: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  ),
  checkboxTheme: CheckboxThemeData(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    side: const BorderSide(color: Color(0xff53535e)),
  ),
  sliderTheme: const SliderThemeData(activeTrackColor: clayMint, thumbColor: clayMint, inactiveTrackColor: Color(0xff2a2a2f)),
  progressIndicatorTheme: const ProgressIndicatorThemeData(color: clayMint, linearTrackColor: Color(0xff24272a)),
  switchTheme: SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? const Color(0xff17251b) : clayMuted),
    trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? clayMint : const Color(0xff2a2a2f)),
  ),
  tooltipTheme: const TooltipThemeData(
    decoration: BoxDecoration(color: Color(0xff2a2a2f), borderRadius: BorderRadius.all(Radius.circular(6))),
    textStyle: TextStyle(color: deskText, fontSize: 11),
  ),
);

/// A flat row/card on the near-black panel, like the old note and history cards.
class ClayCard extends StatelessWidget {
  const ClayCard({super.key, required this.child, this.margin});

  final Widget child;
  final EdgeInsetsGeometry? margin;

  static const _radius = BorderRadius.all(Radius.circular(12));

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin ?? const EdgeInsets.symmetric(vertical: 3),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        color: const Color(0xff141417),
        border: Border.all(color: const Color(0xff26262d)),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: _radius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    ),
  );
}
