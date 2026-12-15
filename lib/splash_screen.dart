
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SplashScreen extends StatefulWidget {
  final Widget proximaTela;

  const SplashScreen({
    super.key,
    required this.proximaTela,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Color corNude = Color(0xFFD8B7A6);

  late final AnimationController _controller;
  late final Animation<double> _opacidade;
  late final Animation<double> _escala;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    );

    _opacidade = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );

    _escala = Tween<double>(
      begin: 0.85,
      end: 1.0,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
      ),
    );

    _controller.forward();
    _abrirAplicativo();
  }

  Future<void> _abrirAplicativo() async {
    await Future.delayed(
      const Duration(milliseconds: 3800),
    );

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, animation, secondaryAnimation) =>
        widget.proximaTela,
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder:
            (_, animation, secondaryAnimation, child) =>
            FadeTransition(
              opacity: animation,
              child: child,
            ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: corNude,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: corNude,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: corNude,
        body: SafeArea(
          child: Center(
            child: FadeTransition(
              opacity: _opacidade,
              child: ScaleTransition(
                scale: _escala,
                child: Image.asset(
                  'assets/icone_kn.png',
                  width: 280,
                  height: 280,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
