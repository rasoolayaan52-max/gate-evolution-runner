import 'dart:typed_data';
import 'package:flutter/material.dart';

/// 5 evenly spaced top mystery slots (`y = 6%..14.5%`).
/// Uncollected: yellow-gold rounded square (#F5C418, 2px #C48F00 border,
/// 4 tiny corner rivets) with bold white `?` outlined crisply in black.
/// Collected: floating good_item or bad_item icon with NO box behind it.
class MysterySlotRow extends StatelessWidget {
  final List<bool?> slotResults; // null = mystery, true = good, false = bad
  final Uint8List? goodItemBytes;
  final Uint8List? badItemBytes;

  const MysterySlotRow({
    super.key,
    required this.slotResults,
    required this.goodItemBytes,
    required this.badItemBytes,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: List.generate(5, (i) {
        final result = i < slotResults.length ? slotResults[i] : null;
        if (result == null) {
          return const _MysteryBox();
        }
        final bytes = result ? goodItemBytes : badItemBytes;
        return AspectRatio(
          aspectRatio: 1,
          child: bytes != null
              ? Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                )
              : Icon(
                  result ? Icons.check_circle : Icons.cancel,
                  color: result ? const Color(0xFF19BE4B) : const Color(0xFFF43B2E),
                  size: 36,
                ),
        );
      }),
    );
  }
}

class _MysteryBox extends StatelessWidget {
  const _MysteryBox();

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: _MysteryBoxPainter(),
        child: Center(
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Crisp black outline around bold white `?`
              Text(
                '?',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 4.5
                    ..strokeJoin = StrokeJoin.round
                    ..color = Colors.black,
                ),
              ),
              const Text(
                '?',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MysteryBoxPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(1.0),
      const Radius.circular(8),
    );

    // Bright yellow-gold fill (#F5C418)
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFFF5C418));

    // 2px crisp gold-brown border (#C48F00)
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = const Color(0xFFC48F00),
    );

    // 4 tiny corner rivets
    const inset = 6.5;
    final rivetPaint = Paint()..color = const Color(0xFFC48F00);
    final rivets = [
      Offset(inset, inset),
      Offset(size.width - inset, inset),
      Offset(inset, size.height - inset),
      Offset(size.width - inset, size.height - inset),
    ];
    for (final pt in rivets) {
      canvas.drawCircle(pt, 2.0, rivetPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
