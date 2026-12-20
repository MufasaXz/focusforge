import 'dart:math' as math;

import 'offline_math.dart';

/// Curated, timeless explanations and calculations with explicit units.
/// Only match a whole question. Never treat arbitrary chat as a lookup URL.
abstract final class QuickAnswers {
  static const _facts = {
    'why is the sky blue': 'Air molecules scatter short blue wavelengths of sunlight more than red ones. That scattered blue light reaches your eyes from all directions.',
    'why are sunsets red': 'At sunset sunlight travels through more air. Much of the blue light scatters away, leaving more red and orange light in the direct beam.',
    'how does a rainbow form': 'Sunlight bends as it enters a raindrop, reflects inside and bends again as it leaves. Different colours bend by different amounts, forming a rainbow.',
    'why do stars twinkle': 'Moving layers of air bend starlight by tiny changing amounts. The star appears to flicker even though its light is steady.',
    'why do we have seasons': 'Earth tilts on its axis. The hemisphere leaning toward the Sun gets longer days and more direct light, making it warmer.',
    'why does the moon shine': 'The Moon reflects sunlight. As it orbits Earth we see different amounts of its sunlit side, giving us the phases.',
    'why does ice float': 'Water molecules form a more open structure when they freeze. Ice is less dense than liquid water, so it floats.',
    'why is the sea salty': 'Rain and rivers dissolve minerals from rocks. Rivers carry salts to the ocean, where water evaporates but the salts stay behind.',
    'why are leaves green': 'Chlorophyll absorbs mostly red and blue light for photosynthesis. More green light is reflected or transmitted, so leaves look green.',
    'how do clouds form': 'Water vapour in rising air cools and condenses onto tiny particles. Many small droplets or ice crystals together make a visible cloud.',
    'what causes thunder': 'Lightning rapidly heats air. The air expands suddenly, creating a pressure wave we hear as thunder.',
    'why do we see lightning before thunder': 'Light travels much faster than sound. The flash and the thunder start together, but the flash reaches you first.',
    'how do magnets work': 'Inside a magnet many tiny magnetic regions point in the same direction. Their fields add together. Opposite poles attract and like poles repel.',
    'what is a light year': 'A light-year measures distance. It is how far light travels in a vacuum in one year, about 9.46 trillion kilometres.',
    'what is an algorithm': 'An algorithm is a sequence of clear steps for solving a problem. To find the largest number, keep the biggest one seen so far as you read the list.',
    'what is artificial intelligence': 'AI is software that performs tasks such as recognising patterns or predicting words. Its answers can be wrong, so check important facts with a trusted source.',
    'what is the internet': 'The internet connects computer networks. Messages travel in small packets that are put back together at their destination.',
    'what is a prime number': 'A prime is a whole number greater than 1 with exactly two positive factors, 1 and itself. For example, 7 is prime and 9 is not because 3 × 3 = 9.',
    'what is a noun': 'A noun names a person, place, thing or idea. In “The bird sings”, bird is the noun.',
    'what is a verb': 'A verb describes an action or state. In “The bird sings”, sings is the verb.',
    'what is an adjective': 'An adjective describes a noun. In “a bright star”, bright describes the star.',
    'what is an adverb': 'An adverb can describe how, when or where something happens. In “She reads quietly”, quietly describes how she reads.',
    'what is a metaphor': 'A metaphor describes one thing as another to suggest a shared quality. “Time is a river” suggests that time keeps flowing.',
    'what is a simile': 'A simile compares things using like or as. “The pond was as smooth as glass” compares two smooth surfaces.',
    'which is the largest ocean':
        'The Pacific Ocean is the largest ocean on Earth.',
    'which is the largest planet':
        'Jupiter is the largest planet in our Solar System.',
    'how many planets are there': 'Our Solar System has eight planets. From the Sun outward they are Mercury, Venus, Earth, Mars, Jupiter, Saturn, Uranus and Neptune.',
  };
  static const _capitals = {
    'india': 'New Delhi',
    'nepal': 'Kathmandu',
    'bhutan': 'Thimphu',
    'bangladesh': 'Dhaka',
    'pakistan': 'Islamabad',
    'japan': 'Tokyo',
    'china': 'Beijing',
    'france': 'Paris',
    'germany': 'Berlin',
    'italy': 'Rome',
    'spain': 'Madrid',
    'canada': 'Ottawa',
    'australia': 'Canberra',
    'the uk': 'London',
    'the usa': 'Washington, D.C.',
    'brazil': 'Brasília',
    'egypt': 'Cairo',
    'new zealand': 'Wellington',
    'south korea': 'Seoul',
    'indonesia': 'Jakarta',
    'thailand': 'Bangkok',
    'russia': 'Moscow',
  };
  static String? answer(String input) {
    if (input.length > 180) return null;
    final q = input
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'[?!\.]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(
          RegExp(r'^(?:pip |please |can you |could you )*(?:tell me )?'),
          '',
        )
        .replaceFirst(RegExp(r"^what['’]s "), 'what is ')
        .replaceFirst(RegExp(r'^explain (?:a |an )?'), 'what is a ');
    final capital = RegExp(r'^(?:what is |which is )?(?:the )?capital of (.+)$')
        .firstMatch(q);
    if (capital != null && _capitals.containsKey(capital[1])) {
      return 'The capital of ${capital[1]} is ${_capitals[capital[1]]}.';
    }
    if (_facts[q] case final String result) return result;
    if (q.startsWith('what is ')) {
      final topic = q.substring(8).replaceFirst(RegExp(r'^(?:a|an) '), '');
      final answer =
          _facts['what is a $topic'] ??
          _facts['what is an $topic'] ??
          _facts['what is $topic'];
      if (answer != null) return answer;
    }
    final marks = RegExp(
      r'^(?:i (?:got|scored) )?(\d{1,6}) (?:out of|of) (\d{1,6})(?: marks)?(?:,? (?:what is my |in )?percentage)?$',
    ).firstMatch(q);
    if (marks != null) {
      final n = int.parse(marks[1]!);
      final total = int.parse(marks[2]!);
      if (total == 0) {
        return 'The total possible marks must be greater than zero.';
      }
      return '$n ÷ $total × 100 = ${OfflineMath.format(n * 100 / total)}%';
    }
    final shape = RegExp(
      r'^(?:find |calculate |what is )?(?:the )?(area|perimeter|circumference) of (?:a |the )?(circle|square|rectangle) (?:with )?(?:radius |side |length )?(\d{1,5}(?:\.\d+)?)\s*(cm|m|km)?(?:\s*(?:by|x|×|and)\s*(?:width |breadth )?(\d{1,5}(?:\.\d+)?)\s*(cm|m|km)?)?$',
    ).firstMatch(q);
    if (shape == null) return null;
    final a = double.parse(shape[3]!);
    final b = double.tryParse(shape[5] ?? '');
    if (shape[4] != null && shape[6] != null && shape[4] != shape[6]) {
      return 'Convert both lengths to the same unit first.';
    }
    if ((b != null) != (shape[2] == 'rectangle')) return null;
    final area = shape[1] == 'area';
    final unit = shape[4] ?? shape[6] ?? 'units';
    final result = switch ((shape[2], shape[1])) {
      ('circle', 'area') => ('π × radius²', math.pi * a * a),
      ('circle', _) => ('2 × π × radius', 2 * math.pi * a),
      ('square', 'area') => ('side × side', a * a),
      ('square', 'perimeter') => ('4 × side', 4 * a),
      ('rectangle', 'area') => ('length × width', a * b!),
      ('rectangle', 'perimeter') => ('2 × (length + width)', 2 * (a + b!)),
      _ => null,
    };
    if (result == null) return null;
    return '${result.$1} ${shape[2] == 'circle' ? '≈' : '='} ${OfflineMath.format(result.$2)} $unit${area ? '²' : ''}';
  }
}
