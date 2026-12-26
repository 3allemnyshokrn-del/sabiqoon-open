import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../providers/providers.dart';
import '../../core/theme/app_palette.dart';
import '../../widgets/mastery_row.dart';
import '../../core/services/services.dart';
import '../../core/models/models.dart';

import '../boards/part_details_screen.dart';

class MainScreen extends StatefulWidget {
  final void Function(Board board)? onBoardSelected;

  const MainScreen({super.key, this.onBoardSelected});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final ScrollController _scrollController = ScrollController();
  StreamSubscription? _relationshipSyncSub;
  final RelationshipService _relationshipService = RelationshipService();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final authProvider = context.read<app_auth.AuthProvider>();
      final uid = authProvider.user?.uid;
      if (uid != null && uid == FirebaseAuth.instance.currentUser?.uid) {
        context.read<EvaluationProvider>().ensureSyncReplay();
        context.read<NotificationProvider>().initialize(uid);
        if (authProvider.isAdmin) {
          context.read<BoardProvider>().initCatalogStatus();
        } else {
          context.read<BoardProvider>().initStudentProgress(uid);
          context.read<StudyPlanProvider>().loadStudyPlan(uid);
          context.read<CompetitionProvider>().init(uid);
          _initRelationshipSyncListener(uid);
        }
      }
    });
  }

  void _initRelationshipSyncListener(String studentUid) {
    _relationshipSyncSub?.cancel();
    _relationshipSyncSub = FirebaseFirestore.instance
        .collection('studentRequests')
        .where('studentUid', isEqualTo: studentUid)
        .where('type', isEqualTo: 'relationship')
        .where('status', isEqualTo: 'accepted')
        .snapshots()
        .listen((snapshot) async {
          for (var doc in snapshot.docs) {
            final data = doc.data();
            final assistantUid = (data['assistantUid'] as String?) ?? '';
            try {
              await _relationshipService.linkAssistantToStudent(
                studentUid: studentUid,
                assistantUid: assistantUid,
                requestId: doc.id,
              );
            } catch (e) {
              debugPrint('Error syncing accepted relationship request: $e');
            }
          }
        });
  }

  @override
  void dispose() {
    _focus.dispose();
    _scrollController.dispose();
    _relationshipSyncSub?.cancel();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _scrollController.animateTo(
          _scrollController.offset + 50,
          duration: const Duration(milliseconds: 100),
          curve: Curves.linear,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _scrollController.animateTo(
          _scrollController.offset - 50,
          duration: const Duration(milliseconds: 100),
          curve: Curves.linear,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.pageDown) {
        _scrollController.animateTo(
          _scrollController.offset + 300,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
        );
      } else if (event.logicalKey == LogicalKeyboardKey.pageUp) {
        _scrollController.animateTo(
          _scrollController.offset - 300,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<app_auth.AuthProvider>();
    final boards = context.watch<BoardProvider>();
    final settings = context.watch<AppConfigProvider>().settings;
    return Listener(
      onPointerDown: (_) => NotificationService().unlockAudioContext(),
      child: KeyboardListener(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: MasteryOverview(
          controller: _scrollController,
          parts: List.generate(30, (i) => boards.getPartStatus(i + 1)),
          loaded: boards.partStatuses.isNotEmpty,
          admin: auth.isAdmin,
          rushed: auth.user?.rushedSessionsCount ?? 0,
          threshold: settings.rushedSessionsWarningThreshold,
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem(this.color, this.label);
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, size: 9, color: color),
      const SizedBox(width: 5),
      Text(
        label,
        style: TextStyle(color: AppPalette.of(context).mutedText, fontSize: 12),
      ),
    ],
  );
}

class MasteryOverview extends StatelessWidget {
  const MasteryOverview({
    super.key,
    required this.controller,
    required this.parts,
    required this.loaded,
    required this.admin,
    required this.rushed,
    required this.threshold,
  });
  final ScrollController controller;
  final List<PartInfo> parts;
  final bool loaded, admin;
  final int rushed, threshold;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0, (n, p) => n + p.boardCount);
    final done = parts.fold(0, (n, p) => n + p.completedBoards);
    final summary = !admin && loaded && total > 0;
    return Builder(
        builder: (context) {
          final p = AppPalette.of(context);
          return Scaffold(
            appBar: AppBar(
              title: const Text('تفاصيل الإتقان'),
              backgroundColor: p.background,
              foregroundColor: p.text,
            ),
            body: ListView(
              controller: controller,
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (summary)
                  Card(
                    margin: const EdgeInsets.all(12),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'إتقانك العام',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                              Text(
                                '${(done * 100 / total).round()}٪',
                                style: TextStyle(color: p.accent, fontSize: 22),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          MasteryBar(
                            done / total,
                            pending:
                                parts.fold(0, (n, p) => n + p.inProgressBoards) /
                                total,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'أُنجز $done من $total صفحة',
                            style: TextStyle(color: p.mutedText),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 16,
                            children: [
                              _LegendItem(p.accent, 'متقن'),
                              _LegendItem(p.warning, 'قيد الإتقان'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!admin && rushed > threshold)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Text(
                            'جودة التسميع',
                            style: TextStyle(color: p.warning),
                          ),
                          const SizedBox(width: 10),
                          const Text('خذ وقتك في كل جلسة'),
                        ],
                      ),
                    ),
                  ),
                for (final part in parts)
                  MasteryRow(
                    part: part,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        settings: const RouteSettings(name: '/part_details'),
                        builder: (_) =>
                            PartDetailsScreen(partNumber: part.partId),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
    );
  }
}
