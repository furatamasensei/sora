import 'package:material_ui/material_ui.dart';

const _seed = Color(0xFF8E7CC3);

/// The brand purple at full depth: the dark scheme's primary is a pale lilac, too faint for the one main action.
final _deep = ColorScheme.fromSeed(seedColor: _seed).primary;

/// The screen's one main action as a round icon button (the chat's send): deep purple with white, in both themes.
final strongAction = IconButton.styleFrom(backgroundColor: _deep, foregroundColor: Colors.white);

/// The voice-mode stop button: rich red with white icon in both light and dark themes.
final stopAction = IconButton.styleFrom(backgroundColor: const Color(0xFFE53935), foregroundColor: Colors.white);

/// The green of a day whose medicines are all taken (the Obat date strip): deep on light, light on dark, so it reads
/// on the strip's circles either way.
Color doneMark(ColorScheme c) => c.brightness == Brightness.dark ? const Color(0xFF63D68B) : const Color(0xFF2E7D32);

final lightTheme = _lines(ThemeData(colorSchemeSeed: _seed, fontFamily: 'Inter'));

/// Inter at its own spacing: Material 3's letter spacing (0.1-0.5) is tuned for Roboto and spread Inter's words
/// apart (measured on the phone: word gaps 25 px instead of 22 px at 16 sp).

/// AMOLED black background; raised surfaces (drawer, cards) keep the scheme's dark greys to stand apart.
final darkTheme = _lines(
  ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark).copyWith(surface: Colors.black),
    scaffoldBackgroundColor: Colors.black,
    fontFamily: 'Inter',
  ),
);

/// One line colour for dividers and the to-do tree lines: half the outline over the page, made opaque (where strokes
/// meet they would otherwise add up to a darker spot). Read it as `Theme.of(context).dividerColor`.
ThemeData _lines(ThemeData t) {
  final line = Color.alphaBlend(t.colorScheme.outlineVariant.withValues(alpha: 0.5), t.scaffoldBackgroundColor);
  return t.copyWith(
    textTheme: _tight(t.textTheme),
    primaryTextTheme: _tight(t.primaryTextTheme),
    dividerColor: line,
    dividerTheme: t.dividerTheme.copyWith(color: line),
    chipTheme: _chips(t.colorScheme),
    appBarTheme: _bar(t.scaffoldBackgroundColor),
    inputDecorationTheme: _fields(t.colorScheme),
    segmentedButtonTheme: _segments(t.colorScheme),
    switchTheme: _switches(t.colorScheme),
    checkboxTheme: _checkboxes(t.colorScheme),
    dropdownMenuTheme: DropdownMenuThemeData(inputDecorationTheme: _fields(t.colorScheme), menuStyle: _menu(t.colorScheme)),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: t.colorScheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      inputDecorationTheme: _fields(t.colorScheme),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: t.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      hourMinuteShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      dayPeriodShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      dayPeriodBorderSide: BorderSide.none,
      inputDecorationTheme: _fields(t.colorScheme),
    ),
  );
}

/// Form fields in the composer's look: its surface colour, round corners, no line at rest; a quiet ring shows focus
/// and errors. Labels sit above the field (`LabeledField`), never floating inside it.
/// A field drawn on a surface of its own (the composer pill, an app-bar search, a note's title): none of the theme's
/// fill, border or focus ring, which only a [border] of none does not remove (the theme's focused border still wins).
InputDecoration bareField({String? hintText, bool isDense = false, EdgeInsetsGeometry? contentPadding}) => InputDecoration(
  hintText: hintText,
  isDense: isDense,
  contentPadding: contentPadding,
  filled: false,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  errorBorder: InputBorder.none,
  focusedErrorBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
);

InputDecorationTheme _fields(ColorScheme c) {
  OutlineInputBorder ring(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(20),
    borderSide: width == 0 ? BorderSide.none : BorderSide(color: color, width: width),
  );
  return InputDecorationTheme(
    filled: true,
    fillColor: c.surfaceContainerHigh,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    floatingLabelBehavior: FloatingLabelBehavior.never,
    hintStyle: TextStyle(color: c.onSurfaceVariant),
    prefixIconColor: c.onSurfaceVariant,
    suffixIconColor: c.onSurfaceVariant,
    border: ring(c.primary, 0),
    enabledBorder: ring(c.primary, 0),
    disabledBorder: ring(c.primary, 0),
    focusedBorder: ring(c.primary, 1.5),
    errorBorder: ring(c.error, 1),
    focusedErrorBorder: ring(c.error, 1.5),
  );
}

/// Choices as one rounded track in the field colour; the picked one is filled, without a check mark (set
/// `showSelectedIcon: false`) or lines between segments.
SegmentedButtonThemeData _segments(ColorScheme c) => SegmentedButtonThemeData(
  style: ButtonStyle(
    shape: const WidgetStatePropertyAll(StadiumBorder()),
    side: const WidgetStatePropertyAll(BorderSide.none),
    backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.secondaryContainer : c.surfaceContainerHigh),
    foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onSecondaryContainer : c.onSurfaceVariant),
  ),
);

