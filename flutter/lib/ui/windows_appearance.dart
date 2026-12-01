import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'apple_theme.dart';
import '../core/windows_appearance_preferences.dart';

class WindowsBackdropPreset {
  final String id;
  final String name;
  final List<Color> colors;
  final bool dark;
  const WindowsBackdropPreset(this.id, this.name, this.colors,
      {this.dark = false});
}

const windowsBackdropPresets = [
  WindowsBackdropPreset(
    'obsidian',
    '静谧曜石',
    [
      Color(0xFF0C0F14),
      Color(0xFF171E2B),
      Color(0xFF10141B),
      Color(0xFF121720),
    ],
    dark: true,
  ),
  WindowsBackdropPreset(
    'slate',
    '冷岩青灰',
    [
      Color(0xFF131820),
      Color(0xFF1E2736),
      Color(0xFF171D27),
      Color(0xFF161C26),
    ],
    dark: true,
  ),
  WindowsBackdropPreset(
    'midnight',
    '深海墨蓝',
    [
      Color(0xFF0A111D),
      Color(0xFF14243A),
      Color(0xFF0E1726),
      Color(0xFF0D1624),
    ],
    dark: true,
  ),
  WindowsBackdropPreset(
    'ink',
    '松墨暗灰',
    [
      Color(0xFF0F1413),
      Color(0xFF1A2523),
      Color(0xFF121918),
      Color(0xFF131A19),
    ],
    dark: true,
  ),
  WindowsBackdropPreset(
    'paper',
    '素净宣白',
    [
      Color(0xFFF5F6F8),
      Color(0xFFE9ECF2),
      Color(0xFFEFF1F5),
      Color(0xFFECEFF4),
    ],
  ),
  WindowsBackdropPreset(
    'mist',
    '晨雾暖灰',
    [
      Color(0xFFF4F2EE),
      Color(0xFFE9E5DD),
      Color(0xFFEEEBE5),
      Color(0xFFEBE8E2),
    ],
  ),
];

/// Muted tonal fallbacks for legacy V4 preset IDs restored from older backups.
const _legacyWindowsBackdropPresets = [
  WindowsBackdropPreset('dusk', '静雾浅灰', [
    Color(0xFFF1F2F6),
    Color(0xFFE5E7F0),
    Color(0xFFECEDF2),
    Color(0xFFE7E9F0),
  ]),
  WindowsBackdropPreset('sea', '浅海雾灰', [
    Color(0xFFEEF3F7),
    Color(0xFFE1EAF2),
    Color(0xFFE9EFF5),
    Color(0xFFE3EBF2),
  ]),
  WindowsBackdropPreset('sunset', '暖砂米白', [
    Color(0xFFF4F0EC),
    Color(0xFFEBE3DC),
    Color(0xFFEFEAE4),
    Color(0xFFEAE3DC),
  ]),
  WindowsBackdropPreset('forest', '淡松烟灰', [
    Color(0xFFEEF2F0),
    Color(0xFFE2EAE6),
    Color(0xFFE9EEEC),
    Color(0xFFE3EAE7),
  ]),
  WindowsBackdropPreset('rose', '淡藕素白', [
    Color(0xFFF3F0F2),
    Color(0xFFEAE3E8),
    Color(0xFFEEEAEF),
    Color(0xFFE9E3E8),
  ]),
];

const String defaultWindowsPresetId = 'obsidian';

WindowsBackdropPreset _findWindowsPreset(String id) {
  for (final p in windowsBackdropPresets) {
    if (p.id == id) return p;
  }
  for (final p in _legacyWindowsBackdropPresets) {
    if (p.id == id) return p;
  }
  return windowsBackdropPresets.first;
}

bool _isKnownWindowsPreset(String id) =>
    windowsBackdropPresets.any((p) => p.id == id) ||
    _legacyWindowsBackdropPresets.any((p) => p.id == id);

/// Windows-only preferences. Managed wallpaper copies never reference the original file.
class WindowsAppearance extends ChangeNotifier {
  final Directory directory;
  SharedPreferences? _preferences;
  String presetId = defaultWindowsPresetId;
  String imagePath = '';
  String importedImagePath = '';
  String mode = 'auto';
  double brightness = 1;
  double blur = 0;
  double imageLuminance = .5;
  String position = 'center';
  bool importing = false;
  bool _disposed = false;
  Future<void> _writeQueue = Future.value();
  static const prefix = 'windows_v4_';

  WindowsAppearance(this.directory);

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  WindowsBackdropPreset get preset => _findWindowsPreset(presetId);
  bool get hasImage => imagePath.isNotEmpty;
  String get label => hasImage ? '我的图片' : preset.name;
  bool get dark =>
      mode == 'dark' ||
      (mode == 'auto' &&
          (hasImage
              ? imageLuminance * brightness < .42
              : preset.dark || brightness < .63));

  Future<void> load() async {
    final prefs = _preferences = await SharedPreferences.getInstance();
    String string(String key, String fallback) =>
        prefs.get('$prefix$key') is String
            ? prefs.get('$prefix$key') as String
            : fallback;
    double number(String key, double fallback) {
      final value = prefs.get('$prefix$key');
      return value is num && value.isFinite ? value.toDouble() : fallback;
    }

    presetId = string('preset', defaultWindowsPresetId);
    if (!_isKnownWindowsPreset(presetId)) presetId = defaultWindowsPresetId;
    mode = string('mode', 'auto');
    if (!['auto', 'light', 'dark'].contains(mode)) mode = 'auto';
    brightness = number('brightness', 1).clamp(.35, 1.1);
    blur = number('blur', 0).clamp(0, 40);
    position = string('position', 'center');
    if (!['top', 'center', 'bottom'].contains(position)) position = 'center';
    imageLuminance = number('luminance', .5).clamp(0, 1);
    final saved = string('image', '');
    imagePath = saved.isNotEmpty && await File(saved).exists() ? saved : '';
    final imported = string('imported_image', imagePath);
    importedImagePath =
        imported.isNotEmpty && await File(imported).exists() ? imported : '';
    _changed();
  }

