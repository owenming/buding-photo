import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'journal.dart';
import 'records.dart';
import 'paper.dart';

const styles = ['布丁手账', '奶油时光', '星空夜晚', '樱花季节', '生日限定'];
int currentStyle(Journal j) {
  final b = j.birthday;
  return b != null &&
          j.option('birthdayTheme', 1) == 1 &&
          countdown(b, DateTime.now()) == 0
      ? 4
      : j.option('theme');
}

ThemeData journalTheme(int i) {
  final page = [
    cream,
    const Color(0xffffefcd),
    const Color(0xff18263e),
    const Color(0xffffe9ef),
    const Color(0xfffff1d2),
  ][i];
  final accent = [
    leaf,
    const Color(0xff915432),
    const Color(0xffb0d3ff),
    const Color(0xff993960),
    const Color(0xffab3f29),
  ][i];
  final text = i == 2
      ? const Color(0xfffff1d5)
      : [
          ink,
          const Color(0xff633d28),
          ink,
          const Color(0xff662941),
          const Color(0xff743423),
        ][i];
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    primary: accent,
    surface: page,
    onSurface: text,
    brightness: i == 2 ? Brightness.dark : Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Journal',
    scaffoldBackgroundColor: page,
    colorScheme: scheme,
    iconTheme: IconThemeData(color: text),
  );
}

Future<bool> verify() async {
  try {
    return await LocalAuthentication().authenticate(
      localizedReason: '验证身份以访问布丁手账',
      persistAcrossBackgrounding: true,
    );
  } catch (_) {
    return false;
  }
}

class Gate extends StatefulWidget {
  const Gate(this.j, this.child, {super.key});
  final Journal j;
  final Widget child;
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  bool get enabled => widget.j.option('lock') == 1;
  late bool locked = enabled;
  bool checking = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    locked = enabled;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      native.invokeMethod('privacy', enabled).catchError((_) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (enabled && state != AppLifecycleState.resumed && !checking) {
      setState(() => locked = true);
    }
    if (state == AppLifecycleState.resumed) {
      final j = widget.j;
      j.changed();
      j.queueWidget();
    }
  }

  Future<void> unlock() async {
    if (checking) return;
    checking = true;
    final ok = await verify();
    if (mounted) {
      setState(() {
        locked = !ok;
        checking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hidden = locked && enabled;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: hidden,
          child: Offstage(offstage: hidden, child: widget.child),
        ),
        if (hidden)
          Material(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  pudding(96),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: unlock,
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('验证身份，打开手账'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class Mascot extends StatefulWidget {
  const Mascot({super.key});
  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );
  Timer? timer;
  bool happy = false;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent == true &&
          !MediaQuery.disableAnimationsOf(context)) {
        happy = false;
        motion.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () {
      happy = true;
      motion.forward(from: 0);
    },
    child: AnimatedBuilder(
      animation: motion,
      child: pudding(70),
      builder: (context, child) {
        final t = motion.value;
        final pulse = math.sin(t * math.pi);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Transform.translate(
              offset: Offset(0, -(happy ? 13 : 3) * pulse),
              child: Transform.rotate(
                angle: .16 * math.sin(t * math.pi * 2),
                child: Transform.scale(
                  scaleY: 1 - .09 * pulse,
                  child: Stack(
                    children: [
                      child!,
                      if (t > .32 && t < .56)
                        for (final x in [26.5, 45.5])
                          Positioned(
                            left: x - 5,
                            top: 25,
                            child: Container(
                              width: 10,
                              height: 6,
                              decoration: BoxDecoration(
                                color: const Color(0xffffdd58),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              alignment: Alignment.center,
                              child: Container(
                                width: 7,
                                height: 2,
                                decoration: BoxDecoration(
                                  color: const Color(0xff5c2f12),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
            if (happy)
              Positioned(
                top: -15 * t,
                left: 0,
                child: Opacity(
                  opacity: pulse.abs(),
                  child: const Icon(Icons.favorite, color: cherry, size: 17),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class Confetti extends StatelessWidget {
  const Confetti(this.style, {super.key});
  final int style;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(seconds: 5),
      builder: (context, v, _) => LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            for (var i = 0; i < 15; i++)
              Positioned(
                left:
                    ((i * 83) % 101) / 101 * c.maxWidth +
                    math.sin(i + v * 7) * 8,
                top: (((i * 31) % 100) / 100 + v * .55) % 1 * c.maxHeight,
                child: Transform.rotate(
                  angle: i + v * 3,
                  child: Icon(
                    style == 2
                        ? Icons.star
                        : style == 3
                        ? Icons.spa_rounded
                        : Icons.celebration_rounded,
                    size: 12.0 + i % 5,
                    color: style == 2
                        ? Colors.white38
                        : style == 3
                        ? Colors.pink.shade100
                        : Colors.orange.shade200,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