SwitchThemeData _switches(ColorScheme c) => SwitchThemeData(
  trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.surfaceContainerHighest),
  thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.onSurfaceVariant),
);

CheckboxThemeData _checkboxes(ColorScheme c) => CheckboxThemeData(
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
  side: BorderSide.none,
  fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.surfaceContainerHighest),
);

MenuStyle _menu(ColorScheme c) => MenuStyle(
  backgroundColor: WidgetStatePropertyAll(c.surfaceContainerHigh),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
);

/// How far content fades into the page at an edge (the chat's top and bottom, every page's bar).
const fadeHeight = 40.0;

/// [page] at an edge fading to clear along [begin] → [end], by an ease (smoothstep) rather than a straight ramp: a
/// straight 24 dp ramp ended in a hard line where text met the solid colour.
LinearGradient pageFade(Color page, {Alignment begin = Alignment.topCenter, Alignment end = Alignment.bottomCenter}) {
  const n = 8;
  final stops = [for (var i = 0; i <= n; i++) i / n];
  return LinearGradient(
    begin: begin,
    end: end,
    stops: stops,
    colors: [for (final t in stops) page.withValues(alpha: page.a * (1 - t * t * (3 - 2 * t)))],
  );
}

/// Every page's top bar as the chat's: the page colour, never tinted when content scrolls under it. The fade below it
/// shows only while content is scrolled under (`FadeAppBar` sets its opacity).
AppBarTheme _bar(Color page) =>
    AppBarTheme(backgroundColor: page, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0, elevation: 0, shape: FadeBelow(page));

/// A plain rectangle that also paints a fade from [color] to clear just under itself, at [opacity]: the bar is painted
/// over the page's body (Scaffold paints its app bar last, and an app bar does not clip), so the body fades into it.
class FadeBelow extends ShapeBorder {
  const FadeBelow(this.color, {this.opacity = 0});
  final Color color;
  final double opacity;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => Path()..addRect(rect);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => Path()..addRect(rect);
  @override
  ShapeBorder scale(double t) => this;

  // Material animates its shape: the fade eases in and out instead of popping
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is FadeBelow ? FadeBelow(color, opacity: a.opacity + (opacity - a.opacity) * t) : super.lerpFrom(a, t);
  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is FadeBelow ? FadeBelow(b.color, opacity: opacity + (b.opacity - opacity) * t) : super.lerpTo(b, t);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (opacity <= 0) return;
    final below = Rect.fromLTWH(rect.left, rect.bottom, rect.width, fadeHeight);
    canvas.drawRect(below, Paint()..shader = pageFade(color.withValues(alpha: color.a * opacity)).createShader(below));
  }

  @override
  bool operator ==(Object other) => other is FadeBelow && other.color == color && other.opacity == opacity;
  @override
  int get hashCode => Object.hash(color, opacity);
}

TextTheme _tight(TextTheme x) => x.copyWith(
  displayLarge: x.displayLarge?.copyWith(letterSpacing: 0),
  displayMedium: x.displayMedium?.copyWith(letterSpacing: 0),
  displaySmall: x.displaySmall?.copyWith(letterSpacing: 0),
  headlineLarge: x.headlineLarge?.copyWith(letterSpacing: 0),
  headlineMedium: x.headlineMedium?.copyWith(letterSpacing: 0),
  headlineSmall: x.headlineSmall?.copyWith(letterSpacing: 0),
  titleLarge: x.titleLarge?.copyWith(letterSpacing: 0),
  titleMedium: x.titleMedium?.copyWith(letterSpacing: 0),
  titleSmall: x.titleSmall?.copyWith(letterSpacing: 0),
  bodyLarge: x.bodyLarge?.copyWith(letterSpacing: 0),
  bodyMedium: x.bodyMedium?.copyWith(letterSpacing: 0),
  bodySmall: x.bodySmall?.copyWith(letterSpacing: 0),
  labelLarge: x.labelLarge?.copyWith(letterSpacing: 0),
  labelMedium: x.labelMedium?.copyWith(letterSpacing: 0),
  labelSmall: x.labelSmall?.copyWith(letterSpacing: 0),
);

/// The app's one chip look, for every Material chip (Filter/Choice/Action/Input): a borderless pill on a soft fill,
/// selection shown by the fill alone (no checkmark). Chips take it from here; do not restyle them per screen.
ChipThemeData _chips(ColorScheme c) => ChipThemeData(
  shape: const StadiumBorder(),
  side: BorderSide.none,
  backgroundColor: c.surfaceContainerHigh,
  selectedColor: c.primaryContainer,
  showCheckmark: false,
  deleteIconColor: c.onSurfaceVariant,
);
