import 'package:flutter_test/flutter_test.dart';
import 'package:focusforge/features/assistant/brain/quick_answers.dart';
import 'package:focusforge/features/assistant/brain/offline_tutor.dart';

void main() {
  test('Pip recognizes questions and shows worked school calculations', () {
    for (final entry in {
      'Why is the sky blue?': 'scatter',
      'capital of India?': 'New Delhi',
      'I scored 36 out of 45': '80%',
      'area of a rectangle 12 cm by 3 cm': '36 cm²',
      'perimeter of a square 2.5 m': '10 m',
    }.entries) {
      expect(OfflineTutor.recognizes(entry.key), isTrue);
      expect(QuickAnswers.answer(entry.key), contains(entry.value));
    }
    expect(QuickAnswers.answer('Tell me the news'), isNull);
    expect(
      QuickAnswers.answer('area of a rectangle 12 cm by 3 m'),
      contains('same unit'),
    );
  });
}
