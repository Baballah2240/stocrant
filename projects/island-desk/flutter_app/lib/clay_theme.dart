import 'package:material_ui/material_ui.dart';

const clayBase = Color(0xff27223f);
const clayMint = Color(0xffb6ebd4);
const clayMuted = Color(0xffd3c5e1);
const _ink = Color(0xfffcf4ff);
const _darkInk = Color(0xff2a1c3d);
const _lilac = Color(0xffdac7ff);
const _surface = Color(0xff3c3355);
const _edge = Color(0xff827099);
const _focus = Color(0xfff2d49f);

final clayTheme = ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: _lilac,
    brightness: Brightness.dark,
    primary: clayMint,
    onPrimary: const Color(0xff16372c),
    secondaryContainer: _lilac,
    onSecondaryContainer: _darkInk,
    surface: _surface,
    onSurface: _ink,
    onSurfaceVariant: clayMuted,
    outline: _edge,
  ),
  scaffoldBackgroundColor: Colors.transparent,
  appBarTheme: const AppBarTheme(
    backgroundColor: Color(0xff493d63),
    foregroundColor: _ink,
    surfaceTintColor: Colors.transparent,
    elevation: 3,
  ),
  navigationRailTheme: const NavigationRailThemeData(
    backgroundColor: clayBase,
    indicatorColor: _lilac,
    selectedIconTheme: IconThemeData(color: _darkInk),
  ),
  navigationDrawerTheme: const NavigationDrawerThemeData(
    backgroundColor: _surface,
    indicatorColor: _lilac,
  ),
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: Color(0xff302840),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      borderSide: BorderSide(color: _edge),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      borderSide: BorderSide(color: _focus, width: 2),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      elevation: 3,
      shadowColor: const Color(0xff201232),
      minimumSize: const Size(48, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      backgroundColor: const Color(0xff534468),
      foregroundColor: _ink,
      minimumSize: const Size(48, 48),
      side: const BorderSide(color: _edge),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  ),
);

class ClayCard extends StatelessWidget {
  const ClayCard({super.key, required this.child, this.margin});

  final Widget child;
  final EdgeInsetsGeometry? margin;

  static const _radius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin ?? const EdgeInsets.all(4),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        border: Border.all(color: _edge),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff64547d), Color(0xff4b3e60), _surface],
          stops: [0, .42, 1],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66201232),
            blurRadius: 12,
            offset: Offset(0, 6),
          ),
          BoxShadow(
            color: Color(0x22fff0ff),
            blurRadius: 4,
            offset: Offset(0, -1),
          ),
        ],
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
