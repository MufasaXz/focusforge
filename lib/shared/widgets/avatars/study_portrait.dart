import 'dart:math' as math;

import 'level_frame.dart';

import 'package:flutter/material.dart';

import '../../../core/models/study_avatar.dart';

/// Original vector portraits, drawn locally at any pixel density.
class StudyPortrait extends StatelessWidget {
  const StudyPortrait({
    super.key,
    required this.avatar,
    this.size = 80,
    this.framed = false,
    this.animate = false,
  });
  final bool framed;
  final bool animate;
  final StudyAvatar avatar;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.all(framed ? size * .10 : 0),
          child: ClipOval(
            child: CustomPaint(painter: StudyPortraitPainter(avatar)),
          ),
        ),
        if (framed) LevelFrame(level: avatar.unlockLevel, animate: animate),
      ],
    ),
  );
}

class StudyPortraitPainter extends CustomPainter {
  const StudyPortraitPainter(this.avatar);
  final StudyAvatar avatar;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    const ink = Color(0xFF141B29);
    const cream = Color(0xFFFFF4E3);
    final c = avatar.color;
    final accent = Color.lerp(c, Colors.white, .62)!;
    final deep = Color.lerp(c, avatar.background, .45)!;
    final shade = Color.lerp(c, ink, .28)!;