  Future<void> save() {
    final values = (
      presetId,
      mode,
      brightness,
      blur,
      position,
      imagePath,
      imageLuminance,
      importedImagePath
    );
    _writeQueue = _writeQueue.catchError((Object _) {}).then((_) async {
      final prefs = _preferences ??= await SharedPreferences.getInstance();
      final results = await Future.wait([
        prefs.setString('${prefix}preset', values.$1),
        prefs.setString('${prefix}mode', values.$2),
        prefs.setDouble('${prefix}brightness', values.$3),
        prefs.setDouble('${prefix}blur', values.$4),
        prefs.setString('${prefix}position', values.$5),
        prefs.setString('${prefix}image', values.$6),
        prefs.setDouble('${prefix}luminance', values.$7),
        prefs.setString('${prefix}imported_image', values.$8),
      ]);
      if (results.contains(false)) throw const FileSystemException('背景设置无法保存');
    });
    return _writeQueue;
  }

  void preview(
      {String? preset,
      String? theme,
      double? light,
      double? softness,
      String? alignment}) {
    if (preset != null) {
      presetId = preset;
      imagePath = '';
      blur = 0;
    }
    if (theme != null) mode = theme;
    if (light != null) brightness = light.clamp(.35, 1.1);
    if (softness != null) blur = softness.clamp(0, 40);
    if (alignment != null) position = alignment;
    _changed();
  }

  Future<void> selectPreset(String id) async {
    if (importing) return;
    final previous = (presetId, imagePath, blur);
    preview(preset: id);
    try {
      await save();
    } catch (_) {
      presetId = previous.$1;
      imagePath = previous.$2;
      blur = previous.$3;
      _changed();
      rethrow;
    }
  }

  Future<void> useImportedImage() async {
    if (importing || importedImagePath.isEmpty) return;
    final previous = imagePath;
    imagePath = importedImagePath;
    try {
      await save();
    } catch (_) {
      imagePath = previous;
      rethrow;
    }
    _changed();
  }

  Future<void> importImage(String path) async {
    if (importing) return;
    importing = true;
    _changed();
    ui.Codec? codec;
    ui.Image? decoded;
    try {
      final source = File(path);
      if (await source.length() > 20 * 1024 * 1024) {
        throw const FormatException('请选择小于 20 MB 的图片');
      }
      final bytes = await source.readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final ratio = (2560 /
                (descriptor.width > descriptor.height
                    ? descriptor.width
                    : descriptor.height))
            .clamp(0.0, 1.0);
        codec = await descriptor.instantiateCodec(
            targetWidth: (descriptor.width * ratio).round().clamp(1, 2560),
            targetHeight: (descriptor.height * ratio).round().clamp(1, 2560));
        decoded = (await codec.getNextFrame()).image;
      } finally {
        descriptor.dispose();
        buffer.dispose();
      }
      final rgba = await decoded.toByteData();
      double luminance = 0;
      int samples = 0;
      if (rgba != null) {
        final data = rgba.buffer.asUint8List();
        final step = ((data.length ~/ 4096) ~/ 4 + 1) * 4;
        for (int i = 0; i + 3 < data.length; i += step) {
          luminance +=
              (.2126 * data[i] + .7152 * data[i + 1] + .0722 * data[i + 2]) /
                  255;
          samples++;
        }
      }
      final png = await decoded.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw const FormatException('无法读取这张图片');
      final folder = Directory('${directory.path}/windows-backgrounds');
      await folder.create(recursive: true);
      final target = File(
          '${folder.path}/background-${DateTime.now().microsecondsSinceEpoch}.png');
      await target.writeAsBytes(png.buffer.asUint8List(), flush: true);
      final oldPath = imagePath;
      final oldImported = importedImagePath;
      final oldLuminance = imageLuminance;
      final oldBlur = blur;
      imagePath = target.path;
      importedImagePath = target.path;
      imageLuminance = samples == 0 ? .5 : luminance / samples;
      blur = 8;
      try {
        await save();
      } catch (_) {
        imagePath = oldPath;
        importedImagePath = oldImported;
        imageLuminance = oldLuminance;
        blur = oldBlur;
        await target.delete();
        rethrow;
      }
      await _deleteManagedImage(oldPath);
      if (oldImported != oldPath) await _deleteManagedImage(oldImported);
    } finally {
      decoded?.dispose();
      codec?.dispose();
      importing = false;
      _changed();
    }
  }

  Future<void> _deleteManagedImage(String path) async {
    final folder = Directory('${directory.path}/windows-backgrounds')
        .absolute
        .uri
        .normalizePath()
        .toString()
        .toLowerCase();
    if (path.isEmpty ||
        File(path)
                .parent
                .absolute
                .uri
                .normalizePath()
                .toString()
                .toLowerCase() !=
            folder) return;
    try {
      await File(path).delete();
    } on FileSystemException {
      /* An unused wallpaper is safe to leave for later cleanup. */
    }
  }

  Future<void> removeImage() async {
    if (importing) return;
    final oldPath = imagePath;
    final oldImported = importedImagePath;
    final oldBlur = blur;
    imagePath = '';
    importedImagePath = '';
    blur = 0;
    try {
      await save();
    } catch (_) {
      imagePath = oldPath;
      importedImagePath = oldImported;
      blur = oldBlur;
      rethrow;
    }
    await _deleteManagedImage(oldPath);
    if (oldImported != oldPath) await _deleteManagedImage(oldImported);
    _changed();
  }

  Future<void> reset() async {
    if (importing) return;
    imagePath = '';
    presetId = defaultWindowsPresetId;
    mode = 'auto';
    brightness = 1;
    blur = 0;
    position = 'center';
    await save();
    _changed();
  }
}

class WindowsAppearanceScope extends InheritedNotifier<WindowsAppearance> {
  const WindowsAppearanceScope(
      {super.key, required WindowsAppearance controller, required super.child})
      : super(notifier: controller);
  static WindowsAppearance? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WindowsAppearanceScope>()
      ?.notifier;
  static WindowsAppearance of(BuildContext context) => maybeOf(context)!;
}

