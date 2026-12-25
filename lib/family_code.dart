import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr/qr.dart';

class FamilyScanner extends StatefulWidget {
  const FamilyScanner(this.inviting, {super.key});
  final bool inviting;

  @override
  State<FamilyScanner> createState() => _FamilyScannerState();
}

class _FamilyScannerState extends State<FamilyScanner> {
  bool done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.inviting ? '扫描家人的加入码' : '扫描家庭邀请码')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: MobileScanner(
              errorBuilder: (_, _) =>
                  const Center(child: Text('请在系统设置里允许使用相机')),
              onDetect: (capture) {
                final raw = capture.barcodes.firstOrNull?.rawValue;
                if (mounted && !done && raw != null) {
                  done = true;
                  Navigator.pop(context, raw);
                }
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              widget.inviting
                  ? '请家人在「家庭相册」里点「加入家庭」，出示加入码。'
                  : '请扫对方手机上的家庭邀请码，个人网盘授权码不能用来加入家庭。',
            ),
          ),
        ],
      ),
    ),
  );
}

class FamilyCode extends StatelessWidget {
  const FamilyCode(this.payload, {super.key});
  final String payload;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: AspectRatio(
        aspectRatio: 1,
        child: CustomPaint(painter: _CodePainter(payload)),
      ),
    ),
  );
}

class _CodePainter extends CustomPainter {
  _CodePainter(this.data)
    : qr = QrImage(
        QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
      );
  final String data;
  final QrImage qr;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    canvas.drawRect(Offset.zero & size, paint..color = Colors.white);
    paint.color = Colors.black;
    final unit = size.shortestSide / (qr.moduleCount + 8);
    for (var row = 0; row < qr.moduleCount; row++) {
      for (var col = 0; col < qr.moduleCount; col++) {
        if (qr.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH((col + 4) * unit, (row + 4) * unit, unit, unit),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_CodePainter oldDelegate) => data != oldDelegate.data;
}
