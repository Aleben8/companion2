import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/party_service.dart';
import '../services/session.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';

/// Versione offline del tavolo: la pagina `web/tavolo/` (pubblicata con la app, ha un suo service worker).
const kOfflineTableUrl =
    'https://aleben8.github.io/companion2/tavolo/index.html'; // index.html: il server di sviluppo non apre le cartelle
const kOfflineTableHint =
    'Aprila una volta con la rete, poi funziona senza. Mettila nella schermata Home e aprila da lì prima di partire: deve dire Pronta.';

/// Indirizzo della pagina con i nomi dei giocatori, per esempio `tavolo/index.html?nomi=Anna,Bruno`.
Uri offlineTableUri(List<String> names, {Uri? base}) {
  final root = base != null ? base.resolve('tavolo/index.html') : Uri.parse(kOfflineTableUrl);
  final clean = names.map((n) => n.trim()).where((n) => n.isNotEmpty).take(9).toList();
  if (clean.isEmpty) return root;
  // un nome alla volta con encodeURIComponent, così una virgola nel nome non lo spezza
  return Uri.parse('$root?nomi=${clean.map(Uri.encodeComponent).join(',')}');
}

/// I nomi dei giocatori del party corrente (gli id dei documenti). Prima il proprio. Senza rete: solo il proprio.
Future<List<String>> partyNames(String me) async {
  try {
    final code = await PartyService.actualParty(me).timeout(const Duration(seconds: 4));
    if (code == null) return [me];
    final q = await PartyService.players(code).get().timeout(const Duration(seconds: 4));
    final others = q.docs.map((d) => d.id).where((id) => id != me).toList()..sort();
    return [me, ...others];
  } catch (e) {
    debugPrint('Nomi del party: $e');
    return [me];
  }
}

/// Bottone "Scarica la versione offline" con il testo sotto. I nomi del party si caricano prima del tocco:
/// sul web una finestra aperta dopo un `await` viene bloccata.
class OfflineTableButton extends StatefulWidget {
  const OfflineTableButton({super.key});
  @override
  State<OfflineTableButton> createState() => _OfflineTableButtonState();
}

class _OfflineTableButtonState extends State<OfflineTableButton> {
  List<String> _names = const [];

  @override
  void initState() {
    super.initState();
    final me = context.read<Session?>()?.userName; // null nei test senza Session
    if (me != null) {
      _names = [me];
      partyNames(me).then((n) {
        if (mounted) setState(() => _names = n);
      });
    }
  }

  Future<void> _open() async {
    final uri = offlineTableUri(_names, base: kIsWeb ? Uri.base : null);
    final ok = await launchUrl(uri, webOnlyWindowName: '_blank');
    if (!ok && mounted) snack(context, 'Non riesco ad aprire la pagina', error: true);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropButton(
            label: 'Scarica la versione offline', icon: Icons.download_for_offline, onTap: _open), // icona provvisoria
        const SizedBox(height: 6),
        Text(kOfflineTableHint, style: TextStyle(color: Pal.sub, fontSize: 12)),
      ]);
}
