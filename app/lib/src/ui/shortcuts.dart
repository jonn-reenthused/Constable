import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool get isMac => defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;

/// A parsed shortcut such as "Mod+Shift+I". "Mod" is Cmd on macOS, Ctrl elsewhere.
class KeyShortcut {
  final bool mod, shift, alt;
  final String key;
  const KeyShortcut(this.key, {this.mod = false, this.shift = false, this.alt = false});

  static KeyShortcut? parse(String? s) {
    if (s == null || s.isEmpty) return null;
    final parts = s.split('+');
    var key = parts.removeLast();
    if (key.isEmpty && s.endsWith('+')) key = '+';
    final mods = parts.map((p) => p.toLowerCase()).toSet();
    return KeyShortcut(
      key.length == 1 ? key.toUpperCase() : key,
      mod: mods.contains('mod') || mods.contains('ctrl') || mods.contains('cmd'),
      shift: mods.contains('shift'),
      alt: mods.contains('alt') || mods.contains('option'),
    );
  }

  bool matches(KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    final modDown = isMac ? kb.isMetaPressed : kb.isControlPressed;
    if (modDown != mod || kb.isShiftPressed != shift || kb.isAltPressed != alt) return false;
    final name = keyName(e.logicalKey);
    return name.toUpperCase() == key.toUpperCase();
  }
}

/// Names used for tool key events and shortcut matching.
String keyName(LogicalKeyboardKey k) {
  if (k == LogicalKeyboardKey.arrowLeft) return 'ArrowLeft';
  if (k == LogicalKeyboardKey.arrowRight) return 'ArrowRight';
  if (k == LogicalKeyboardKey.arrowUp) return 'ArrowUp';
  if (k == LogicalKeyboardKey.arrowDown) return 'ArrowDown';
  if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) return 'Enter';
  if (k == LogicalKeyboardKey.space) return 'Space';
  if (k == LogicalKeyboardKey.numpadAdd) return '+';
  if (k == LogicalKeyboardKey.numpadSubtract) return '-';
  return k.keyLabel;
}

String shortcutLabel(String s) {
  final sc = KeyShortcut.parse(s);
  if (sc == null) return s;
  if (isMac) {
    return '${sc.alt ? '⌥' : ''}${sc.shift ? '⇧' : ''}${sc.mod ? '⌘' : ''}${sc.key}';
  }
  return [if (sc.mod) 'Ctrl', if (sc.alt) 'Alt', if (sc.shift) 'Shift', sc.key].join('+');
}
