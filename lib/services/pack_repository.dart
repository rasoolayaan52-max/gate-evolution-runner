import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/character_pack.dart';

class PackSettings {
  final String heroPackId;
  final String bossPackId;
  final bool muted;

  const PackSettings({
    required this.heroPackId,
    required this.bossPackId,
    required this.muted,
  });
}

class PackRepository {
  static const List<String> _builtInFolders = ['blue_hero', 'cyber_ninja'];

  Future<Directory> _packsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/character_packs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _settingsFile() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}/settings.json');
  }

  Future<PackSettings> loadSettings() async {
    try {
      final f = await _settingsFile();
      if (!await f.exists()) {
        return const PackSettings(
          heroPackId: 'blue_hero',
          bossPackId: 'blue_hero',
          muted: false,
        );
      }
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      return PackSettings(
        heroPackId: (map['heroPackId'] as String?) ?? 'blue_hero',
        bossPackId: (map['bossPackId'] as String?) ?? 'blue_hero',
        muted: (map['muted'] as bool?) ?? false,
      );
    } catch (_) {
      return const PackSettings(
        heroPackId: 'blue_hero',
        bossPackId: 'blue_hero',
        muted: false,
      );
    }
  }

  Future<void> saveSettings(PackSettings settings) async {
    final f = await _settingsFile();
    await f.writeAsString(jsonEncode({
      'heroPackId': settings.heroPackId,
      'bossPackId': settings.bossPackId,
      'muted': settings.muted,
    }));
  }

  Future<List<CharacterPack>> loadAllPacks() async {
    final packs = <CharacterPack>[];

    // 1. Built-in starter packs bundled inside assets/packs/
    for (final folder in _builtInFolders) {
      final metaStr = await rootBundle
          .loadString('assets/packs/$folder/character.json');
      final meta = jsonDecode(metaStr) as Map<String, dynamic>;
      final sprites = <String, Uint8List>{};
      for (final key in kRequiredSpriteKeys) {
        final data = await rootBundle.load('assets/packs/$folder/$key.png');
        sprites[key] = data.buffer.asUint8List();
      }
      packs.add(CharacterPack(
        id: (meta['id'] as String?) ?? folder,
        name: (meta['name'] as String?) ?? folder,
        bossName: (meta['bossName'] as String?) ?? 'Boss',
        winRequiredGoodGates:
            ((meta['winRequiredGoodGates'] as num?)?.round() ?? 5).clamp(0, 5),
        greenGateColor: (meta['greenGateColor'] as String?) ?? '#19BE4B',
        redGateColor: (meta['redGateColor'] as String?) ?? '#F43B2E',
        builtIn: true,
        sprites: sprites,
      ));
    }

    // 2. Custom packs stored persistently in app documents directory
    final dir = await _packsDir();
    final entries = dir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final sub in entries) {
      try {
        final metaFile = File('${sub.path}/character.json');
        if (!await metaFile.exists()) continue;
        final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        final sprites = <String, Uint8List>{};
        var ok = true;
        for (final key in kRequiredSpriteKeys) {
          final imgFile = File('${sub.path}/$key.png');
          if (!await imgFile.exists()) {
            ok = false;
            break;
          }
          sprites[key] = await imgFile.readAsBytes();
        }
        if (!ok) continue;
        final id = (meta['id'] as String?) ?? sub.uri.pathSegments.last;
        packs.add(CharacterPack(
          id: id,
          name: (meta['name'] as String?) ?? id,
          bossName: (meta['bossName'] as String?) ?? 'Boss',
          winRequiredGoodGates:
              ((meta['winRequiredGoodGates'] as num?)?.round() ?? 5).clamp(0, 5),
          greenGateColor: (meta['greenGateColor'] as String?) ?? '#19BE4B',
          redGateColor: (meta['redGateColor'] as String?) ?? '#F43B2E',
          builtIn: false,
          sprites: sprites,
        ));
      } catch (_) {
        // Skip corrupted pack directories without crashing app startup.
      }
    }

    return packs;
  }

  Future<CharacterPack> saveCustomPack(CharacterPack pack) async {
    final safeId = _builtInFolders.contains(pack.id)
        ? '${pack.id}_${DateTime.now().millisecondsSinceEpoch % 10000}'
        : CharacterPack.slugify(pack.id);

    final missing = kRequiredSpriteKeys
        .where((k) => !pack.sprites.containsKey(k) || pack.sprites[k]!.isEmpty)
        .toList();
    if (missing.isNotEmpty) {
      throw FormatException(
          'Missing required sprite(s): ${missing.map((e) => '$e.png').join(', ')}');
    }

    final saved = CharacterPack(
      id: safeId,
      name: pack.name.trim(),
      bossName: pack.bossName.trim(),
      winRequiredGoodGates: pack.winRequiredGoodGates.clamp(0, 5),
      greenGateColor: pack.greenGateColor,
      redGateColor: pack.redGateColor,
      builtIn: false,
      sprites: pack.sprites,
    );

    final root = await _packsDir();
    final target = Directory('${root.path}/${saved.id}');
    if (!await target.exists()) {
      await target.create(recursive: true);
    }

    await File('${target.path}/character.json')
        .writeAsString(const JsonEncoder.withIndent('  ').convert(saved.toJson()));

    for (final key in kRequiredSpriteKeys) {
      await File('${target.path}/$key.png').writeAsBytes(saved.sprites[key]!);
    }
    return saved;
  }

  Future<void> deleteCustomPack(String packId) async {
    if (_builtInFolders.contains(packId)) {
      throw const FormatException('Built-in starter packs cannot be deleted.');
    }
    final root = await _packsDir();
    final target = Directory('${root.path}/$packId');
    if (await target.exists()) {
      await target.delete(recursive: true);
    }
  }

  /// Opens native Android file picker for a `.zip` character pack, validates
  /// `character.json` and all 9 PNG sprites, persists it, and returns the pack.
  Future<CharacterPack?> importPackFromZip() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Select Character Pack (.zip)',
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('Selected .zip file is empty.');
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const FormatException(
          'Could not read that archive. Please select a valid .zip file.');
    }

    // Match root file first or inside a single top-level folder.
    ArchiveFile? findEntry(String fileName) {
      final targetLower = fileName.toLowerCase();
      for (final file in archive.files) {
        if (!file.isFile) continue;
        final normalized = file.name.replaceAll('\\', '/');
        if (normalized.contains('__MACOSX/')) continue;
        final parts = normalized.split('/');
        if (parts.last.startsWith('._')) continue;
        if (parts.last.toLowerCase() == targetLower && parts.length <= 2) {
          return file;
        }
      }
      return null;
    }

    final jsonEntry = findEntry('character.json');
    if (jsonEntry == null) {
      throw const FormatException(
          'Missing "character.json" inside the .zip pack.');
    }

    Map<String, dynamic> meta;
    try {
      final raw = utf8.decode(jsonEntry.content as List<int>);
      meta = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      throw const FormatException(
          '"character.json" contains invalid JSON syntax.');
    }

    final name = (meta['name'] as String?)?.trim() ?? '';
    final bossName = (meta['bossName'] as String?)?.trim() ?? '';
    if (name.isEmpty) {
      throw const FormatException('"character.json" is missing "name".');
    }
    if (bossName.isEmpty) {
      throw const FormatException('"character.json" is missing "bossName".');
    }

    final missing = <String>[];
    final entries = <String, ArchiveFile>{};
    for (final key in kRequiredSpriteKeys) {
      final f = findEntry('$key.png');
      if (f == null) {
        missing.add('$key.png');
      } else {
        entries[key] = f;
      }
    }
    if (missing.isNotEmpty) {
      throw FormatException('Missing required file(s): ${missing.join(', ')}');
    }

    final sprites = <String, Uint8List>{};
    for (final key in kRequiredSpriteKeys) {
      final data = Uint8List.fromList(entries[key]!.content as List<int>);
      await _verifyImageBytes(data, '$key.png');
      sprites[key] = data;
    }

    final idRaw = (meta['id'] as String?)?.trim();
    final pack = CharacterPack(
      id: CharacterPack.slugify((idRaw != null && idRaw.isNotEmpty) ? idRaw : name),
      name: name,
      bossName: bossName,
      winRequiredGoodGates:
          ((meta['winRequiredGoodGates'] as num?)?.round() ?? 5).clamp(0, 5),
      greenGateColor: (meta['greenGateColor'] as String?) ?? '#19BE4B',
      redGateColor: (meta['redGateColor'] as String?) ?? '#F43B2E',
      builtIn: false,
      sprites: sprites,
    );

    return saveCustomPack(pack);
  }

  /// Packages any character pack (built-in template or custom) as a `.zip`
  /// and opens Android's native share/save sheet via `share_plus`.
  Future<void> exportPackAsZip(CharacterPack pack, {String? fileName}) async {
    final archive = Archive();
    final jsonBytes = utf8
        .encode(const JsonEncoder.withIndent('  ').convert(pack.toJson()));
    archive.addFile(ArchiveFile.bytes('character.json', jsonBytes));

    for (final key in kRequiredSpriteKeys) {
      final imgBytes = pack.sprites[key];
      if (imgBytes == null || imgBytes.isEmpty) {
        throw FormatException('Cannot export: missing "$key.png".');
      }
      archive.addFile(ArchiveFile.bytes('$key.png', imgBytes));
    }

    final encoded = ZipEncoder().encode(archive);
    final tempDir = await getTemporaryDirectory();
    final name = fileName ?? '${CharacterPack.slugify(pack.id)}.zip';
    final outFile = File('${tempDir.path}/$name');
    await outFile.writeAsBytes(encoded, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(outFile.path, mimeType: 'application/zip')],
        text: 'Gate Evolution Runner Pack: ${pack.name}',
      ),
    );
  }

  Future<Uint8List> normalizeImageToPng(Uint8List rawBytes) async {
    await _verifyImageBytes(rawBytes, 'selected image');
    final codec = await ui.instantiateImageCodec(
      rawBytes,
      targetWidth: 256,
    );
    final frame = await codec.getNextFrame();
    final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (png == null) {
      throw const FormatException('Failed to convert image to PNG.');
    }
    return png.buffer.asUint8List();
  }

  Future<void> _verifyImageBytes(Uint8List bytes, String label) async {
    if (bytes.isEmpty) {
      throw FormatException('"$label" is empty.');
    }
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } catch (_) {
      throw FormatException('"$label" is not a valid image/PNG file.');
    }
  }
}
