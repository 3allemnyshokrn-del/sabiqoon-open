import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import '../../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import '../../../core/models/mistake.dart';
import '../../../providers/evaluation_provider.dart';

class InteractiveMistakeCanvas extends StatefulWidget {
  final List<Mistake> mistakes;
  final String? studentUid;
  final String? boardDocId;
  final bool sessionMode;

  const InteractiveMistakeCanvas({
    super.key,
    required this.mistakes,
    this.studentUid,
    this.boardDocId,
    this.sessionMode = false,
  });

  @override
  State<InteractiveMistakeCanvas> createState() => _InteractiveMistakeCanvasState();
}

class _InteractiveMistakeCanvasState extends State<InteractiveMistakeCanvas> {
  // We keep a local map of modified paths for smooth dragging
  final Map<String, List<List<Map<String, double>>>> _localPaths = {};

  @override
  void didUpdateWidget(InteractiveMistakeCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Cleanup local paths for mistakes that were deleted
    _localPaths.removeWhere((id, _) => !widget.mistakes.any((m) => m.id == id));
  }

  void _handleBackgroundTap(TapUpDetails details, BoxConstraints constraints) {
    if (!widget.sessionMode || widget.studentUid == null || widget.boardDocId == null) return;

    final xPercent = details.localPosition.dx / constraints.maxWidth;
    final yPercent = details.localPosition.dy / constraints.maxHeight;

    // Default mistake width is about 18% of screen width (approx 4-5 words)
    final double halfWidth = 0.09;
    
    final newPaths = [
      [
        {'x': (xPercent - halfWidth).clamp(0.0, 1.0), 'y': yPercent},
        {'x': (xPercent + halfWidth).clamp(0.0, 1.0), 'y': yPercent},
      ]
    ];

    final evalProv = context.read<EvaluationProvider>();
    evalProv.addMistake(newPaths, disableTimeMerge: true);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            // Background detector for creating new mistakes
            Positioned.fill(
              child: GestureDetector(
                onTapUp: (details) => _handleBackgroundTap(details, constraints),
                behavior: HitTestBehavior.translucent,
              ),
            ),
            
            // Existing mistakes
            ...widget.mistakes.expand((mistake) {
              final activePaths = _localPaths[mistake.id] ?? mistake.paths;
              
              // A mistake can have multiple paths (if they spanned multiple lines)
              return activePaths.asMap().entries.map((entry) {
                final int pathIndex = entry.key;
                final List<Map<String, double>> path = entry.value;
                if (path.isEmpty) return const SizedBox.shrink();

                double minX = double.infinity, maxX = double.negativeInfinity;
                double sumY = 0;
                for (var p in path) {
                  if ((p['x'] ?? 0.0) < minX) minX = p['x'] ?? 0.0;
                  if ((p['x'] ?? 0.0) > maxX) maxX = p['x'] ?? 0.0;
                  sumY += p['y'] ?? 0.0;
                }
                final avgY = sumY / path.length;

                // Fixed brush radius to match heatmap
                const double brushRadius = 12.0;
                final double rectHeight = brushRadius * 1.6; // Reduced height to avoid overlapping lines

                final double leftPixels = minX * constraints.maxWidth;
                final double rightPixels = maxX * constraints.maxWidth;
                final double widthPixels = rightPixels - leftPixels;
                final double topPixels = (avgY * constraints.maxHeight) - (rectHeight / 2);

                return Positioned(
                  left: leftPixels,
                  top: topPixels,
                  width: widthPixels,
                  height: rectHeight,
                  child: _SmartObjectWidget(
                    mistake: mistake,
                    pathIndex: pathIndex,
                    activePaths: activePaths,
                    studentUid: widget.studentUid,
                    boardDocId: widget.boardDocId,
                    sessionMode: widget.sessionMode,
                    constraints: constraints,
                    editable: context.read<EvaluationProvider>()
                        .newMistakeIdsThisSession.contains(mistake.id),
                    onPathsUpdatedLocal: (newPaths) {
                      setState(() {
                        _localPaths[mistake.id] = newPaths;
                      });
                    },
                    onPathsUpdatedRemote: (newPaths) {
                      _localPaths.remove(mistake.id);
                      context.read<EvaluationProvider>().updateMistakePaths(
                        studentUid: widget.studentUid!,
                        boardDocId: widget.boardDocId!,
                        mistakeId: mistake.id,
                        newPaths: newPaths,
                      );
                    },
                  ),
                );
              });
            }),
          ],
        );
      },
    );
  }
}

class _SmartObjectWidget extends StatelessWidget {
  final Mistake mistake;
  final int pathIndex;
  final List<List<Map<String, double>>> activePaths;
  final String? studentUid;
  final String? boardDocId;
  final bool sessionMode;
  final bool editable;
  final BoxConstraints constraints;
  final Function(List<List<Map<String, double>>>) onPathsUpdatedLocal;
  final Function(List<List<Map<String, double>>>) onPathsUpdatedRemote;