/// Native Windows 11 DWM bridge synchronizing immersive dark mode, rounded
/// window corners, caption/border colors, and Mica Alt system backdrop.
class WindowsDwmBridge {
  static const MethodChannel _channel =
      MethodChannel('marco_movie/windows_dwm');
  static (bool, bool, int)? _lastSynced;

  @visibleForTesting
  static void resetForTesting() => _lastSynced = null;

  static void sync({
    required bool dark,
    bool fullscreen = false,
    int backdrop = 4,
  }) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    final next = (dark, fullscreen, backdrop);
    if (_lastSynced == next) return;
    _lastSynced = next;
    unawaited(
      _channel.invokeMethod<Object?>('syncAppearance', <String, Object>{
        'dark': dark,
        'fullscreen': fullscreen,
        'backdrop': backdrop,
      }).catchError((Object _) => null),
    );
  }
}

/// Shared ambient color bloom projected by the active featured title onto
/// [WindowsBackdrop], giving the Apple TV shell subtle atmospheric depth.
class WindowsAmbientAura {
  static final ValueNotifier<Color?> color = ValueNotifier<Color?>(null);

  static Color paletteForTitle(String seed) {
    if (seed.trim().isEmpty) return const Color(0xFF2E5EA8);
    var hash = 2166136261;
    for (final unit in seed.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    const palette = <Color>[
      Color(0xFF2B62C9),
      Color(0xFF1F7A8C),
      Color(0xFF5A4FCF),
      Color(0xFF9B4D74),
      Color(0xFF2D6A4F),
      Color(0xFFB5653B),
      Color(0xFF3A5A9B),
    ];
    return palette[hash % palette.length];
  }
}

class WindowsAppearanceHost extends StatefulWidget {
  final Directory directory;
  final Widget child;
  const WindowsAppearanceHost(
      {super.key, required this.directory, required this.child});
  @override
  State<WindowsAppearanceHost> createState() => _WindowsAppearanceHostState();
}

class _WindowsAppearanceHostState extends State<WindowsAppearanceHost> {
  late final WindowsAppearance controller = WindowsAppearance(widget.directory);
  @override
  void initState() {
    super.initState();
    WindowsAppearancePreferences.revision.addListener(_reload);
    controller.addListener(_syncNativeDwm);
    GlassworkBackdrop.reduceTransparency.addListener(_syncNativeDwm);
    controller.load().then((_) => _syncNativeDwm()).catchError((Object _) {
      // An unavailable preference store must not prevent the app from opening.
    });
  }

  void _reload() {
    controller.load().then((_) => _syncNativeDwm()).catchError((Object _) {});
  }

  void _syncNativeDwm() {
    if (!mounted) return;
    final opaque = GlassworkBackdrop.reduceTransparency.value;
    WindowsDwmBridge.sync(
      dark: controller.dark,
      backdrop: opaque || controller.hasImage ? 1 : 4,
    );
  }

  @override
  void dispose() {
    WindowsAppearancePreferences.revision.removeListener(_reload);
    controller.removeListener(_syncNativeDwm);
    GlassworkBackdrop.reduceTransparency.removeListener(_syncNativeDwm);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WindowsAppearanceScope(
      controller: controller,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final dark = controller.dark;
          const fontStack = <String>[
            'Segoe UI Variable',
            'Segoe UI',
            'Microsoft YaHei UI',
            'PingFang SC',
            'sans-serif',
          ];
          final scheme = ColorScheme.fromSeed(
              seedColor: dark
                  ? const Color(0xFF549DFF)
                  : const Color(0xFF2563EB),
              brightness: dark ? Brightness.dark : Brightness.light);
          final baseTheme = Theme.of(context);
          final theme = baseTheme.copyWith(
            brightness: dark ? Brightness.dark : Brightness.light,
            colorScheme: scheme,
            scaffoldBackgroundColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            hoverColor: dark
                ? Colors.white.withValues(alpha: 0.06)
                : const Color(0x0A0F172A),
            dividerColor: dark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0x140F172A),
            tooltipTheme: TooltipThemeData(
              waitDuration: const Duration(milliseconds: 420),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: dark
                    ? const Color(0xF0111620)
                    : const Color(0xF218212F),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.8,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 14,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              textStyle: const TextStyle(
                fontFamily: 'Segoe UI Variable',
                fontFamilyFallback: fontStack,
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            scrollbarTheme: ScrollbarThemeData(
              thickness: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.hovered) ? 6.0 : 4.0,
              ),
              radius: const Radius.circular(999),
              thumbColor: WidgetStateProperty.resolveWith(
                (states) => (dark ? Colors.white : const Color(0xFF0F172A))
                    .withValues(
                        alpha:
                            states.contains(WidgetState.hovered) ? 0.34 : 0.16),
              ),
            ),
            popupMenuTheme: PopupMenuThemeData(
              color: dark ? const Color(0xF2151B26) : const Color(0xF8FFFFFF),
              surfaceTintColor: Colors.transparent,
              elevation: 14,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0x180F172A),
                ),
              ),
            ),
            textTheme: baseTheme.textTheme.apply(
              fontFamily: 'Segoe UI Variable',
              fontFamilyFallback: fontStack,
              bodyColor: scheme.onSurface,
              displayColor: scheme.onSurface,
            ),
          );
          return Theme(
              data: theme,
              child: DefaultTextStyle(
                  style: TextStyle(
                      fontFamily: 'Segoe UI Variable',
                      fontFamilyFallback: fontStack,
                      color: scheme.onSurface,
                      fontSize: 14,
                      letterSpacing: -0.05),
                  child: widget.child));
        },
      ));
}

class WindowsPanelTone extends InheritedWidget {
  final bool dark;
  const WindowsPanelTone({super.key, required this.dark, required super.child});
  @override
  bool updateShouldNotify(WindowsPanelTone oldWidget) => dark != oldWidget.dark;
}

