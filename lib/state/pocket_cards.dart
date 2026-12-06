import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:irblaster_controller/l10n/app_localizations.dart';
import 'package:irblaster_controller/l10n/icon_picker_names.dart';
import 'package:irblaster_controller/utils/button_label.dart';
import 'package:irblaster_controller/utils/ir.dart';
import 'package:irblaster_controller/utils/remote.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Most buttons a Pocket card can carry (docs/contracts/pocket-cards.md).
const int kPocketCardMaxButtons = 4;

/// The glyphs the native provider has drawables for.
const String kPocketGlyphPower = 'power';
const String kPocketGlyphMute = 'mute';
const String kPocketGlyphVolumeUp = 'volume_up';
const String kPocketGlyphVolumeDown = 'volume_down';

/// Names a button the way the native side maps it to a glyph: the button's own
/// label, else its icon's canonical (English) name, never the translated one.
String pocketCardClassifierText(IRButton button) => displayButtonLabel(button);

/// The glyph for a button label ("Power", "Vol+", "Volume Down", "Mute"...),
/// or null when the button has none. Same matching as the home-screen widget.
String? pocketCardGlyphFor(String label) {
  final s = StringBuffer();
  for (final rune in label.runes) {
    final c = String.fromCharCode(rune);
    if (RegExp(r'[A-Za-z0-9+\-]').hasMatch(c)) s.write(c.toUpperCase());
  }
  final key = s.toString();
  if (key.contains('VOLUP') ||
      key.contains('VOLUMEUP') ||
      key.contains('VOL+') ||
      key.contains('VOLUME+')) {
    return kPocketGlyphVolumeUp;
  }
  if (key.contains('VOLDOWN') ||
      key.contains('VOLUMEDOWN') ||
      key.contains('VOL-') ||
      key.contains('VOLUME-')) {
    return kPocketGlyphVolumeDown;
  }
  if (key.contains('MUTE') || key == 'MUT') return kPocketGlyphMute;
  if (key.contains('POWER') ||
      key == 'PWR' ||
      key == 'ONOFF' ||
      key == 'OFFON') {
    return kPocketGlyphPower;
  }
  return null;
}

/// The buttons a remote's card offers: the ones the user chose (those that
/// still exist), else defaults: power, volume up, volume down and mute when the
/// remote has them, topped up with its first buttons, at most four.
List<IRButton> pocketCardButtonsFor(Remote remote) {
  final byId = <String, IRButton>{for (final b in remote.buttons) b.id: b};
  final chosen = <IRButton>[
    for (final id in remote.pocketCardButtonIds)
      if (byId[id] != null) byId[id]!,
  ];
  if (chosen.isNotEmpty) {
    return chosen.take(kPocketCardMaxButtons).toList(growable: false);
  }

  final out = <IRButton>[];
  for (final glyph in const [
    kPocketGlyphPower,
    kPocketGlyphVolumeUp,
    kPocketGlyphVolumeDown,
    kPocketGlyphMute,
  ]) {
    for (final b in remote.buttons) {
      if (out.contains(b)) continue;
      if (pocketCardGlyphFor(pocketCardClassifierText(b)) == glyph) {
        out.add(b);
        break;
      }
    }
  }
  for (final b in remote.buttons) {
    if (out.length >= kPocketCardMaxButtons) break;
    if (!out.contains(b)) out.add(b);
  }
  return out.take(kPocketCardMaxButtons).toList(growable: false);
}

/// The JSON the native `PocketCardsProvider` reads: for every marked remote its
/// chosen buttons with the carrier frequency and pattern already worked out, so
/// a press can be sent without starting Flutter. A button whose signal cannot be
/// previewed has no `pattern` and the press opens the app instead.
String buildPocketCardsPayload(
  List<Remote> remotes, {
  required bool enabled,
  required String Function(IRButton button) labelFor,
}) {
  final cards = <Map<String, dynamic>>[];
  if (enabled) {
    for (final remote in remotes) {
      if (!remote.showInPocketLauncher) continue;
      final buttons = <Map<String, dynamic>>[];
      for (final button in pocketCardButtonsFor(remote)) {
        final entry = <String, dynamic>{
          'id': button.id,
          'label': labelFor(button),
        };
        final glyph = pocketCardGlyphFor(pocketCardClassifierText(button));
        if (glyph != null) entry['glyph'] = glyph;
        try {
          final preview = previewIRButton(button);
          entry['frequencyHz'] = preview.frequencyHz;
          entry['pattern'] = preview.pattern;
        } catch (_) {}
        buttons.add(entry);
      }
      if (buttons.isEmpty) continue;
      cards.add(<String, dynamic>{
        'id': remote.id,
        'name': remote.name,
        'buttons': buttons,
      });
    }
  }
  return jsonEncode(<String, dynamic>{'enabled': enabled, 'remotes': cards});
}

/// Keeps the native Pocket cards provider in step with the remotes
/// (docs/contracts/pocket-cards.md). Every [writeRemotelist] calls [sync], so
/// marking, unmarking, choosing buttons, editing or deleting a remote all land
/// here; the native side stores the payload and notifies PocketLauncher.
class PocketCards {
  PocketCards._();

  static final PocketCards instance = PocketCards._();

  static const MethodChannel _channel = MethodChannel('org.nslabs/pocket_cards');
  static const String _enabledKey = 'pocket_cards_enabled_v1';

  AppLocalizations? _l10n;
  Future<void> _queue = Future<void>.value();

  /// The "Show cards in PocketLauncher" switch; on unless the user turned it off.
  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    await sync();
  }

  /// Sends the current cards to the native side. Without [list] it uses the
  /// shared remotes; without [l10n] it uses the last one seen (labels fall back
  /// to the app's language, so the first call has to come from the UI).
  Future<void> sync({List<Remote>? list, AppLocalizations? l10n}) {
    if (l10n != null) _l10n = l10n;
    final strings = _l10n;
    if (strings == null) return Future<void>.value();
    // One at a time and in order, so an older payload never lands last.
    return _queue = _queue.then((_) => _send(list, strings));
  }

  Future<void> _send(List<Remote>? list, AppLocalizations strings) async {
    try {
      final payload = buildPocketCardsPayload(
        list ?? await readRemotes(),
        enabled: await isEnabled(),
        labelFor: (b) => displayButtonLabel(
          b,
          fallback: strings.unnamedButton,
          iconFallback: strings.iconFallback,
          iconNameLocalizer: (name) => localizedIconPickerName(strings, name),
        ),
      );
      await _channel.invokeMethod<void>('update', payload);
    } catch (e) {
      debugPrint('PocketCards.sync failed: $e');
    }
  }
}