  const _SmartObjectWidget({
    required this.mistake,
    required this.pathIndex,
    required this.activePaths,
    required this.studentUid,
    required this.boardDocId,
    required this.sessionMode,
    required this.editable,
    required this.constraints,
    required this.onPathsUpdatedLocal,
    required this.onPathsUpdatedRemote,
  });

  void _upgradeSeverity(BuildContext context) {
    if (!sessionMode || studentUid == null || boardDocId == null) return;
    
    final evalProv = context.read<EvaluationProvider>();
    evalProv.addMistake(mistake.paths, tappedId: mistake.id);
  }

  void _deleteMistake(BuildContext context) {
    if (!sessionMode || studentUid == null || boardDocId == null) return;
    if (!editable) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => AppThemed(child: Builder(builder: (ctx) => Material(
          color: AppPalette.of(ctx).card,
          child: SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(Icons.delete, color: AppPalette.of(ctx).danger),
              title: const Text('حذف هذا التظليل'),
              onTap: () {
                Navigator.pop(ctx);
                context.read<EvaluationProvider>().removeMistake(
                  studentUid: studentUid!,
                  boardDocId: boardDocId!,
                  mistakeId: mistake.id,
                );
              },
            ),
          ],
        ),
      ),
        ))),
    );
  }

  void _updatePathHorizontally(double deltaX, bool isLeftEdge) {
    if (!editable) return;
    final List<List<Map<String, double>>> newPaths = List.from(activePaths.map((p) => List<Map<String, double>>.from(p.map((pt) => Map<String, double>.from(pt)))));
    
    final path = newPaths[pathIndex];
    double minX = double.infinity, maxX = double.negativeInfinity;
    for (var p in path) {
      if ((p['x'] ?? 0.0) < minX) minX = p['x'] ?? 0.0;
      if ((p['x'] ?? 0.0) > maxX) maxX = p['x'] ?? 0.0;
    }
    
    final double percentDelta = deltaX / constraints.maxWidth;
    if (isLeftEdge) {
      minX = (minX + percentDelta).clamp(0.0, maxX - 0.02);
    } else {
      maxX = (maxX + percentDelta).clamp(minX + 0.02, 1.0);
    }
    
    final avgY = path[0]['y'] ?? 0.0;
    newPaths[pathIndex] = [
      {'x': minX, 'y': avgY},
      {'x': maxX, 'y': avgY},
    ];
    
    onPathsUpdatedLocal(newPaths);
  }

  void _updatePathVerticallyAndMove(double deltaX, double deltaY) {
    final List<List<Map<String, double>>> newPaths = List.from(activePaths.map((p) => List<Map<String, double>>.from(p.map((pt) => Map<String, double>.from(pt)))));
    
    final path = newPaths[pathIndex];
    final double percentDeltaX = deltaX / constraints.maxWidth;
    final double percentDeltaY = deltaY / constraints.maxHeight;
    
    for (var p in path) {
      p['x'] = ((p['x'] ?? 0.0) + percentDeltaX).clamp(0.0, 1.0);
      p['y'] = ((p['y'] ?? 0.0) + percentDeltaY).clamp(0.0, 1.0);
    }
    
    onPathsUpdatedLocal(newPaths);
  }

  Color _getMistakeColor() {
    if (mistake.severity == 0) return Colors.yellow;
    if (mistake.severity == 1) return Colors.blue;
    if (mistake.severity == 2) return Colors.brown;
    return Colors.red;
  }

  @override
  Widget build(BuildContext context) {
    final mistakeColor = _getMistakeColor();
    
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Center area for tapping, long pressing, and moving
        Positioned.fill(
          child: GestureDetector(
            onTap: () => _upgradeSeverity(context),
            onLongPress: () => _deleteMistake(context),
            onPanUpdate: (details) {
              if (!editable) return;
              _updatePathVerticallyAndMove(details.delta.dx, details.delta.dy);
            },
            onPanEnd: (_) {
              if (!editable) return;
              onPathsUpdatedRemote(activePaths);
            },
            child: Container(
              decoration: BoxDecoration(
                color: mistakeColor.withValues(alpha: 0.35),
                border: Border.all(color: mistakeColor.withValues(alpha: 0.8), width: 1.5),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
        
        // Left Handle
        if (editable) Positioned(
          left: -10,
          top: 0,
          bottom: 0,
          width: 20,
          child: GestureDetector(
            onPanUpdate: (details) => _updatePathHorizontally(details.delta.dx, true),
            onPanEnd: (_) => onPathsUpdatedRemote(activePaths),
            child: const Center(
              child: CircleAvatar(
                radius: 4,
                backgroundColor: Colors.white,
              ),
            ),
          ),
        ),
        
        // Right Handle
        if (editable) Positioned(
          right: -10,
          top: 0,
          bottom: 0,
          width: 20,
          child: GestureDetector(
            onPanUpdate: (details) => _updatePathHorizontally(details.delta.dx, false),
            onPanEnd: (_) => onPathsUpdatedRemote(activePaths),
            child: const Center(
              child: CircleAvatar(
                radius: 4,
                backgroundColor: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
