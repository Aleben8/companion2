import 'package:companion2/widgets/offline_table.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('senza nomi apre la pagina nuda', () {
    expect(offlineTableUri([]).toString(), kOfflineTableUrl);
  });
  test('nomi del party nella query, virgole e accenti codificati', () {
    final u = offlineTableUri(['Anna', ' Bruno ', '', 'Lù,Co']);
    expect(u.toString(), '$kOfflineTableUrl?nomi=Anna,Bruno,L%C3%B9%2CCo');
  });
  test('sul web relativo alla app', () {
    final u = offlineTableUri(['A'], base: Uri.parse('https://x.io/companion2/#/home'));
    expect(u.toString(), 'https://x.io/companion2/tavolo/index.html?nomi=A');
  });
  test('al massimo 9 nomi', () {
    final u = offlineTableUri(List.generate(12, (i) => 'P$i'));
    expect(u.query.split(',').length, 9);
  });
}
