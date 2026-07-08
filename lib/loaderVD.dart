import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Экран-лоадер: на фоне картинка, поверх — лого/надпись,
/// которая "прилетает" издалека, вращаясь, и плавно
/// останавливается по центру экрана.
///
/// Использование:
/// ```dart
/// const LoaderScreen(
///   backgroundAsset: 'assets/images/background.jpg',
///   logoAsset: 'assets/images/logo.png',
/// )
/// ```
class LoaderScreen extends StatefulWidget {
  const LoaderScreen({
    super.key,
    required this.backgroundAsset,
    required this.logoAsset,
    this.duration = const Duration(milliseconds: 2200),
    this.logoWidthFraction = 0.6,
  });

  /// Путь к фоновой картинке (assets или network).
  final String backgroundAsset;

  /// Путь к картинке лого/надписи, которая прилетает в центр.
  final String logoAsset;

  /// Длительность полёта лого к центру экрана.
  final Duration duration;

  /// Ширина лого относительно ширины экрана.
  final double logoWidthFraction;

  @override
  State<LoaderScreen> createState() => _LoaderScreenState();
}

class _LoaderScreenState extends State<LoaderScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  late final Animation<double> _scale;
  late final Animation<double> _rotation;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );

    // Масштаб: от почти невидимой точки "вдали" до нормального размера.
    // easeOutBack даёт лёгкий "нахлёст"/пружинку в конце полёта.
    _scale = Tween<double>(begin: 0.05, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve:  Curves.easeOutBack,
      ),
    );

    // Вращение: несколько полных оборотов, гасится к 0 к моменту остановки.
    _rotation = Tween<double>(begin: 6 * math.pi, end: 0).animate(
      CurvedAnimation(
        parent: _controller,
        curve:  Curves.easeOutCubic,
      ),
    );

    // Проявление лого в первые 25% анимации, чтобы не было резкого "скачка".
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.25, curve: Curves.easeIn),
      ),
    );

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Фон
          Image.asset(
            widget.backgroundAsset,
            fit: BoxFit.cover,
          ),

          // Лёгкое затемнение для читаемости лого
          Container(color: Colors.black.withOpacity(0.15)),

          // Лого, которое прилетает вращаясь и останавливается в центре
          Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Opacity(
                  opacity: _opacity.value,
                  child: Transform.rotate(
                    angle: _rotation.value,
                    child: Transform.scale(
                      scale: _scale.value,
                      child: child,
                    ),
                  ),
                );
              },
              child: Image.asset(
                widget.logoAsset,
                width: screenWidth * widget.logoWidthFraction,
              ),
            ),
          ),

          // Индикатор загрузки внизу экрана (опционально)
          Positioned(
            left: 0,
            right: 0,
            bottom: 48,
            child: Center(
              child: SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    Colors.white.withOpacity(0.85),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
