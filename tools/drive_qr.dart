// Render offline from stdin. No credentials in arguments, files or a web service.
import 'dart:convert';
import 'dart:io';
import 'package:qr/qr.dart';

Future<void> main() async {
  final data = await stdin.transform(utf8.decoder).join();
  final image = QrImage(
    QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  final edge = image.moduleCount + 8;
  final path = StringBuffer();
  for (var row = 0; row < image.moduleCount; row++) {
    for (var column = 0; column < image.moduleCount; column++) {
      if (image.isDark(row, column)) {
        path.write('M${column + 4} ${row + 4}h1v1h-1z');
      }
    }
  }
  stdout.write(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $edge $edge" shape-rendering="crispEdges"><rect width="100%" height="100%" fill="white"/><path d="$path"/></svg>',
  );
}