bool winDark(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<WindowsPanelTone>()?.dark ??
    WindowsAppearanceScope.of(context).dark;

Color winInk(BuildContext context) => winDark(context)
    ? const Color(0xFFF5F7FA)
    : const Color(0xFF141C28);
Color winMuted(BuildContext context) => winDark(context)
    ? const Color(0xFFA6B3C5)
    : const Color(0xFF536073);
Color winAccent(BuildContext context) => winDark(context)
    ? const Color(0xFF549DFF)
    : const Color(0xFF2563EB);
Color winSurfaceBorder(BuildContext context) => winDark(context)
    ? const Color(0x1CFFFFFF)
    : const Color(0x160F172A);

class WindowsBackdrop extends StatelessWidget {
  final Widget child;
  const WindowsBackdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final a = WindowsAppearanceScope.of(context);
    final position = a.position == 'top'
        ? Alignment.topCenter
        : a.position == 'bottom'
            ? Alignment.bottomCenter
            : Alignment.center;
    return Stack(fit: StackFit.expand, children: [
      RepaintBoundary(
          child: ClipRect(
              child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: a.blur, sigmaY: a.blur),
        enabled: a.blur > 0,
        child: ColorFiltered(
            colorFilter: ColorFilter.matrix([
              a.brightness,
              0,
              0,
              0,
              0,
              0,
              a.brightness,
              0,
              0,
              0,
              0,
              0,
              a.brightness,
              0,
              0,
              0,
              0,
              0,
              1,
              0,
            ]),
            child: a.hasImage
                ? Image.file(File(a.imagePath),
                    fit: BoxFit.cover,
                    alignment: position,
                    errorBuilder: (_, __, ___) =>
                        SoftGradient(preset: a.preset))
                : SoftGradient(preset: a.preset)),
      ))),
      if (!a.hasImage)
        ValueListenableBuilder<Color?>(
          valueListenable: WindowsAmbientAura.color,
          builder: (context, aura, _) {
            final target = aura ??
                (a.dark ? a.preset.colors[1] : const Color(0xFFDCE6F7));
            return TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: target),
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              builder: (context, resolved, _) {
                final c = resolved ?? target;
                return IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.35, -0.78),
                        radius: 1.38,
                        colors: [
                          c.withValues(alpha: a.dark ? 0.22 : 0.14),
                          c.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      if (a.hasImage || a.mode != 'auto' || a.brightness < .85)
        ColoredBox(
            color: a.dark
                ? Colors.black.withValues(alpha: .64)
                : Colors.white.withValues(alpha: .76)),
      child,
    ]);
  }
}

class SoftGradient extends StatelessWidget {
  final WindowsBackdropPreset preset;
  const SoftGradient({super.key, required this.preset});
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [preset.colors[0], preset.colors[2], preset.colors[3]],
            stops: const [0.0, 0.56, 1.0],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.18, -1.12),
              radius: 1.42,
              colors: [
                preset.colors[1].withValues(alpha: preset.dark ? 0.62 : 0.48),
                preset.colors[1].withValues(alpha: 0),
              ],
            ),
          ),
        ),
      );
}

/// Bounded real-blur frosted optical glass used exclusively for Layer-1/Layer-3
/// chrome (Apple TV Floating Sidebar, Modal Sheets, and Context Menus).
class WinFrostedSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blurSigma;
  final bool forceDark;
  final List<BoxShadow>? shadows;

  const WinFrostedSurface({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 20,
    this.blurSigma = 26,
    this.forceDark = false,
    this.shadows,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        GlassworkBackdrop.reduceTransparency,
        GlassworkBackdrop.intensity,
      ]),
      builder: (context, _) {
        final isDark = forceDark || winDark(context);
        final opaque = GlassworkBackdrop.reduceTransparency.value ||
            MediaQuery.highContrastOf(context) ||
            GlassworkBackdrop.intensity.value <= 0.02;
        final shape = ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(radius * 1.45),
        );
        final baseColor = opaque
            ? (isDark ? const Color(0xFF141821) : const Color(0xFFF9FAFC))
            : (isDark
                ? const Color(0xFF121722).withValues(
                    alpha: 0.76 + 0.12 * GlassworkBackdrop.intensity.value,
                  )
                : const Color(0xFFFDFEFF).withValues(
                    alpha: 0.78 + 0.12 * GlassworkBackdrop.intensity.value,
                  ));
        final effectiveShadows = shadows ??
            <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.10),
                blurRadius: 32,
                spreadRadius: -2,
                offset: const Offset(0, 14),
              ),
            ];
        return RepaintBoundary(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: shape,
              shadows: effectiveShadows,
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: shape),
              child: BackdropFilter(
                enabled: !opaque,
                filter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                ),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: baseColor,
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(radius * 1.45),
                      side: BorderSide(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.13)
                            : const Color(0x180F172A),
                        width: 1.0,
                      ),
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white
                              .withValues(alpha: isDark ? 0.055 : 0.42),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.36],
                      ),
                    ),
                    child: Padding(
                      padding: padding,
                      child: Material(
                        type: MaterialType.transparency,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class WinPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool dark;
  const WinPanel(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(20),
      this.radius = 18,
      this.dark = false});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: Listenable.merge(
          [GlassworkBackdrop.reduceTransparency, GlassworkBackdrop.intensity]),
      builder: (context, _) => _surface(context));

  Widget _surface(BuildContext context) {
    final isDark = dark || winDark(context);
    final opaque = GlassworkBackdrop.reduceTransparency.value ||
        MediaQuery.highContrastOf(context) ||
        GlassworkBackdrop.intensity.value <= .02;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? const Color(0x36000000)
                : const Color(0x0C0F172A),
            blurRadius: 22,
            spreadRadius: -2,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          enabled: false,
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            decoration: BoxDecoration(
              color: opaque
                  ? (isDark
                      ? const Color(0xFF161B24)
                      : const Color(0xFFFFFFFF))
                  : isDark
                      ? const Color(0xFF141923).withValues(
                          alpha: .86 + .08 * GlassworkBackdrop.intensity.value)
                      : Colors.white.withValues(
                          alpha: .82 + .11 * GlassworkBackdrop.intensity.value),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: .11)
                    : const Color(0x160F172A),
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: isDark ? 0.04 : 0.35),
                    Colors.white.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.42],
                ),
              ),
              child: Padding(
                padding: padding,
                child: Material(type: MaterialType.transparency, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WinButton extends StatefulWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool selected;
  final Color? foregroundColor;
  final bool compact;
  final bool expand;
  const WinButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon,
    this.selected = false,
    this.foregroundColor,
    this.compact = false,
    this.expand = false,
  });

  @override
  State<WinButton> createState() => _WinButtonState();
}

