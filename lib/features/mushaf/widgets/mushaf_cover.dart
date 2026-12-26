import 'package:flutter/material.dart';

class MushafCover extends StatelessWidget {
  final Widget? bottomOverlay;

  const MushafCover({super.key, this.bottomOverlay});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0A0F11),
      child: Center(
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF1B5E20),
                Color(0xFF0D3B11),
                Color(0xFF1A4A1A),
              ],
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.amber.shade700, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.amber.shade900.withValues(alpha: 0.3),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: AspectRatio(
            aspectRatio: 604 / 844,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.menu_book, size: 80, color: Colors.amber.shade300),
                const SizedBox(height: 24),
                Text(
                  'القرآن الكريم',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: Colors.amber.shade200,
                    fontFamily: 'Amiri',
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
                  style: TextStyle(
                    fontSize: 20,
                    color: Colors.amber.shade100.withValues(alpha: 0.7),
                    fontFamily: 'Amiri',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
