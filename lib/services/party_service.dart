import 'package:cloud_firestore/cloud_firestore.dart';

import 'shared_stream.dart';

/// Struttura Firestore:
///   Party/{codice}                      -> { cluePhase, gameStarted, ... }
///   Party/{codice}/players/{userId}     -> { userId, joinedAt, isMaster, symbol, cluesReady }
///   Users/{userId}                      -> { actualParty, parties[] }
class PartyService {
  static final _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> party(String code) =>
      _db.collection('Party').doc(code);
  static CollectionReference<Map<String, dynamic>> players(String code) =>
      party(code).collection('players');

  // Stream condivisi (vedi shared_stream.dart): usali nei build al posto di `.snapshots()`.
  static Stream<Map<String, dynamic>?> watchParty(String code) =>
      shared('party:$code', () => party(code).snapshots().map((s) => s.data()));
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchPlayers(String code) =>
      shared('players:$code', () => players(code).snapshots());
  static Stream<DocumentSnapshot<Map<String, dynamic>>> watchPlayer(String code, String uid) =>
      shared('player:$code/$uid', () => players(code).doc(uid).snapshots());

  static Future<String?> actualParty(String uid) async {
    final d = await _db.collection('Users').doc(uid).get();
    final v = d.data()?['actualParty'];
    return v is String && v.isNotEmpty ? v : null;
  }

  static Future<List<String>> myParties(String uid) async {
    final d = await _db.collection('Users').doc(uid).get();
    final v = d.data()?['parties'];
    return v is List ? v.map((e) => e.toString()).toList() : <String>[];
  }

  /// Entra in un party: crea il giocatore (se non c'è) e imposta il party corrente. Il party nasce con il primo
  /// che entra con un codice nuovo: chi lo crea ne diventa il Master (`isMaster: true`).
  /// Restituisce true se il party è nuovo (e quindi [uid] ne è il Master).
  static Future<bool> join(String uid, String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return false;
    var created = false;
    final me = players(code).doc(uid);
    if (!(await me.get()).exists) {
      final isNew = (await players(code).limit(1).get()).docs.isEmpty;
      await me.set({'userId': uid, 'joinedAt': FieldValue.serverTimestamp(), if (isNew) 'isMaster': true});
      if (isNew) {
        await party(code).set({'createdBy': uid, 'createdAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
        created = true;
      }
    }
    await _db.collection('Users').doc(uid).set({
      'actualParty': code,
      'parties': FieldValue.arrayUnion([code]),
    }, SetOptions(merge: true));
    return created;
  }

  static Future<void> switchParty(String uid, String code) =>
      _db.collection('Users').doc(uid).set({'actualParty': code}, SetOptions(merge: true));

  /// Il Master sceglie la modalità del party: 'tavolo' o 'live'. Si può cambiare anche a partita in corso.
  static Future<void> setMode(String code, String mode) =>
      party(code).set({'mode': mode}, SetOptions(merge: true));

  static Future<bool> isMaster(String code, String uid) async {
    final d = await players(code).doc(uid).get();
    return d.data()?['isMaster'] == true;
  }
}