class _WinButtonState extends State<WinButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
      valueListenable: GlassworkBackdrop.reduceTransparency,
      builder: (context, opaque, _) {
        final isDark = winDark(context);
        final enabled = widget.onPressed != null;
        final accent = winAccent(context);
        final Color bg;
        if (widget.selected) {
          bg = isDark
              ? (opaque
                  ? const Color(0xFF26344B)
                  : (_hovered
                      ? const Color(0xFF2D3F5C).withValues(alpha: .96)
                      : const Color(0xFF24334A).withValues(alpha: .94)))
              : (opaque
                  ? const Color(0xFF182232)
                  : (_hovered
                      ? const Color(0xFF202D42).withValues(alpha: .96)
                      : const Color(0xFF162030).withValues(alpha: .92)));
        } else if (_hovered && enabled) {
          bg = isDark
              ? Colors.white.withValues(alpha: 0.085)
              : const Color(0x0F0F172A);
        } else {
          bg = Colors.transparent;
        }
        final borderSide = widget.selected
            ? BorderSide(
                color: isDark
                    ? accent.withValues(alpha: 0.42)
                    : Colors.white.withValues(alpha: 0.16),
              )
            : (_hovered && enabled
                ? BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.12)
                        : const Color(0x140F172A),
                  )
                : BorderSide.none);
        const activeFg = Colors.white;
        final fg = widget.foregroundColor ??
            (widget.selected ? activeFg : winInk(context));

        return MouseRegion(
          onEnter: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered || _pressed) {
              setState(() {
                _hovered = false;
                _pressed = false;
              });
            }
          },
          child: Listener(
            onPointerDown: enabled
                ? (_) {
                    if (!_pressed) setState(() => _pressed = true);
                  }
                : null,
            onPointerUp: enabled
                ? (_) {
                    if (_pressed) setState(() => _pressed = false);
                  }
                : null,
            onPointerCancel: enabled
                ? (_) {
                    if (_pressed) setState(() => _pressed = false);
                  }
                : null,
            child: AnimatedScale(
              scale: _pressed && enabled ? 0.978 : 1.0,
              duration: const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              child: TextButton(
                onPressed: widget.onPressed,
                style: TextButton.styleFrom(
                  splashFactory: NoSplash.splashFactory,
                  foregroundColor: fg,
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? 12 : 15,
                    vertical: widget.compact ? 8 : 10,
                  ),
                  backgroundColor: bg,
                  overlayColor: Colors.transparent,
                  side: borderSide,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                  minimumSize: Size(36, widget.compact ? 32 : 36),
                ),
                child: Row(
                  mainAxisSize:
                      widget.expand ? MainAxisSize.max : MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, size: 15.5),
                      const SizedBox(width: 7),
                    ],
                    Flexible(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.compact ? 12.8 : 13.4,
                          fontWeight:
                              widget.selected ? FontWeight.w600 : FontWeight.w500,
                          letterSpacing: -0.05,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      });
}

/// Apple TV / macOS-inspired segmented control bar with subtle glass track.
class WinSegmentedBar<T> extends StatelessWidget {
  final List<(T, String, IconData?)> items;
  final T selected;
  final ValueChanged<T> onSelect;

  const WinSegmentedBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = winDark(context);
    return Container(
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.055)
            : const Color(0x0D0F172A),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: winSurfaceBorder(context)),
      ),
      child: Wrap(
        spacing: 3,
        runSpacing: 3,
        children: [
          for (final item in items)
            _WinSegmentItem(
              label: item.$2,
              icon: item.$3,
              selected: item.$1 == selected,
              onTap: () => onSelect(item.$1),
            ),
        ],
      ),
    );
  }
}

class _WinSegmentItem extends StatefulWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const _WinSegmentItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  State<_WinSegmentItem> createState() => _WinSegmentItemState();
}

