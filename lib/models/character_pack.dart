import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Standard keys for the 9 transparent PNG sprites inside every character pack.
const List<String> kRequiredSpriteKeys = [
  'stage_0',
  'stage_1',
  'stage_2',
  'stage_3',
  'stage_4',
  'stage_5',
  'boss',
  'good_item',
  'bad_item',
];

const Map<String, String> kSpriteLabels = {
  'stage_0': 'Stage 0',
  'stage_1': 'Stage 1',
  'stage_2': 'Stage 2',
  'stage_3': 'Stage 3',
  'stage_4': 'Stage 4',
  'stage_5': 'Stage 5',
  'boss': 'Boss',
  'good_item': 'Good Item',
  'bad_item': 'Bad Item',
};

class CharacterPack {
  final String id;
  final String name;
  final String bossName;
  final int winRequiredGoodGates;
  final String greenGateColor;
  final String redGateColor;
  final bool builtIn;
  final Map<String, Uint8List> sprites;

  const CharacterPack({
    required this.id,
    required this.name,
    required this.bossName,
    required this.winRequiredGoodGates,
    required this.greenGateColor,
    required this.redGateColor,
    required this.builtIn,
    required this.sprites,
  });

  Color get greenColor => parseHexColor(greenGateColor, const Color(0xFF19BE4B));
  Color get redColor => parseHexColor(redGateColor, const Color(0xFFF43B2E));

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'bossName': bossName,
        'winRequiredGoodGates': winRequiredGoodGates,
        'greenGateColor': greenGateColor,
        'redGateColor': redGateColor,
      };

  static Color parseHexColor(String? value, Color fallback) {
    if (value == null) return fallback;
    final clean = value.trim().replaceFirst('#', '');
    if (clean.length != 6) return fallback;
    final parsed = int.tryParse('FF$clean', radix: 16);
    return parsed != null ? Color(parsed) : fallback;
  }

  static String colorToHex(Color c) {
    final argb = c.toARGB32();
    final rgb = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    return '#$rgb';
  }

  static String slugify(String raw) {
    final s = raw
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (s.isEmpty) {
      return 'pack_${DateTime.now().millisecondsSinceEpoch}';
    }
    return s.length > 40 ? s.substring(0, 40) : s;
  }
}