    void oval(Rect r, Color color) =>
        canvas.drawOval(r, Paint()..color = color);
    void circle(double x, double y, double radius, Color color) =>
        canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);
    void line(List<Offset> points, Color color, double width) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    void shape(List<Offset> points, Color color) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(path, Paint()..color = color);
    }

    void round(Rect rect, double radius, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()..color = color,
    );

    void star(double x, double y, double radius, [Color? color]) {
      shape([
        Offset(x, y - radius),
        Offset(x + radius * .28, y - radius * .28),
        Offset(x + radius, y),
        Offset(x + radius * .28, y + radius * .28),
        Offset(x, y + radius),
        Offset(x - radius * .28, y + radius * .28),
        Offset(x - radius, y),
        Offset(x - radius * .28, y - radius * .28),
      ], color ?? accent);
    }

    // Layered cosmic/studio backdrop.
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(avatar.background, c, .34)!,
            avatar.background,
            Color.lerp(avatar.background, ink, .35)!,
          ],
          stops: const [0.0, 0.65, 1.0],
          center: const Alignment(-.35, -.45),
          radius: 1.25,
        ).createShader(const Rect.fromLTWH(0, 0, 100, 100)),
    );

    // Orbital ring behind higher-level companions.
    canvas.drawCircle(
      const Offset(50, 50),
      40,
      Paint()
        ..color = accent.withValues(alpha: avatar.unlockLevel >= 20 ? .22 : .12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = avatar.unlockLevel >= 35 ? 1.2 : .8,
    );
    star(15, 25, 2.8);
    star(84, 21, 2.3);
    circle(85, 69, 1.2, accent.withValues(alpha: .7));

    // Shared tailored shoulders & collar base.
    oval(const Rect.fromLTWH(17, 74, 66, 42), deep);
    shape(const [
      Offset(33, 79),
      Offset(50, 89),
      Offset(67, 79),
      Offset(59, 98),
      Offset(41, 98),
    ], accent.withValues(alpha: .9));

    switch (avatar.kind) {
      case 0: // Scout (Lvl 1): Retro-futuristic explorer bot.
        line(const [Offset(50, 27), Offset(54, 14)], c, 2.8);
        circle(54, 13, 4.2, const Color(0xFF7BE8FF));
        circle(54, 13, 2.1, Colors.white);
        round(const Rect.fromLTWH(15, 44, 10, 20), 4.5, shade);
        round(const Rect.fromLTWH(75, 44, 10, 20), 4.5, shade);
        round(const Rect.fromLTWH(23, 27, 54, 51), 19, c);
        // Subtle helmet rim sheen.
        canvas.drawArc(
          const Rect.fromLTWH(26, 30, 48, 44),
          math.pi * 1.15,
          math.pi * .7,
          false,
          Paint()
            ..color = Colors.white.withValues(alpha: .35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        );
        round(const Rect.fromLTWH(29, 36, 42, 29), 13, ink);
        circle(50, 50.5, 11, cream);
        circle(51.5, 51, 7.2, const Color(0xFF42C5E8));
        circle(52.5, 51, 3.8, ink);
        circle(55, 48, 2, Colors.white);
        line(const [Offset(44, 70), Offset(50, 73), Offset(56, 70)], ink, 2);

      case 1: // Ember Fox (Lvl 5): Flame-tipped kitsune with sleek mask.
        star(19, 64, 2.2, const Color(0xFFFFD37A));
        star(82, 34, 2.5, const Color(0xFFFFD37A));
        // Swept ears with blazing tips.
        shape(const [Offset(21, 46), Offset(18, 15), Offset(42, 32)], c);
        shape(const [Offset(79, 46), Offset(82, 15), Offset(58, 32)], c);
        shape(const [
          Offset(19, 25),
          Offset(18, 15),
          Offset(28, 22),
        ], const Color(0xFFFFD166));
        shape(const [
          Offset(81, 25),
          Offset(82, 15),
          Offset(72, 22),
        ], const Color(0xFFFFD166));
        shape(const [
          Offset(25, 37),
          Offset(24, 22),
          Offset(37, 33),
        ], const Color(0xFF2B142C));
        shape(const [
          Offset(75, 37),
          Offset(76, 22),
          Offset(63, 33),
        ], const Color(0xFF2B142C));
        oval(const Rect.fromLTWH(21, 30, 58, 46), c);
        // Cheek ruff & muzzle.
        shape(const [
          Offset(17, 50),
          Offset(31, 56),
          Offset(50, 66),
          Offset(69, 56),
          Offset(83, 50),
          Offset(70, 73),
          Offset(50, 84),
          Offset(30, 73),
        ], cream);
        // Bandit eye markings.
        oval(const Rect.fromLTWH(29, 42, 16, 11), const Color(0xFF3E1929));
        oval(const Rect.fromLTWH(55, 42, 16, 11), const Color(0xFF3E1929));
        for (final x in [37.0, 63.0]) {
          oval(
            Rect.fromCenter(center: Offset(x, 47.5), width: 8, height: 6.5),
            const Color(0xFFFFD36B),
          );
          circle(x, 47.5, 2.2, ink);
          circle(x + 1.4, 46, 1.1, Colors.white);
        }
        // Flame mark on forehead.
        shape(const [
          Offset(50, 32),
          Offset(54, 40),
          Offset(50, 44),
          Offset(46, 40),
        ], const Color(0xFFFFD166));
        shape(const [Offset(46, 65), Offset(54, 65), Offset(50, 70)], ink);
        line(const [Offset(50, 70), Offset(47, 74)], ink, 1.4);
        line(const [Offset(50, 70), Offset(53, 74)], ink, 1.4);

      case 2: // Orbit (Lvl 10): Panoramic helmet reflecting a ringed planet.
        circle(50, 50, 31, accent);
        circle(50, 50, 26.5, shade);
        round(const Rect.fromLTWH(25, 29, 50, 39), 18, ink);
        // Nebula & ringed planet inside the glass visor.
        circle(60, 44, 6.5, const Color(0xFF5D9CFF));
        canvas.save();
        canvas.translate(60, 44);
        canvas.rotate(-.38);
        canvas.drawOval(
          const Rect.fromLTWH(-11, -3, 22, 6),
          Paint()
            ..color = const Color(0xFFFFD584).withValues(alpha: .85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        canvas.restore();
        // Curved glass reflection.
        canvas.drawArc(
          const Rect.fromLTWH(29, 33, 38, 30),
          math.pi * 1.05,
          math.pi * .65,
          false,
          Paint()
            ..color = Colors.white.withValues(alpha: .28)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round,
        );
        // Glowing HUD eyes.
        round(const Rect.fromLTWH(34, 48, 10, 5), 2.5, const Color(0xFF7CE8FF));
        round(const Rect.fromLTWH(56, 48, 10, 5), 2.5, const Color(0xFF7CE8FF));
        round(const Rect.fromLTWH(42, 72, 16, 5), 2.5, accent);
        star(37, 38, 2.4);

      case 3: // Sage Owl (Lvl 15): Scholarly owl with brass spectacles.
        // Ear tufts.
        shape(const [Offset(23, 39), Offset(18, 18), Offset(40, 29)], c);
        shape(const [Offset(77, 39), Offset(82, 18), Offset(60, 29)], c);
        oval(const Rect.fromLTWH(21, 26, 58, 55), c);
        // Facial discs.
        oval(const Rect.fromLTWH(25, 34, 26, 31), cream);
        oval(const Rect.fromLTWH(49, 34, 26, 31), cream);
        // Wise amber eyes.
        for (final x in [38.5, 61.5]) {
          circle(x, 48, 7.5, const Color(0xFFE09F3E));
          circle(x, 48, 4.2, ink);
          circle(x + 1.5, 46, 1.7, Colors.white);
        }
        // Brass round spectacles.
        for (final x in [38.5, 61.5]) {
          canvas.drawCircle(
            Offset(x, 48),
            10.5,
            Paint()
              ..color = const Color(0xFFD9B26F)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.9,
          );
        }
        line(
          const [Offset(49, 48), Offset(51, 48)],
          const Color(0xFFD9B26F),
          1.9,
        );
        // Crescent brow mark.
        circle(50, 32, 3.6, accent);
        circle(51.5, 31, 3, c);
        // Beak & scalloped plumage.
        shape(const [
          Offset(45, 58),
          Offset(55, 58),
          Offset(50, 68),
        ], const Color(0xFFF2AA4C));
        for (final x in [39.0, 50.0, 61.0]) {
          line(
            [Offset(x - 3, 73), Offset(x, 76), Offset(x + 3, 73)],
            cream,
            1.5,
          );
        }

      case 4: // Nova Cat (Lvl 20): Cosmic lynx with tufted ears & star brow.
        // Tall tufted lynx ears.
        shape(const [Offset(22, 46), Offset(20, 14), Offset(43, 33)], c);
        shape(const [Offset(78, 46), Offset(80, 14), Offset(57, 33)], c);
        line(const [Offset(20, 14), Offset(18, 9)], accent, 2);
        line(const [Offset(80, 14), Offset(82, 9)], accent, 2);
        shape(const [
          Offset(27, 35),
          Offset(25, 22),
          Offset(37, 33),
        ], const Color(0xFF47257A));
        shape(const [
          Offset(73, 35),
          Offset(75, 22),
          Offset(63, 33),
        ], const Color(0xFF47257A));
        oval(const Rect.fromLTWH(22, 29, 56, 50), c);
        // Cosmic third-eye star & cheek tufts.
        star(50, 38, 4.6, const Color(0xFFFFE082));
        for (final x in [37.0, 63.0]) {
          oval(
            Rect.fromCenter(center: Offset(x, 53), width: 12, height: 8.5),
            ink,
          );
          oval(
            Rect.fromCenter(center: Offset(x, 53), width: 3.4, height: 6.8),
            const Color(0xFF7CF7FF),
          );
          circle(x + 1, 51, 1.1, Colors.white);
        }
        shape(const [
          Offset(46, 62),
          Offset(54, 62),
          Offset(50, 66),
        ], const Color(0xFFFF9BD2));
        line(
          const [Offset(50, 66), Offset(46, 69.5), Offset(43, 68.5)],
          ink,
          1.5,
        );
        line(
          const [Offset(50, 66), Offset(54, 69.5), Offset(57, 68.5)],
          ink,
          1.5,
        );
        // Starlight whiskers.
        line(const [Offset(18, 58), Offset(33, 60)], accent, 1.5);
        line(const [Offset(20, 64), Offset(33, 64)], accent, 1.5);
        line(const [Offset(67, 60), Offset(82, 58)], accent, 1.5);
        line(const [Offset(67, 64), Offset(80, 64)], accent, 1.5);

      case 5: // Ripple (Lvl 25): Bioluminescent axolotl with rising bubbles.
        circle(20, 18, 2.5, const Color(0xFF9DF2FF).withValues(alpha: .55));
        circle(80, 34, 3, const Color(0xFF9DF2FF).withValues(alpha: .5));
        circle(76, 17, 1.8, Colors.white.withValues(alpha: .55));
        // Six coral branching gills with glowing tips.
        for (final side in [-1, 1]) {
          for (var n = 0; n < 3; n++) {
            final y = 36 + n * 11.0;
            line(
              [
                Offset(50 + side * 22.0, y + 6),
                Offset(50 + side * 36.0, y),
                Offset(50 + side * 40.0, y - 5),
              ],
              const Color(0xFFFF5E9F),
              5.2,
            );
            circle(50 + side * 40.0, y - 5, 3.3, const Color(0xFFFFD6EC));
          }
        }
        oval(const Rect.fromLTWH(23, 29, 54, 50), c);
        // Shimmering pearl gem.
        circle(50, 37, 3.6, const Color(0xFFB5F8FF));
        circle(49, 36, 1.4, Colors.white);
        for (final x in [37.0, 63.0]) {
          circle(x, 51, 4.4, ink);
          circle(x + 1.2, 49.5, 1.5, Colors.white);
          oval(
            Rect.fromCenter(center: Offset(x, 60.5), width: 10.5, height: 4.5),
            const Color(0xFFFF5C93),
          );
        }
        canvas.drawArc(
          const Rect.fromLTWH(42, 58, 16, 10),
          .15,
          math.pi - .3,
          false,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.1
            ..strokeCap = StrokeCap.round,
        );

      case 6: // Frost Wolf (Lvl 30): Glacial alpha wolf with ice shards.
        // Frost shards rising behind shoulders.
        shape(const [
          Offset(16, 74),
          Offset(13, 56),
          Offset(23, 66),
        ], const Color(0xFFC8F7FF));
        shape(const [
          Offset(84, 74),
          Offset(87, 56),
          Offset(77, 66),
        ], const Color(0xFFC8F7FF));
        // Angular wolf ears.
        shape(const [Offset(22, 46), Offset(19, 14), Offset(41, 31)], shade);
        shape(const [Offset(78, 46), Offset(81, 14), Offset(59, 31)], shade);
        shape(const [Offset(25, 39), Offset(23, 20), Offset(37, 32)], c);
        shape(const [Offset(75, 39), Offset(77, 20), Offset(63, 32)], c);
        // Sculpted wolf head & mane.
        shape(const [
          Offset(20, 46),
          Offset(26, 29),
          Offset(50, 26),
          Offset(74, 29),
          Offset(80, 46),
          Offset(72, 71),
          Offset(50, 84),
          Offset(28, 71),
        ], c);
        // Ice-white jaw & bridge.
        shape(const [
          Offset(29, 54),
          Offset(43, 57),
          Offset(50, 46),
          Offset(57, 57),
          Offset(71, 54),
          Offset(66, 73),
          Offset(50, 83),
          Offset(34, 73),
        ], cream);
        // Fierce icy eyes.
        shape(const [
          Offset(31, 47),
          Offset(42, 49),
          Offset(39, 53),
          Offset(32, 51),
        ], const Color(0xFF143554));
        shape(const [
          Offset(69, 47),
          Offset(58, 49),
          Offset(61, 53),
          Offset(68, 51),
        ], const Color(0xFF143554));
        circle(37, 50, 2.2, const Color(0xFF7AF2FF));
        circle(63, 50, 2.2, const Color(0xFF7AF2FF));
        shape(const [Offset(45, 65), Offset(55, 65), Offset(50, 71)], ink);
        line(const [Offset(50, 71), Offset(50, 76)], ink, 1.6);

      case 7: // Moss Dragon (Lvl 35): Ancient forest wyrmling with obsidian horns.
        // Curved horns.
        shape(const [
          Offset(27, 39),
          Offset(20, 14),
          Offset(32, 23),
          Offset(38, 31),
        ], cream);
        shape(const [
          Offset(73, 39),
          Offset(80, 14),
          Offset(68, 23),
          Offset(62, 31),
        ], cream);
        // Leafy dragon ear fins.
        shape(const [
          Offset(24, 41),
          Offset(10, 34),
          Offset(15, 53),
          Offset(27, 57),
        ], shade);
        shape(const [
          Offset(76, 41),
          Offset(90, 34),
          Offset(85, 53),
          Offset(73, 57),
        ], shade);
        oval(const Rect.fromLTWH(23, 28, 54, 48), c);
        // Jade diamond forehead gem.
        shape(const [
          Offset(50, 28),
          Offset(56, 36),
          Offset(50, 44),
          Offset(44, 36),
        ], const Color(0xFF47F5B4));
        shape(const [
          Offset(50, 31),
          Offset(53, 36),
          Offset(50, 41),
          Offset(47, 36),
        ], Colors.white.withValues(alpha: .7));
        // Golden dragon eyes.
        for (final x in [37.0, 63.0]) {
          oval(
            Rect.fromCenter(center: Offset(x, 49), width: 9, height: 10),
            ink,
          );
          oval(
            Rect.fromCenter(center: Offset(x, 49), width: 3.5, height: 7),
            const Color(0xFFFFD866),
          );
          circle(x + 1, 47, 1.3, Colors.white);
        }
        // Armored broad snout.
        round(const Rect.fromLTWH(29, 58, 42, 22), 11, accent);
        circle(41, 65, 1.9, ink);
        circle(59, 65, 1.9, ink);
        line(const [Offset(41, 73), Offset(50, 75), Offset(59, 73)], ink, 1.7);
        circle(19, 27, 1.8, const Color(0xFFD6FF8E));
        circle(81, 62, 1.6, const Color(0xFFD6FF8E));

      case 8: // Eclipse (Lvl 40): Celestial shadow guardian with solar corona halo.
        // Glowing solar-eclipse corona behind the hood.
        canvas.drawCircle(
          const Offset(50, 46),
          31,
          Paint()
            ..color = const Color(0xFF93B4FF).withValues(alpha: .32)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5,
        );
        canvas.drawCircle(
          const Offset(50, 46),
          28.5,
          Paint()
            ..color = const Color(0xFFEAF0FF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        // Hooded mantle.
        shape(const [
          Offset(20, 76),
          Offset(24, 38),
          Offset(50, 20),
          Offset(76, 38),
          Offset(80, 76),
        ], c);
        // Deep shadow face inside hood.
        oval(const Rect.fromLTWH(30, 33, 40, 41), ink);
        // Crescent glowing eyes.
        for (final x in [41.0, 59.0]) {
          circle(x, 51, 5, const Color(0xFFA7C6FF));
          circle(x, 49, 4.4, ink);
        }
        // Forehead eclipse sigil.
        circle(50, 40, 3.8, const Color(0xFFFFDE8A));
        circle(50, 40, 2.5, ink);
        star(23, 21, 3.2, const Color(0xFFFFDE8A));

      case 9: // Sol Phoenix (Lvl 45): Blazing solar firebird with wing collar & crest.
        // Solar halo disc.
        canvas.drawCircle(
          const Offset(50, 46),
          32,
          Paint()
            ..shader = RadialGradient(
              colors: [
                const Color(0xFFFFEE88).withValues(alpha: .48),
                const Color(0xFFFF6D3B).withValues(alpha: 0),
              ],
            ).createShader(const Rect.fromLTWH(18, 14, 64, 64)),
        );
        // Flame wing shoulders.
        shape(const [
          Offset(16, 86),
          Offset(24, 65),
          Offset(42, 82),
        ], const Color(0xFFFF6B3D));
        shape(const [
          Offset(84, 86),
          Offset(76, 65),
          Offset(58, 82),
        ], const Color(0xFFFF6B3D));
        // Sweeping three-plume fire crest.
        shape(const [
          Offset(24, 42),
          Offset(21, 18),
          Offset(39, 29),
          Offset(50, 11),
          Offset(61, 29),
          Offset(79, 18),
          Offset(76, 42),
        ], const Color(0xFFFF783B));
        oval(const Rect.fromLTWH(24, 29, 52, 50), c);
        // Radiant mask around fierce eyes.
        shape(const [
          Offset(26, 45),
          Offset(42, 48),
          Offset(50, 42),
          Offset(58, 48),
          Offset(74, 45),
          Offset(66, 60),
          Offset(50, 56),
          Offset(34, 60),
        ], cream);
        for (final x in [38.0, 62.0]) {
          circle(x, 51, 4.2, ink);
          circle(x + 1.2, 49.5, 1.5, Colors.white);
        }
        // Gilded hooked beak.
        shape(const [
          Offset(45, 57),
          Offset(55, 57),
          Offset(50, 70),
        ], const Color(0xFFFF9124));
        star(50, 22, 3.2, const Color(0xFFFFF4B8));

      case 10: // Zenith (Lvl 50): Apex mythic astral sovereign with crown & satellites.
        // Twin orbiting constellation rings.
        canvas.save();
        canvas.translate(50, 49);
        canvas.rotate(-.32);
        canvas.drawOval(
          const Rect.fromLTWH(-40, -14, 80, 28),
          Paint()
            ..color = const Color(0xFFFFE594).withValues(alpha: .55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        canvas.restore();
        // Prismatic crown spikes.
        shape(const [
          Offset(30, 30),
          Offset(35, 14),
          Offset(44, 24),
          Offset(50, 9),
          Offset(56, 24),
          Offset(65, 14),
          Offset(70, 30),
        ], const Color(0xFFFFDF85));
        // Sovereign helm & visor.
        circle(50, 50, 25, accent);
        circle(50, 50, 22, shade);
        round(const Rect.fromLTWH(29, 34, 42, 31), 15, ink);
        // Radiant diamond eyes + prism core.
        star(40, 49, 5, const Color(0xFF96F7FF));
        star(60, 49, 5, const Color(0xFF96F7FF));
        star(50, 20, 4.5, Colors.white);
        // Orbiting satellite gems.
        circle(18, 61, 3.5, const Color(0xFFFFDF85));
        circle(82, 37, 3.5, const Color(0xFF96F7FF));
        round(
          const Rect.fromLTWH(42, 71, 16, 4.5),
          2.2,
          const Color(0xFFFFDF85),
        );
    }

    // Expedition rank pip on the collar.
    round(const Rect.fromLTWH(64, 87, 9, 4.5), 1.5, c);
    if (avatar.unlockLevel >= 25) {
      star(18, 77, 3, const Color(0xFFFFE28A));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StudyPortraitPainter oldDelegate) =>
      oldDelegate.avatar != avatar;
}