class _WinSegmentItemState extends State<_WinSegmentItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = winDark(context);
    final selectedBg = isDark
        ? const Color(0xFF283852)
        : Colors.white;
    final selectedShadow = widget.selected
        ? <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ]
        : const <BoxShadow>[];
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(9.5),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7.5),
            decoration: BoxDecoration(
              color: widget.selected
                  ? selectedBg
                  : (_hovered
                      ? (isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0x080F172A))
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(9.5),
              border: widget.selected
                  ? Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : const Color(0x140F172A),
                    )
                  : null,
              boxShadow: selectedShadow,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(
                    widget.icon,
                    size: 14,
                    color: widget.selected
                        ? (isDark ? Colors.white : winInk(context))
                        : winMuted(context),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    color: widget.selected
                        ? (isDark ? Colors.white : winInk(context))
                        : winMuted(context),
                    fontSize: 13,
                    fontWeight:
                        widget.selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Apple TV+ inspired interactive cinema poster wrapper:
/// - Smooth 170ms hover lift (`1.03x`) & press spring (`0.985x`)
/// - Hover drop shadow bloom & luminous specular border
/// - Optional hover-revealed Apple TV circular play badge
/// - Zero Material ripple (`NoSplash.splashFactory`) while preserving keyboard focus
class WinHoverPosterCard extends StatefulWidget {
  final Key? inkKey;
  final double aspectRatio;
  final Key? aspectKey;
  final double radius;
  final Widget media;
  final Widget? overlay;
  final String title;
  final String? subtitle;
  final Widget? trailingFooter;
  final bool showHoverPlayBadge;
  final VoidCallback onTap;
  final GestureTapDownCallback? onSecondaryTapDown;

  const WinHoverPosterCard({
    super.key,
    this.inkKey,
    this.aspectRatio = 2 / 3,
    this.aspectKey,
    this.radius = 14,
    required this.media,
    this.overlay,
    required this.title,
    this.subtitle,
    this.trailingFooter,
    this.showHoverPlayBadge = true,
    required this.onTap,
    this.onSecondaryTapDown,
  });

  @override
  State<WinHoverPosterCard> createState() => _WinHoverPosterCardState();
}

class _WinHoverPosterCardState extends State<WinHoverPosterCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = winDark(context);
    final accent = winAccent(context);
    final scale = _pressed ? 0.984 : (_hovered ? 1.03 : 1.0);
    final cardContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 175),
          curve: Curves.easeOutCubic,
          child: AspectRatio(
            key: widget.aspectKey,
            aspectRatio: widget.aspectRatio,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 175),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: _hovered
                          ? (isDark ? 0.56 : 0.22)
                          : (isDark ? 0.30 : 0.09),
                    ),
                    blurRadius: _hovered ? 26 : 14,
                    spreadRadius: _hovered ? 1 : -2,
                    offset: Offset(0, _hovered ? 12 : 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.media,
                    if (widget.showHoverPlayBadge)
                      AnimatedOpacity(
                        opacity: _hovered ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 160),
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x00000000),
                                  Color(0x6606090F),
                                ],
                                stops: [0.45, 1.0],
                              ),
                            ),
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    shape: BoxShape.circle,
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x52000000),
                                        blurRadius: 10,
                                        offset: Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    CupertinoIcons.play_fill,
                                    size: 14,
                                    color: Color(0xFF0E1522),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (widget.overlay != null) widget.overlay!,
                    IgnorePointer(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(widget.radius),
                          border: Border.all(
                            color: _hovered
                                ? (isDark
                                    ? Colors.white.withValues(alpha: 0.38)
                                    : accent.withValues(alpha: 0.48))
                                : winSurfaceBorder(context),
                            width: _hovered ? 1.25 : 1.0,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _hovered && isDark ? Colors.white : winInk(context),
                  fontWeight: FontWeight.w600,
                  fontSize: 13.8,
                  letterSpacing: -0.1,
                ),
              ),
            ),
            if (widget.trailingFooter != null) widget.trailingFooter!,
          ],
        ),
        if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            widget.subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: winMuted(context),
              fontSize: 11.4,
            ),
          ),
        ],
      ],
    );

    final interactive = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: widget.inkKey,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(widget.radius),
            onTap: widget.onTap,
            child: cardContent,
          ),
        ),
      ),
    );

    if (widget.onSecondaryTapDown != null) {
      return GestureDetector(
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: interactive,
      );
    }
    return interactive;
  }
}

class WinContextMenuItem<T> {
  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;

  const WinContextMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
  });
}

/// Shows a desktop frosted-glass context flyout anchored at [globalPosition],
/// replacing raw Material `showMenu` popups on Windows.
Future<T?> showWinGlassContextMenu<T>({
  required BuildContext context,
  required Offset globalPosition,
  required List<WinContextMenuItem<T>> items,
}) {
  if (items.isEmpty) return Future<T?>.value(null);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭快捷菜单',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 135),
    pageBuilder: (dialogCtx, _, __) {
      final screen = MediaQuery.sizeOf(dialogCtx);
      const menuWidth = 196.0;
      final estHeight = items.length * 40.0 + 14.0;
      final left = globalPosition.dx
          .clamp(12.0, math.max(12.0, screen.width - menuWidth - 12.0))
          .toDouble();
      final top = globalPosition.dy
          .clamp(38.0, math.max(38.0, screen.height - estHeight - 12.0))
          .toDouble();
      return Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => Navigator.of(dialogCtx).pop(),
              onSecondaryTap: () => Navigator.of(dialogCtx).pop(),
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: menuWidth,
            child: WinFrostedSurface(
              radius: 14,
              blurSigma: 24,
              forceDark: true,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in items)
                    _WinContextMenuRow<T>(
                      item: item,
                      onSelect: () => Navigator.of(dialogCtx).pop(item.value),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, anim, __, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          alignment: Alignment.topLeft,
          child: child,
        ),
      );
    },
  );
}

class _WinContextMenuRow<T> extends StatefulWidget {
  final WinContextMenuItem<T> item;
  final VoidCallback onSelect;

  const _WinContextMenuRow({
    required this.item,
    required this.onSelect,
  });

  @override
  State<_WinContextMenuRow<T>> createState() => _WinContextMenuRowState<T>();
}

