import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/competitions/competitions_screen.dart';

class CompetitionsFloatingButton extends StatefulWidget {
  const CompetitionsFloatingButton({super.key});

  @override
  State<CompetitionsFloatingButton> createState() => _CompetitionsFloatingButtonState();
}

class _CompetitionsFloatingButtonState extends State<CompetitionsFloatingButton>
    with SingleTickerProviderStateMixin {
  Offset? _position;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    
    _pulseAnimation = Tween<double>(begin: 0.92, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _loadPosition();
  }

  Future<void> _loadPosition() async {
    final prefs = await SharedPreferences.getInstance();
    final px = prefs.getDouble('comps_pos_x');
    final py = prefs.getDouble('comps_pos_y');

    if (mounted && px != null && py != null) {
      setState(() {
        _position = Offset(px, py);
      });
    }
  }

  void _updatePosition(DragUpdateDetails details) {
    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size;
    final padding = mediaQuery.padding;

    const margin = 16.0;
    const buttonSize = 50.0;

    final defaultDx = screenSize.width - buttonSize - margin;
    final defaultDy = screenSize.height - padding.bottom - buttonSize - 80.0;

    setState(() {
      _position = Offset(
        (_position?.dx ?? defaultDx) + details.delta.dx,
        (_position?.dy ?? defaultDy) + details.delta.dy,
      );
    });
  }

  void _onDragEnd(DragEndDetails details) async {
    
    if (_position != null && mounted) {
      final mediaQuery = MediaQuery.of(context);
      final screenSize = mediaQuery.size;
      final padding = mediaQuery.padding;
      
      const margin = 16.0;
      const buttonSize = 50.0;
      
      final minDx = margin;
      final maxDx = screenSize.width - buttonSize - margin;
      final minDy = padding.top + margin;
      final maxDy = screenSize.height - padding.bottom - buttonSize - margin;
      
      final safeDx = _position!.dx.clamp(minDx, maxDx);
      final safeDy = _position!.dy.clamp(minDy, maxDy);
      
      _position = Offset(safeDx, safeDy);
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('comps_pos_x', safeDx);
      await prefs.setDouble('comps_pos_y', safeDy);
    }
  }

  void _onTap() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CompetitionsScreen()),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size;
    final padding = mediaQuery.padding;

    const margin = 16.0;
    const buttonSize = 50.0;

    final minDx = margin;
    final maxDx = screenSize.width - buttonSize - margin;
    final minDy = padding.top + margin;
    final maxDy = screenSize.height - padding.bottom - buttonSize - margin;

    final dx = _position?.dx ?? maxDx; // Default to right side
    final dy = _position?.dy ?? (screenSize.height - padding.bottom - buttonSize - 80.0);

    final safeDx = dx.clamp(minDx, maxDx);
    final safeDy = dy.clamp(minDy, maxDy);

    return Positioned(
      left: safeDx,
      top: safeDy,
      child: GestureDetector(
        onPanUpdate: _updatePosition,
        onPanEnd: _onDragEnd,
        onTap: _onTap,
        child: AnimatedBuilder(
          animation: _pulseAnimation,
          builder: (context, child) {
            return Container(
              width: buttonSize,
              height: buttonSize,
              color: Colors.transparent,
              child: Transform.scale(
                scale: _pulseAnimation.value,
                child: child,
              ),
            );
          },
          child: Center(
            child: Image.asset(
              'assets/images/badges/floating_gold.png',
              width: 55,
              height: 55,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}
