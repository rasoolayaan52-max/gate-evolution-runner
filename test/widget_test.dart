import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gate_evolution_runner/game/hud_widgets.dart';
import 'package:gate_evolution_runner/models/character_pack.dart';

void main() {
  test('CharacterPack JSON schema and color helpers', () {
    const pack = CharacterPack(
      id: 'blue_hero',
      name: 'Blue Hero',
      bossName: 'Doll Guard',
      winRequiredGoodGates: 5,
      greenGateColor: '#19BE4B',
      redGateColor: '#F43B2E',
      builtIn: true,
      sprites: {},
    );

    final json = pack.toJson();
    expect(json['id'], 'blue_hero');
    expect(json['name'], 'Blue Hero');
    expect(json['bossName'], 'Doll Guard');
    expect(json['winRequiredGoodGates'], 5);
    expect(json['greenGateColor'], '#19BE4B');
    expect(json['redGateColor'], '#F43B2E');
    expect(CharacterPack.slugify('Solar Knight!'), 'solar_knight');
  });

  testWidgets('MysterySlotRow displays 5 ? boxes initially', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            height: 70,
            child: MysterySlotRow(
              slotResults: [null, null, null, null, null],
              goodItemBytes: null,
              badItemBytes: null,
            ),
          ),
        ),
      ),
    );

    // 2 Text('?') layers per box (outline + fill) => 10 Text widgets across 5 boxes.
    expect(find.text('?'), findsNWidgets(10));
  });
}
