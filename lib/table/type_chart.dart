/// Tabella dei tipi (debolezze e resistenze del DIFENSORE).
/// Serve a riempire la collezione `Tipi` in un Firestore nuovo e come riserva.
const Map<String, List<String>> kTypeWeak = {
  'Normale': ['Lotta'],
  'Fuoco': ['Acqua', 'Terra', 'Roccia'],
  'Acqua': ['Elettro', 'Erba'],
  'Elettro': ['Terra'],
  'Erba': ['Fuoco', 'Ghiaccio', 'Veleno', 'Volante', 'Coleottero'],
  'Ghiaccio': ['Fuoco', 'Lotta', 'Roccia', 'Acciaio'],
  'Lotta': ['Volante', 'Psico', 'Folletto'],
  'Veleno': ['Terra', 'Psico'],
  'Terra': ['Acqua', 'Erba', 'Ghiaccio'],
  'Volante': ['Elettro', 'Ghiaccio', 'Roccia'],
  'Psico': ['Coleottero', 'Spettro', 'Buio'],
  'Coleottero': ['Fuoco', 'Volante', 'Roccia'],
  'Roccia': ['Acqua', 'Erba', 'Lotta', 'Terra', 'Acciaio'],
  'Spettro': ['Spettro', 'Buio'],
  'Drago': ['Ghiaccio', 'Drago', 'Folletto'],
  'Buio': ['Lotta', 'Coleottero', 'Folletto'],
  'Acciaio': ['Fuoco', 'Lotta', 'Terra'],
  'Folletto': ['Veleno', 'Acciaio'],
};

const Map<String, List<String>> kTypeResist = {
  'Normale': [],
  'Fuoco': ['Fuoco', 'Erba', 'Ghiaccio', 'Coleottero', 'Acciaio', 'Folletto'],
  'Acqua': ['Fuoco', 'Acqua', 'Ghiaccio', 'Acciaio'],
  'Elettro': ['Elettro', 'Volante', 'Acciaio'],
  'Erba': ['Acqua', 'Elettro', 'Erba', 'Terra'],
  'Ghiaccio': ['Ghiaccio'],
  'Lotta': ['Coleottero', 'Roccia', 'Buio'],
  'Veleno': ['Erba', 'Lotta', 'Veleno', 'Coleottero', 'Folletto'],
  'Terra': ['Veleno', 'Roccia'],
  'Volante': ['Erba', 'Lotta', 'Coleottero'],
  'Psico': ['Lotta', 'Psico'],
  'Coleottero': ['Erba', 'Lotta', 'Terra'],
  'Roccia': ['Normale', 'Fuoco', 'Veleno', 'Volante'],
  'Spettro': ['Veleno', 'Coleottero'],
  'Drago': ['Fuoco', 'Acqua', 'Elettro', 'Erba'],
  'Buio': ['Spettro', 'Buio'],
  'Acciaio': ['Normale', 'Erba', 'Ghiaccio', 'Volante', 'Psico', 'Coleottero', 'Roccia', 'Drago', 'Acciaio', 'Folletto'],
  'Folletto': ['Lotta', 'Coleottero', 'Buio'],
};

// ---- Tipo della mossa (modificale qui) -------------------------------------------
const int kSameTypeMoveBonus = 1; // mossa del tipo del tuo Pokémon: +1 al danno
const int kOtherTypeMoveMalus = 1; // mossa di un altro tipo: −1 al danno (minimo 1)
const int kWeakTypeMoveMalus = 2; // mossa di un tipo a cui il tuo Pokémon è debole: −2 al danno (minimo 1)

/// Bonus (+) o malus (−) al danno (senza tipo della mossa o del Pokémon: 0) di una mossa di tipo [moveType] usata da un Pokémon di tipo [pokemonType] con le
/// debolezze [weak]. Vale anche per le mosse create con la Pergamena.
int moveTypeModifier(String? pokemonType, List<String> weak, String? moveType, {String? second}) {
  final m = (moveType ?? '').trim().toLowerCase();
  if (m.isEmpty || (pokemonType ?? '').trim().isEmpty) return 0;
  if ((pokemonType ?? '').trim().toLowerCase() == m || (second ?? '').trim().toLowerCase() == m) return kSameTypeMoveBonus;
  if (weak.any((w) => w.trim().toLowerCase() == m)) return -kWeakTypeMoveMalus;
  return -kOtherTypeMoveMalus;
}

/// Debolezze e resistenze di un Pokémon con uno o due tipi: una debolezza di un tipo e una resistenza dell'altro allo
/// stesso elemento si annullano.
({List<String> weak, List<String> resist}) weakResistOf(List<String> types) {
  final w = <String>{for (final t in types) ...?kTypeWeak[t]};
  final r = <String>{for (final t in types) ...?kTypeResist[t]};
  final both = w.intersection(r);
  return (weak: [...w.difference(both)]..sort(), resist: [...r.difference(both)]..sort());
}