class _WinContextMenuRowState<T> extends State<_WinContextMenuRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.item.destructive
        ? const Color(0xFFFF6B6B)
        : const Color(0xFFF3F6FA);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          onTap: widget.onSelect,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8.5),
            decoration: BoxDecoration(
              color: _hovered
                  ? (widget.item.destructive
                      ? const Color(0x2EFF453A)
                      : Colors.white.withValues(alpha: 0.10))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                if (widget.item.icon != null) ...[
                  Icon(widget.item.icon, size: 15, color: fg),
                  const SizedBox(width: 9),
                ],
                Expanded(
                  child: Text(
                    widget.item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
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
}

bool usesWindowsAppearance(BuildContext context) =>
    defaultTargetPlatform == TargetPlatform.windows &&
    WindowsAppearanceScope.maybeOf(context) != null;

/// Limits shared settings adapters to settings routes, leaving player sheets intact.
class WindowsSettingsRegion extends InheritedWidget {
  const WindowsSettingsRegion({super.key, required super.child});
  @override
  bool updateShouldNotify(WindowsSettingsRegion oldWidget) => false;
}

bool usesWindowsSettings(BuildContext context) => usesWindowsAppearance(context) &&
    context.dependOnInheritedWidgetOfExactType<WindowsSettingsRegion>() != null;

Color settingsInk(BuildContext context) => usesWindowsAppearance(context)
    ? winInk(context)
    : ApplePalette.of(context).labelPrimary;
Color settingsMuted(BuildContext context) => usesWindowsAppearance(context)
    ? winMuted(context)
    : ApplePalette.of(context).labelSecondary;

/// Shared Windows settings surfaces, including secondary routes and account forms.
class WinSettingsGroup extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;
  const WinSettingsGroup(
      {super.key, this.header, this.footer, required this.children});
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header?.isNotEmpty ?? false)
            Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 9),
                child: Text(header!,
                    style: TextStyle(
                        color: winMuted(context),
                        fontSize: 12.5,
                        letterSpacing: 0.2,
                        fontWeight: FontWeight.w600))),
          WinPanel(
              radius: 16,
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                        height: 1,
                        indent: 18,
                        endIndent: 18,
                        color: winMuted(context).withValues(alpha: .11)),
                  children[i],
                ],
              ])),
          if (footer?.isNotEmpty ?? false)
            Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text(footer!,
                    style: TextStyle(
                        color: winMuted(context), fontSize: 12, height: 1.5))),
        ],
      );
}

class WinSettingsRow extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String? value;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;
  const WinSettingsRow(
      {super.key,
      required this.title,
      this.subtitle,
      this.value,
      this.icon,
      this.trailing,
      this.onTap,
      this.titleColor});

  @override
  State<WinSettingsRow> createState() => _WinSettingsRowState();
}

class _WinSettingsRowState extends State<WinSettingsRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = winDark(context);
    final interactive = widget.onTap != null;
    return MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: interactive ? (_) => setState(() => _hovered = true) : null,
      onExit: interactive ? (_) => setState(() => _hovered = false) : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(15),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            color: _hovered && interactive
                ? (isDark
                    ? Colors.white.withValues(alpha: 0.045)
                    : const Color(0x070F172A))
                : Colors.transparent,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13.5),
            child: LayoutBuilder(builder: (context, box) {
              final narrow = box.maxWidth < 520;
              return Row(children: [
                if (widget.icon != null) ...[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.07)
                          : const Color(0x0C0F172A),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      widget.icon,
                      size: 16,
                      color: winAccent(context),
                    ),
                  ),
                  const SizedBox(width: 13),
                ],
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(widget.title,
                          style: TextStyle(
                              color: widget.titleColor ?? winInk(context),
                              fontSize: 13.8,
                              fontWeight: FontWeight.w600)),
                      if (widget.subtitle?.isNotEmpty ?? false)
                        Padding(
                            padding: const EdgeInsets.only(top: 3.5),
                            child: Text(widget.subtitle!,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: winMuted(context),
                                    fontSize: 12,
                                    height: 1.45))),
                      if (narrow && (widget.value?.isNotEmpty ?? false))
                        Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(widget.value!,
                                style: TextStyle(
                                    color: winInk(context), fontSize: 12))),
                    ])),
                if (!narrow && (widget.value?.isNotEmpty ?? false)) ...[
                  const SizedBox(width: 16),
                  ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .27),
                      child: Text(widget.value!,
                          maxLines: 2,
                          textAlign: TextAlign.end,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: winMuted(context), fontSize: 12.2))),
                ],
                if (widget.trailing != null) ...[
                  const SizedBox(width: 14),
                  widget.trailing!
                ] else if (widget.onTap != null) ...[
                  const SizedBox(width: 10),
                  Icon(CupertinoIcons.chevron_right,
                      size: 13.5, color: winMuted(context))
                ],
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class WinSettingsScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  const WinSettingsScaffold(
      {super.key, required this.title, this.subtitle, required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: Colors.transparent,
      body: WindowsBackdrop(
          child: SafeArea(
              child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
            child: Row(children: [
              WinButton('返回',
                  icon: CupertinoIcons.back,
                  onPressed: () => Navigator.of(context).maybePop()),
              const SizedBox(width: 16),
              Expanded(
                  child: Text(title,
                      style: TextStyle(
                          color: winInk(context),
                          fontSize: 22,
                          letterSpacing: -0.3,
                          fontWeight: FontWeight.w700))),
            ])),
        Expanded(
            child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (subtitle?.isNotEmpty ?? false)
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 20),
                                    child: Text(subtitle!,
                                        style: TextStyle(
                                            color: winMuted(context),
                                            height: 1.5))),
                              WindowsSettingsRegion(child: child),
                            ]))))),
      ]))));
}

