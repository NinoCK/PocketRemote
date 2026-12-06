import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:irblaster_controller/state/pocket_cards.dart';
import 'package:irblaster_controller/utils/remote.dart';

IRButton _button(String id, String label, {int? code = 0x00F7C03F}) => IRButton(
      id: id,
      code: code,
      rawData: kDefaultNecConfig,
      frequency: kDefaultCarrierHz,
      image: label,
      isImage: false,
    );

Remote _remote(List<String> labels, {List<String> chosen = const []}) {
  return Remote(
    id: 7,
    name: 'TV',
    buttons: [for (var i = 0; i < labels.length; i++) _button('b$i', labels[i])],
    showInPocketLauncher: true,
    pocketCardButtonIds: chosen,
  );
}

void main() {
  group('pocketCardGlyphFor', () {
    test('recognises power, volume and mute labels', () {
      expect(pocketCardGlyphFor('Power'), kPocketGlyphPower);
      expect(pocketCardGlyphFor('On/Off'), kPocketGlyphPower);
      expect(pocketCardGlyphFor('Vol +'), kPocketGlyphVolumeUp);
      expect(pocketCardGlyphFor('Volume Up'), kPocketGlyphVolumeUp);
      expect(pocketCardGlyphFor('Vol-'), kPocketGlyphVolumeDown);
      expect(pocketCardGlyphFor('Volume Down'), kPocketGlyphVolumeDown);
      expect(pocketCardGlyphFor('Mute'), kPocketGlyphMute);
      expect(pocketCardGlyphFor('Channel 5'), isNull);
    });
  });

  group('pocketCardButtonsFor', () {
    test('defaults to power and volume when the remote has them', () {
      final r = _remote(['1', '2', 'Mute', 'Vol -', 'Vol +', 'Power']);
      expect(pocketCardButtonsFor(r).map((b) => b.image),
          ['Power', 'Vol +', 'Vol -', 'Mute']);
    });

    test('tops up with the first buttons, at most four', () {
      final r = _remote(['1', '2', '3', 'Power', '4']);
      expect(pocketCardButtonsFor(r).map((b) => b.image),
          ['Power', '1', '2', '3']);
    });

    test('takes the first four when nothing is recognised', () {
      final r = _remote(['a', 'b', 'c', 'd', 'e']);
      expect(pocketCardButtonsFor(r).map((b) => b.image), ['a', 'b', 'c', 'd']);
    });

    test('uses the chosen buttons in order and skips deleted ones', () {
      final r = _remote(['a', 'b', 'c'], chosen: ['b2', 'gone', 'b0']);
      expect(pocketCardButtonsFor(r).map((b) => b.id), ['b2', 'b0']);
    });

    test('falls back to defaults when every chosen button is gone', () {
      final r = _remote(['a', 'b'], chosen: ['gone']);
      expect(pocketCardButtonsFor(r).map((b) => b.id), ['b0', 'b1']);
    });
  });

  group('buildPocketCardsPayload', () {
    String label(IRButton b) => b.image;

    test('lists only marked remotes, with pattern and glyph', () {
      final marked = _remote(['Power', 'x']);
      final plain = Remote(id: 8, name: 'Other', buttons: [_button('z', 'z')]);
      final json = jsonDecode(buildPocketCardsPayload([marked, plain],
          enabled: true, labelFor: label)) as Map<String, dynamic>;
      expect(json['enabled'], true);
      final cards = json['remotes'] as List;
      expect(cards, hasLength(1));
      final card = cards.single as Map<String, dynamic>;
      expect(card['id'], 7);
      expect(card['name'], 'TV');
      final first = (card['buttons'] as List).first as Map<String, dynamic>;
      expect(first['label'], 'Power');
      expect(first['glyph'], kPocketGlyphPower);
      expect(first['frequencyHz'], isPositive);
      expect(first['pattern'], isNotEmpty);
    });

    test('a button whose signal cannot be previewed has no pattern', () {
      final r = Remote(
        id: 1,
        name: 'Broken',
        buttons: [_button('a', 'Power', code: null)],
        showInPocketLauncher: true,
      );
      final json = jsonDecode(buildPocketCardsPayload([r],
          enabled: true, labelFor: label)) as Map<String, dynamic>;
      final b = ((json['remotes'] as List).single['buttons'] as List).single
          as Map<String, dynamic>;
      expect(b.containsKey('pattern'), isFalse);
    });

    test('is empty while the switch is off', () {
      final json = jsonDecode(buildPocketCardsPayload([_remote(['Power'])],
          enabled: false, labelFor: label)) as Map<String, dynamic>;
      expect(json['enabled'], false);
      expect(json['remotes'], isEmpty);
    });
  });

  group('Remote JSON', () {
    test('an unmarked remote serialises exactly as IR Blaster\'s does', () {
      final r = Remote(id: 3, name: 'A', buttons: const []);
      expect(r.toJson().keys, ['id', 'buttons', 'name', 'useNewStyle']);
    });

    test('a marked remote round-trips its card settings', () {
      final r = _remote(['a', 'b'], chosen: ['b1']);
      final back = Remote.fromJson(
          jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
      expect(back.showInPocketLauncher, isTrue);
      expect(back.pocketCardButtonIds, ['b1']);
    });

    test('a backup without the key reads as unmarked', () {
      final back = Remote.fromJson(<String, dynamic>{
        'id': 1,
        'name': 'Old',
        'buttons': <dynamic>[],
      });
      expect(back.showInPocketLauncher, isFalse);
      expect(back.pocketCardButtonIds, isEmpty);
    });
  });
}
