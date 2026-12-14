import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

class PickedLogoFile {
  final String name;
  final Uint8List bytes;
  final String base64;

  const PickedLogoFile({
    required this.name,
    required this.bytes,
    required this.base64,
  });
}

Future<PickedLogoFile?> pickLogoImage(BuildContext context) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    withData: true,
  );
  if (result == null || result.files.isEmpty) {
    return null;
  }
  final file = result.files.first;
  final bytes = file.bytes;
  if (bytes == null || bytes.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível ler o arquivo selecionado.'),
          backgroundColor: Colors.red,
        ),
      );
    }
    return null;
  }
  if (bytes.length > 1048576) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('A imagem deve ter no máximo 1 MB.'),
          backgroundColor: Colors.red,
        ),
      );
    }
    return null;
  }
  return PickedLogoFile(
    name: file.name,
    bytes: bytes,
    base64: base64Encode(bytes),
  );
}
