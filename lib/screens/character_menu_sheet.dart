import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/character_pack.dart';
import '../services/pack_repository.dart';

class CharacterMenuSheet extends StatefulWidget {
  final PackRepository repository;
  final List<CharacterPack> packs;
  final String selectedHeroPackId;
  final String selectedBossPackId;
  final Future<void> Function(
    List<CharacterPack> updatedPacks,
    String heroPackId,
    String bossPackId,
  ) onChanged;

  const CharacterMenuSheet({
    super.key,
    required this.repository,
    required this.packs,
    required this.selectedHeroPackId,
    required this.selectedBossPackId,
    required this.onChanged,
  });

  @override
  State<CharacterMenuSheet> createState() => _CharacterMenuSheetState();
}

class _CharacterMenuSheetState extends State<CharacterMenuSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final ImagePicker _imagePicker = ImagePicker();

  late List<CharacterPack> _packs;
  late String _heroId;
  late String _bossId;

  bool _busy = false;
  String? _statusMsg;
  bool _statusIsError = false;

  // Create Character builder state
  final TextEditingController _heroNameCtrl = TextEditingController();
  final TextEditingController _bossNameCtrl = TextEditingController();
  int _winRequired = 5;
  Color _greenColor = const Color(0xFF19BE4B);
  Color _redColor = const Color(0xFFF43B2E);
  final Map<String, Uint8List> _draftSprites = {};

  static const _greenOptions = [
    Color(0xFF19BE4B),
    Color(0xFF10B981),
    Color(0xFF0EA5E9),
    Color(0xFFF59E0B),
  ];
  static const _redOptions = [
    Color(0xFFF43B2E),
    Color(0xFFE53935),
    Color(0xFFDC2626),
    Color(0xFF7C3AED),
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _packs = List<CharacterPack>.from(widget.packs);
    _heroId = widget.selectedHeroPackId;
    _bossId = widget.selectedBossPackId;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _heroNameCtrl.dispose();
    _bossNameCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String? message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMsg = message;
      _statusIsError = isError;
    });
  }

  Future<void> _commitSelection(String heroId, String bossId) async {
    setState(() {
      _heroId = heroId;
      _bossId = bossId;
    });
    await widget.onChanged(_packs, _heroId, _bossId);
  }

  Future<void> _importZip() async {
    if (_busy) return;
    setState(() => _busy = true);
    _setStatus(null);
    try {
      final imported = await widget.repository.importPackFromZip();
      if (imported == null) return;
      _packs = [
        ..._packs.where((p) => p.id != imported.id),
        imported,
      ];
      await _commitSelection(imported.id, imported.id);
      _setStatus('Imported "${imported.name}" and selected it!');
    } catch (e) {
      _setStatus(_friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportTemplate([CharacterPack? specific]) async {
    if (_busy) return;
    final target = specific ??
        _packs.firstWhere(
          (p) => p.builtIn,
          orElse: () => _packs.first,
        );
    setState(() => _busy = true);
    _setStatus(null);
    try {
      await widget.repository.exportPackAsZip(
        target,
        fileName: specific == null ? 'gate-runner-template.zip' : null,
      );
      _setStatus('Opened share sheet for "${target.name}".');
    } catch (e) {
      _setStatus(_friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deletePack(CharacterPack pack) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Custom Pack?'),
        content: Text('Remove "${pack.name}" from saved packs?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFE53935)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      await widget.repository.deleteCustomPack(pack.id);
      _packs.removeWhere((p) => p.id == pack.id);
      final nextHero = _heroId == pack.id ? _packs.first.id : _heroId;
      final nextBoss = _bossId == pack.id ? _packs.first.id : _bossId;
      await _commitSelection(nextHero, nextBoss);
      _setStatus('Deleted "${pack.name}".');
    } catch (e) {
      _setStatus(_friendlyError(e), isError: true);
    }
  }

  Future<void> _pickGallerySprite(String key) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
      );
      if (picked == null) return;
      final raw = await picked.readAsBytes();
      final png = await widget.repository.normalizeImageToPng(raw);
      if (!mounted) return;
      setState(() {
        _draftSprites[key] = png;
      });
      _setStatus(null);
    } catch (e) {
      _setStatus(_friendlyError(e), isError: true);
    }
  }

  void _prefillMissingFromStarter() {
    final starter = _packs.firstWhere(
      (p) => p.builtIn,
      orElse: () => _packs.first,
    );
    var filled = 0;
    for (final key in kRequiredSpriteKeys) {
      if (!_draftSprites.containsKey(key) && starter.sprites.containsKey(key)) {
        _draftSprites[key] = starter.sprites[key]!;
        filled++;
      }
    }
    setState(() {});
    _setStatus(
      filled > 0
          ? 'Filled $filled empty slot(s) from "${starter.name}".'
          : 'All 9 slots already have images.',
    );
  }

  CharacterPack _buildDraftPack() {
    final heroName = _heroNameCtrl.text.trim();
    final bossName = _bossNameCtrl.text.trim();
    if (heroName.isEmpty) {
      throw const FormatException('Please enter a Hero Name.');
    }
    if (bossName.isEmpty) {
      throw const FormatException('Please enter a Boss Name.');
    }
    final missing = kRequiredSpriteKeys
        .where((k) => !_draftSprites.containsKey(k))
        .map((k) => '$k.png')
        .toList();
    if (missing.isNotEmpty) {
      throw FormatException('Missing images for: ${missing.join(', ')}');
    }

    return CharacterPack(
      id: CharacterPack.slugify(heroName),
      name: heroName,
      bossName: bossName,
      winRequiredGoodGates: _winRequired,
      greenGateColor: CharacterPack.colorToHex(_greenColor),
      redGateColor: CharacterPack.colorToHex(_redColor),
      builtIn: false,
      sprites: Map<String, Uint8List>.from(_draftSprites),
    );
  }

  Future<void> _saveBuilderPack() async {
    if (_busy) return;
    setState(() => _busy = true);
    _setStatus(null);
    try {
      final draft = _buildDraftPack();
      final saved = await widget.repository.saveCustomPack(draft);
      _packs = [
        ..._packs.where((p) => p.id != saved.id),
        saved,
      ];
      await _commitSelection(saved.id, saved.id);
      _heroNameCtrl.clear();
      _bossNameCtrl.clear();
      _draftSprites.clear();
      _setStatus('Saved "${saved.name}" and selected it!');
      _tabController.animateTo(0);
    } catch (e) {
      _setStatus(_friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBuilderPack() async {
    if (_busy) return;
    setState(() => _busy = true);
    _setStatus(null);
    try {
      final draft = _buildDraftPack();
      await widget.repository.exportPackAsZip(draft);
      _setStatus('Exported "${draft.name}.zip"!');
    } catch (e) {
      _setStatus(_friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(Object err) {
    final text = err.toString();
    return text.replaceFirst('FormatException: ', '');
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.88;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: Color(0xFFF6F5F3),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Characters & Packs',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF1F2937),
                        ),
                      ),
                      Text(
                        'Mix & match any Hero and Boss, or import a .zip pack',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),

          // Tabs
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFE5E2DC),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(3),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: const Color(0xFF1F2937),
                  borderRadius: BorderRadius.circular(9),
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: Colors.white,
                unselectedLabelColor: const Color(0xFF4B5563),
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
                tabs: const [
                  Tab(text: 'Roster'),
                  Tab(text: 'Create Character'),
                ],
              ),
            ),
          ),

          if (_statusMsg != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? const Color(0xFFFEE2E2)
                      : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _statusIsError
                        ? const Color(0xFF991B1B)
                        : const Color(0xFF166534),
                  ),
                ),
              ),
            ),

          const SizedBox(height: 8),

          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildRosterTab(),
                _buildBuilderTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRosterTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
      children: [
        // Import / Export buttons
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _busy ? null : _importZip,
                icon: const Icon(Icons.file_upload_outlined, size: 18),
                label: const Text('Import Pack (.zip)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1F2937),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => _exportTemplate(),
                icon: const Icon(Icons.download_outlined, size: 18),
                label: const Text('Export Template'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1F2937),
                  side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),
        const Text(
          'Select Hero',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _packs.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 0.92,
          ),
          itemBuilder: (ctx, i) {
            final pack = _packs[i];
            final selected = pack.id == _heroId;
            return _PackCard(
              title: pack.name,
              subtitle: 'Need ${pack.winRequiredGoodGates}/5 gates',
              imageBytes: pack.sprites['stage_5'] ?? pack.sprites['stage_0'],
              badge: pack.builtIn ? 'Built-in' : 'Custom',
              selected: selected,
              accentColor: const Color(0xFF19BE4B),
              onTap: () => _commitSelection(pack.id, _bossId),
              onDelete: pack.builtIn ? null : () => _deletePack(pack),
              onExport: () => _exportTemplate(pack),
            );
          },
        ),

        const SizedBox(height: 16),
        const Text(
          'Select Boss (Mix & Match)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _packs.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.0,
          ),
          itemBuilder: (ctx, i) {
            final pack = _packs[i];
            final selected = pack.id == _bossId;
            return _PackCard(
              title: pack.bossName,
              subtitle: 'From ${pack.name}',
              imageBytes: pack.sprites['boss'],
              badge: pack.builtIn ? 'Built-in' : 'Custom',
              selected: selected,
              accentColor: const Color(0xFFF43B2E),
              onTap: () => _commitSelection(_heroId, pack.id),
            );
          },
        ),

        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF19BE4B),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            child: const Text('Ready to Run'),
          ),
        ),
      ],
    );
  }

  Widget _buildBuilderTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _heroNameCtrl,
                decoration: InputDecoration(
                  labelText: 'Hero Name',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _bossNameCtrl,
                decoration: InputDecoration(
                  labelText: 'Boss Name',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        Row(
          children: [
            const Text(
              'Gates to Win: ',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
            DropdownButton<int>(
              value: _winRequired,
              items: [1, 2, 3, 4, 5]
                  .map((v) => DropdownMenuItem(value: v, child: Text('$v / 5')))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _winRequired = v);
              },
            ),
            const Spacer(),
            ..._greenOptions.map((c) => _ColorDot(
                  color: c,
                  selected: _greenColor == c,
                  onTap: () => setState(() => _greenColor = c),
                )),
            const SizedBox(width: 6),
            ..._redOptions.take(2).map((c) => _ColorDot(
                  color: c,
                  selected: _redColor == c,
                  onTap: () => setState(() => _redColor = c),
                )),
          ],
        ),

        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Sprites (9 transparent PNGs)',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
            ),
            TextButton(
              onPressed: _prefillMissingFromStarter,
              child: const Text(
                'Fill missing',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),

        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: kRequiredSpriteKeys.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 0.92,
          ),
          itemBuilder: (ctx, i) {
            final key = kRequiredSpriteKeys[i];
            final bytes = _draftSprites[key];
            return InkWell(
              onTap: () => _pickGallerySprite(key),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: bytes != null ? const Color(0xFFF0FDF4) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: bytes != null
                        ? const Color(0xFF19BE4B)
                        : const Color(0xFFCBD5E1),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (bytes != null)
                      Expanded(
                        child: Image.memory(bytes, fit: BoxFit.contain),
                      )
                    else
                      const Expanded(
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          color: Color(0xFF94A3B8),
                          size: 28,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      kSpriteLabels[key] ?? key,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: ElevatedButton(
                onPressed: _busy ? null : _saveBuilderPack,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF19BE4B),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                child: const Text('Save to Game'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: OutlinedButton(
                onPressed: _busy ? null : _exportBuilderPack,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1F2937),
                  side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: const Text('Export .zip'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PackCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final Uint8List? imageBytes;
  final String badge;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final VoidCallback? onExport;

  const _PackCard({
    required this.title,
    required this.subtitle,
    required this.imageBytes,
    required this.badge,
    required this.selected,
    required this.accentColor,
    required this.onTap,
    this.onDelete,
    this.onExport,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? accentColor : const Color(0xFFE2E8F0),
            width: selected ? 2.5 : 1.0,
          ),
        ),
        child: Stack(
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 10),
                Expanded(
                  child: imageBytes != null
                      ? Image.memory(imageBytes!, fit: BoxFit.contain)
                      : const Icon(Icons.person_outline, size: 42),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF1F2937),
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF6B7280),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (onExport != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: InkWell(
                      onTap: onExport,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text(
                          'Export .zip',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Positioned(
              top: 0,
              left: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badge == 'Custom'
                      ? const Color(0xFFDBEAFE)
                      : const Color(0xFFE5E7EB),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: badge == 'Custom'
                        ? const Color(0xFF1D4ED8)
                        : const Color(0xFF4B5563),
                  ),
                ),
              ),
            ),
            if (onDelete != null)
              Positioned(
                top: -4,
                right: -4,
                child: IconButton(
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  color: const Color(0xFFE53935),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(left: 4),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? const Color(0xFF111827) : Colors.white,
            width: selected ? 2.5 : 1.5,
          ),
        ),
      ),
    );
  }
}
