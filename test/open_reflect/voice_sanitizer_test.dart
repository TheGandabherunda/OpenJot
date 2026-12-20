import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/services/open_reflect/voice_sanitizer.dart';

void main() {
  test('strips Markdown and emoji', () {
    const input = '## Hey there\n\n**That** sounds _really_ hard 😭🙏🏽\n'
        '- first point\n* second point\n1. third\n> quoted\n`code` and '
        '[a link](https://x.y)';
    final out = VoiceSanitizer.sanitize(input);
    expect(out, isNot(contains('*')));
    expect(out, isNot(contains('#')));
    expect(out, isNot(contains('_')));
    expect(out, isNot(contains('`')));
    expect(out, isNot(contains('>')));
    expect(out, isNot(contains('https')));
    expect(RegExp(r'\p{Extended_Pictographic}', unicode: true).hasMatch(out),
        isFalse);
    expect(out,
        'Hey there That sounds really hard first point second point third quoted code and a link');
  });

  test('keeps Kannada combining marks intact', () {
    const kn = 'ಆಫೀಸ್‌ನಲ್ಲಿ ಈ ರೀತಿ ಒತ್ತಡ ಸಹಜ.';
    expect(VoiceSanitizer.sanitize(kn), kn);
  });

  test('script detection', () {
    expect(VoiceSanitizer.detectScript('That sounds hard.'), SpokenScript.latin);
    expect(VoiceSanitizer.detectScript('ಇವತ್ತು ನಿಜವಾಗಿ ನಡೆದ ಘಟನೆ'),
        SpokenScript.kannada);
    expect(VoiceSanitizer.detectScript('यह सुनकर दुख हुआ'), SpokenScript.devanagari);
    expect(VoiceSanitizer.detectScript('bro ivattu office alli tension'),
        SpokenScript.latin, reason: 'Romanized Kanglish stays Latin');
    expect(VoiceSanitizer.ttsLanguageFor(SpokenScript.kannada), 'kn-IN');
    expect(VoiceSanitizer.ttsLanguageFor(SpokenScript.devanagari), 'hi-IN');
  });

  test('sentence splitting for streamed speech', () {
    final r = VoiceSanitizer.takeSentences('That sounds hard. What felt worst? Maybe');
    expect(r.sentences, <String>['That sounds hard.', 'What felt worst?']);
    expect(r.remainder.trim(), 'Maybe');
    final hi = VoiceSanitizer.takeSentences('यह कठिन है। आगे क्या');
    expect(hi.sentences, <String>['यह कठिन है।']);
  });
}