class WindowsAppearanceSettings extends StatelessWidget {
  const WindowsAppearanceSettings({super.key});
  Future<void> _save(
      BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(e is FormatException ? e.message : '背景设置未能保存，请重试。')));
    }
  }

  Future<void> _pick(BuildContext context) async {
    final a = WindowsAppearanceScope.of(context);
    await _save(context, () async {
      final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'webp']);
      if (result?.files.single.path == null || !context.mounted) return;
      await a.importImage(result!.files.single.path!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = WindowsAppearanceScope.of(context);
    final isDark = winDark(context);
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 760;
      final chooser =
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 248,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: winSurfaceBorder(context)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: WindowsBackdrop(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      // Miniature Apple TV Floating Sidebar Preview
                      SizedBox(
                        width: 122,
                        child: WinPanel(
                          radius: 14,
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    CupertinoIcons.play_rectangle_fill,
                                    size: 14,
                                    color: winAccent(context),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Marco Movie',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: winInk(context),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              for (final nav in const [
                                ('首页', true),
                                ('发现', false),
                                ('直播', false),
                                ('我的', false),
                              ])
                                Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: nav.$2
                                        ? winAccent(context)
                                            .withValues(alpha: 0.22)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    nav.$1,
                                    style: TextStyle(
                                      color: nav.$2
                                          ? winInk(context)
                                          : winMuted(context),
                                      fontSize: 11,
                                      fontWeight: nav.$2
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Miniature Apple TV Cinema Stage Preview
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: WinPanel(
                                radius: 14,
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: winAccent(context)
                                            .withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Apple TV 影院视图 · ${a.label}',
                                        style: TextStyle(
                                          color: winAccent(context),
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '沉浸式桌面影院体验',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: winInk(context),
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'DWM 原生材质同步 · 分层光影 · 零干扰交互',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: winMuted(context),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text('沉静主题',
            style: TextStyle(
                color: winInk(context),
                fontSize: 16,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        LayoutBuilder(
            builder: (context, box) => Wrap(
                spacing: 14,
                runSpacing: 16,
                children: windowsBackdropPresets
                    .map((preset) {
                      final active = !a.hasImage && a.presetId == preset.id;
                      return SizedBox(
                        width: (box.maxWidth - 28) / 3,
                        child: Semantics(
                          button: true,
                          selected: active,
                          label: preset.name,
                          child: InkWell(
                            splashFactory: NoSplash.splashFactory,
                            onTap: a.importing
                                ? null
                                : () => _save(
                                    context, () => a.selectPreset(preset.id)),
                            borderRadius: BorderRadius.circular(16),
                            child: Column(children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: double.infinity,
                                height: 76,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: active
                                        ? winAccent(context)
                                        : winSurfaceBorder(context),
                                    width: active ? 2 : 1,
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: SizedBox.expand(
                                    child: SoftGradient(preset: preset),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                preset.name,
                                style: TextStyle(
                                  color:
                                      active ? winInk(context) : winMuted(context),
                                  fontSize: 12,
                                  fontWeight: active
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ]),
                          ),
                        ),
                      );
                    })
                    .toList())),
      ]);
      final controls = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WinPanel(
                radius: 16,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('界面颜色',
                          style: TextStyle(
                              color: winInk(context),
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      Row(
                          children: [
                        ('auto', '自动'),
                        ('light', '浅色'),
                        ('dark', '深色')
                      ]
                              .map((entry) => Expanded(
                                      child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 2),
                                    child: WinButton(entry.$2,
                                        compact: true,
                                        selected: a.mode == entry.$1,
                                        onPressed: () {
                                          a.preview(theme: entry.$1);
                                          _save(context, a.save);
                                        }),
                                  )))
                              .toList()),
                      const SizedBox(height: 22),
                      _slider(
                          context,
                          '背景亮度',
                          '${(a.brightness * 100).round()}%',
                          a.brightness,
                          .35,
                          1.1,
                          (v) => a.preview(light: v)),
                      const SizedBox(height: 16),
                      _slider(
                          context,
                          '背景模糊',
                          '${a.blur.round()} px',
                          a.blur,
                          0,
                          40,
                          (v) => a.preview(softness: v)),
                      if (a.hasImage) ...[
                        const SizedBox(height: 14),
                        Text('壁纸裁切对齐',
                            style: TextStyle(
                                color: winMuted(context), fontSize: 12)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ('center', '居中铺满'),
                            ('top', '保留上方'),
                            ('bottom', '保留下方'),
                          ]
                              .map(
                                (p) => WinButton(
                                  p.$2,
                                  compact: true,
                                  selected: a.position == p.$1,
                                  onPressed: () {
                                    a.preview(alignment: p.$1);
                                    _save(context, a.save);
                                  },
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ])),
            const SizedBox(height: 16),
            WinPanel(
                radius: 16,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('自定义背景照片',
                          style: TextStyle(
                              color: winInk(context),
                              fontWeight: FontWeight.w600,
                              fontSize: 15)),
                      const SizedBox(height: 6),
                      Text('JPG、PNG、WebP · 最大 20 MB',
                          style:
                              TextStyle(color: winMuted(context), fontSize: 12)),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          WinButton(a.importing ? '正在导入…' : '选择本地图片',
                              selected: true,
                              icon: CupertinoIcons.photo,
                              onPressed:
                                  a.importing ? null : () => _pick(context)),
                          if (a.importedImagePath.isNotEmpty && !a.hasImage)
                            WinButton('使用已导入图片',
                                onPressed: () =>
                                    _save(context, a.useImportedImage)),
                          if (a.importedImagePath.isNotEmpty)
                            WinButton('移除图片',
                                onPressed: () => _save(context, a.removeImage)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('外观参数可备份；照片保存在本机，换设备后请重新导入。',
                          style:
                              TextStyle(color: winMuted(context), fontSize: 11.5)),
                    ])),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: WinButton('恢复默认外观',
                  icon: CupertinoIcons.refresh,
                  onPressed: () => _save(context, a.reset)),
            ),
          ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('背景与外观',
            style: TextStyle(
                color: winInk(context),
                fontSize: 22,
                letterSpacing: -0.3,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('实时同步 Windows 11 原生窗口边框与影院氛围，调整后自动保存。',
            style: TextStyle(color: winMuted(context), fontSize: 13)),
        const SizedBox(height: 22),
        if (compact) ...[chooser, const SizedBox(height: 24), controls] else
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: chooser),
            const SizedBox(width: 24),
            SizedBox(width: 308, child: controls)
          ]),
      ]);
    });
  }

  Widget _slider(
          BuildContext context,
          String label,
          String value,
          double current,
          double min,
          double max,
          ValueChanged<double> update) =>
      Column(children: [
        Row(children: [
          Text(label, style: TextStyle(color: winInk(context), fontSize: 13)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  color: winMuted(context),
                  fontSize: 12,
                  fontFeatures: const [ui.FontFeature.tabularFigures()]))
        ]),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            activeTrackColor: winAccent(context),
            thumbColor: Colors.white,
            inactiveTrackColor: winMuted(context).withValues(alpha: .22),
            overlayColor: winAccent(context).withValues(alpha: .16),
          ),
          child: Slider(
              value: current,
              min: min,
              max: max,
              label: value,
              onChanged: update,
              onChangeEnd: (_) =>
                  _save(context, WindowsAppearanceScope.of(context).save)),
        ),
      ]);
}
