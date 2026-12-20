import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/session.dart';
import 'common.dart';

/// Immagine personale del companion, caricata dal giocatore nelle impostazioni.
/// Sta in un documento a parte (`Users/{uid}/Pokemon/{id}/media/image`, campo `png` in base64) così chi
/// ascolta il Pokémon (PS, energie…) non riscarica l'immagine a ogni cambio. Niente Storage: serve il piano Blaze.
class CompanionImageService {
  static const int maxSide = 320; // lato massimo dopo il ridimensionamento

  static DocumentReference<Map<String, dynamic>> _ref(String uid, String pk) => FirebaseFirestore.instance
      .collection('Users')
      .doc(uid)
      .collection('Pokemon')
      .doc(pk)
      .collection('media')
      .doc('image');

  static Stream<Uint8List?> watch(String uid, String pk) => _ref(uid, pk).snapshots().map((s) {
        final b64 = s.data()?['png'];
        if (b64 is! String || b64.isEmpty) return null;
        try {
          return base64Decode(b64);
        } catch (_) {
          return null;
        }
      });

  /// Fa scegliere un'immagine, la riduce (lato massimo [maxSide], PNG: la trasparenza resta) e la salva.
  /// `false` se il giocatore ha annullato.
  static Future<bool> pickAndSave(String uid, String pk) async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return false;
    final bytes = await file.readAsBytes();
    var png = await _shrink(bytes, maxSide);
    // un documento Firestore sta sotto 1 MB: se serve si riduce ancora
    if (png.length > 700 * 1024) png = await _shrink(bytes, 200);
    if (png.length > 700 * 1024) throw 'Immagine troppo pesante anche ridotta: provane un\'altra';
    await _ref(uid, pk).set({'png': base64Encode(png), 'updatedAt': FieldValue.serverTimestamp()});
    return true;
  }

  static Future<void> remove(String uid, String pk) => _ref(uid, pk).delete();

  static Future<Uint8List> _shrink(Uint8List bytes, int side) async {
    final probe = await ui.instantiateImageCodec(bytes);
    final full = (await probe.getNextFrame()).image;
    final w = full.width, h = full.height;
    full.dispose();
    final k = math.min(1.0, side / math.max(w, h));
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: math.max(1, (w * k).round()),
      targetHeight: math.max(1, (h * k).round()),
    );
    final img = (await codec.getNextFrame()).image;
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (data == null) throw 'Immagine non leggibile';
    return data.buffer.asUint8List();
  }
}

/// Il tuo companion: l'immagine che hai caricato, altrimenti quella del Pokémon ([PokemonImage]).
class CompanionImage extends StatefulWidget {
  final String name;
  final double size;
  const CompanionImage(this.name, {super.key, this.size = 200});
  @override
  State<CompanionImage> createState() => _CompanionImageState();
}

class _CompanionImageState extends State<CompanionImage> {
  Stream<Uint8List?>? _img;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    if (s.userName != null && s.pokemonId != null) _img = CompanionImageService.watch(s.userName!, s.pokemonId!);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Uint8List?>(
        stream: _img,
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null) return PokemonImage(widget.name, size: widget.size);
          return Image.memory(
            bytes,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.contain,
            gaplessPlayback: true, // niente lampo quando la barra si ridimensiona
            errorBuilder: (_, __, ___) => PokemonImage(widget.name, size: widget.size),
          );
        },
      );
}
