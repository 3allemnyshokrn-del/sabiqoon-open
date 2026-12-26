import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../core/models/competition.dart';
import '../../providers/competition_provider.dart';
import '../social/social_screen.dart';
import '../../widgets/pulsing_wrapper.dart';
import '../../core/ui/app_notice.dart';

String _profileLabel(Map<String, dynamic> profile, String fallback) {
  final name = (profile['fullName'] as String?)?.trim() ?? '';
  final username = (profile['username'] as String?)?.trim() ?? '';
  if (username.isEmpty) return name.isEmpty ? fallback : name;
  return name.isEmpty ? '@$username' : '$name (@$username)';
}

class _RoutingNotice extends StatelessWidget {
  const _RoutingNotice({
    required this.message,
    required this.onAddAssistant,
    required this.switchLabel,
    required this.onSwitch,
  });

  final String message;
  final VoidCallback onAddAssistant;
  final String switchLabel;
  final VoidCallback? onSwitch;

  @override
  Widget build(BuildContext context) {
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
    );
    const textStyle = TextStyle(fontFamily: 'Cairo', fontSize: 12);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppPalette.of(context).warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppPalette.of(context).warning.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: AppPalette.of(context).warning, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: textStyle.copyWith(
                    color: AppPalette.of(context).warning,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (onSwitch != null) ...[
            ElevatedButton.icon(
              onPressed: onSwitch,
              icon: const Icon(Icons.swap_horiz, size: 16),
              label: Text(switchLabel),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppPalette.of(context).accent,
                foregroundColor: AppPalette.of(context).onAccent,
                minimumSize: const Size(0, 44),
                shape: shape,
                textStyle: textStyle,
              ),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: onAddAssistant,
            icon: const Icon(Icons.person, size: 16),
            label: const Text('أضف مساعدًا من مجتمعي'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppPalette.of(context).accent,
              side: BorderSide(color: AppPalette.of(context).accent),
              minimumSize: const Size(0, 44),
              shape: shape,
              textStyle: textStyle,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showHifzRequestDialog({
  required BuildContext context,
  required Competition competition,
  required String studentId,
  required int suggestedStartPage,
  List<int> missingPages = const [],
  FirebaseFirestore? firestore,
  bool Function()? stillWanted,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  // Load assistant IDs and their user profiles fresh from Firestore
  final currentUserId = studentId;
  List<String> assistantIds = [];
  List<Map<String, dynamic>> assistantProfiles = [];
  if (currentUserId.isNotEmpty) {
    try {
      final userDoc = await db
          .collection('users')
          .doc(currentUserId)
          .get();
      assistantIds = List<String>.from(userDoc.data()?['assistants'] ?? []);
      final cleanIds = assistantIds
          .map((id) => id.trim())
          .where((id) => id.isNotEmpty)
          .toList();
      if (cleanIds.isNotEmpty) {
        for (var i = 0; i < cleanIds.length; i += 10) {
          final chunk = cleanIds.skip(i).take(10).toList();
          final querySnapshot = await db
              .collection('publicProfiles')
              .where(FieldPath.documentId, whereIn: chunk)
              .limit(10)
              .get();
          for (final doc in querySnapshot.docs) {
            assistantProfiles.add({
              ...doc.data(),
              'uid': doc.id,
            });
          }
        }
      }
    } catch (_) {
      assistantIds = [];
      assistantProfiles = [];
    }
  }
  final bool hasAssistants = assistantIds.isNotEmpty;

  // Determine peer count: participants excluding self
  final otherPeers = competition.participants
      .where((id) => id != studentId)
      .toList();
  List<Map<String, dynamic>> peerProfiles = [];
  if (otherPeers.isNotEmpty) {
    try {
      for (var i = 0; i < otherPeers.length; i += 10) {
        final chunk = otherPeers.skip(i).take(10).toList();
        final querySnapshot = await db
            .collection('publicProfiles')
            .where(FieldPath.documentId, whereIn: chunk)
            .limit(10)
            .get();
        for (final doc in querySnapshot.docs) {
          peerProfiles.add({
            ...doc.data(),
            'uid': doc.id,
          });
        }
      }
    } catch (_) {
      peerProfiles = [];
    }
  }
  final bool hasPeers = otherPeers.isNotEmpty;

  int selectedStartPage = suggestedStartPage;
  int selectedEndPage = (suggestedStartPage + 4 > competition.endPage)
      ? competition.endPage
      : suggestedStartPage + 4;
  String verificationRoute = competition.defaultVerificationRoute ?? '';
  String? selectedAssistantUid;
  String? selectedPeerUid;
  bool isSubmitting = false;

  if (!context.mounted) return;
  // The caller may have moved on while the profiles were loading.
  if (stillWanted != null && !stillWanted()) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return AppThemed(child: StatefulBuilder(
        builder: (context, setDialogState) {
          final palette = AppPalette.of(context);
          final bool isNewRoute = competition.defaultVerificationRoute != null;
          final bool routeIsAssistants = verificationRoute == 'assistants';
          final bool routeIsPeers = verificationRoute == 'peers';
          final bool showNoAssistantWarning =
              routeIsAssistants && !hasAssistants;
          final bool showNoPeerWarning = routeIsPeers && !hasPeers;

          final bool canSubmit =
              !isNewRoute ||
              (routeIsAssistants && hasAssistants) ||
              (routeIsPeers && hasPeers);

          void openAssistantDirectory() {
            Navigator.pop(dialogContext);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const SocialScreen(initialTabIndex: 1),
              ),
            );
          }

          return PopScope(
            canPop: !isSubmitting,
            child: AlertDialog(
            backgroundColor: palette.card,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
            title: Text(
              'طلب تسميع',
              style: TextStyle(
                color: palette.text,
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (missingPages.isNotEmpty) ...[
                    Text(
                      'إعادة تسميع:',
                      style: TextStyle(
                        color: palette.warning,
                        fontSize: 13,
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      missingPages.join('، '),
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 13,
                        fontFamily: 'Cairo',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'حدد نطاق المقرر الجديد لليوم:',
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 13,
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('startPage_$selectedStartPage'),
                          initialValue: selectedStartPage,
                          dropdownColor: palette.card,
                          style: TextStyle(color: palette.text),
                          decoration: InputDecoration(
                            labelText: 'من صفحة',
                            labelStyle: TextStyle(
                              color: palette.accent,
                              fontSize: 12,
                            ),
                          ),
                          items:
                              List.generate(
                                    competition.endPage -
                                        competition.startPage +
                                        1,
                                    (index) => competition.startPage + index,
                                  )
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text('$p'),
                                    ),
                                  )
                                  .toList(),
                          onChanged: isSubmitting
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setDialogState(() {
                                      selectedStartPage = val;
                                      if (selectedEndPage < selectedStartPage) {
                                        selectedEndPage = selectedStartPage;
                                      }
                                    });
                                  }
                                },
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('endPage_$selectedEndPage'),
                          initialValue: selectedEndPage,
                          dropdownColor: palette.card,
                          style: TextStyle(color: palette.text),
                          decoration: InputDecoration(
                            labelText: 'إلى صفحة',
                            labelStyle: TextStyle(
                              color: palette.accent,
                              fontSize: 12,
                            ),
                          ),
                          items:
                              List.generate(
                                    competition.endPage - selectedStartPage + 1,
                                    (index) => selectedStartPage + index,
                                  )
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text('$p'),
                                    ),
                                  )
                                  .toList(),
                          onChanged: isSubmitting
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setDialogState(() => selectedEndPage = val);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Route selector (new-route competitions only)
                  if (isNewRoute) ...[
                    Text(
                      'طريقة التقديم:',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                        fontFamily: 'Cairo',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: isSubmitting
                                ? null
                                : () {
                                    setDialogState(() {
                                      verificationRoute = 'assistants';
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 8,
                              ),
                              decoration: BoxDecoration(
                                color: verificationRoute == 'assistants'
                                    ? palette.accent.withValues(alpha: 0.12)
                                    : palette.track,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: verificationRoute == 'assistants'
                                      ? palette.accent
                                      : palette.border,
                                  width: verificationRoute == 'assistants'
                                      ? 2
                                      : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.people,
                                    color: palette.accent,
                                    size: 20,
                                  ),
                                  SizedBox(height: 4),
                                  Text(
                                    'مساعدون شخصيون',
                                    style: TextStyle(
                                      color: palette.text,
                                      fontSize: 11,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: GestureDetector(
                            onTap: isSubmitting
                                ? null
                                : () {
                                    setDialogState(() {
                                      verificationRoute = 'peers';
                                    });
                                  },
                            child: PulsingWrapper(
                              isPulsing: showNoAssistantWarning,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: verificationRoute == 'peers'
                                      ? palette.accent.withValues(alpha: 0.12)
                                      : palette.track,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: verificationRoute == 'peers'
                                        ? palette.accent
                                        : showNoAssistantWarning
                                        ? palette.warning
                                        : palette.border,
                                    width: verificationRoute == 'peers'
                                        ? 2
                                        : showNoAssistantWarning
                                        ? 2
                                        : 1,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.emoji_events,
                                      color: palette.accent,
                                      size: 20,
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'متنافسون',
                                      style: TextStyle(
                                        color: palette.text,
                                        fontSize: 11,
                                        fontFamily: 'Cairo',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Selector for broadcast vs specific assistant
                    if (routeIsAssistants && hasAssistants) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        key: const ValueKey('hifz-assistant-target'),
                        initialValue: selectedAssistantUid,
                        dropdownColor: palette.card,
                        isExpanded: true,
                        style: TextStyle(
                          color: palette.text,
                          fontFamily: 'Cairo',
                          fontSize: 12,
                        ),
                        decoration: InputDecoration(
                          labelText: 'توجيه الطلب للمساعدين',
                          labelStyle: TextStyle(
                            color: palette.accent,
                            fontSize: 12,
                            fontFamily: 'Cairo',
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: palette.accent),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: palette.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: palette.accent),
                          ),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Row(
                              children: [
                                Icon(Icons.campaign, color: palette.yellow, size: 18),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    '📢 عام لكل المساعدين',
                                    style: TextStyle(
                                      color: palette.text,
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...assistantProfiles.map((profile) {
                            final isOnline = profile['isOnline'] == true || profile['status'] == 'online';
                            return DropdownMenuItem<String?>(
                              value: profile['uid'] as String?,
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isOnline ? palette.success : palette.mutedText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _profileLabel(profile, 'مساعد'),
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.text,
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                        onChanged: isSubmitting
                            ? null
                            : (val) {
                                setDialogState(() {
                                  selectedAssistantUid = val;
                                });
                              },
                      ),
                    ],

                    // Selector for broadcast vs specific competitor
                    if (routeIsPeers && hasPeers) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        key: const ValueKey('hifz-competitor-target'),
                        initialValue: selectedPeerUid,
                        dropdownColor: palette.card,
                        isExpanded: true,
                        style: TextStyle(
                          color: palette.text,
                          fontFamily: 'Cairo',
                          fontSize: 12,
                        ),
                        decoration: InputDecoration(
                          labelText: 'توجيه الطلب للمتنافسين',
                          labelStyle: TextStyle(
                            color: palette.accent,
                            fontSize: 12,
                            fontFamily: 'Cairo',
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: palette.accent),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: palette.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: palette.accent),
                          ),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Row(
                              children: [
                                Icon(Icons.campaign, color: palette.yellow, size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'كل المتنافسين',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: palette.text,
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...peerProfiles.map((profile) {
                            final isOnline = profile['isOnline'] == true || profile['status'] == 'online';
                            return DropdownMenuItem<String?>(
                              value: profile['uid'] as String?,
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isOnline ? palette.success : palette.mutedText,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _profileLabel(profile, 'متنافس'),
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.text,
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                        onChanged: isSubmitting
                            ? null
                            : (val) {
                                setDialogState(() {
                                  selectedPeerUid = val;
                                });
                              },
                      ),
                    ],
                    const SizedBox(height: 12),

                  // No-assistants warning
                  if (showNoAssistantWarning) ...[
                    _RoutingNotice(
                      message: 'ليس لديك مساعدون لإرسال الطلب إليهم',
                      onAddAssistant: openAssistantDirectory,
                      switchLabel: 'التسميع مع المتنافسين',
                      onSwitch: () => setDialogState(() {
                        verificationRoute = 'peers';
                      }),
                    ),
                  ],

                  // No-valid-peer warning
                  if (showNoPeerWarning) ...[
                    _RoutingNotice(
                      message: 'لا يوجد متنافسون آخرون في هذه المنافسة.',
                      onAddAssistant: openAssistantDirectory,
                      switchLabel: 'التسميع مع المساعدين',
                      onSwitch: hasAssistants
                          ? () => setDialogState(() {
                              verificationRoute = 'assistants';
                            })
                          : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                ],

                if (missingPages.isNotEmpty)
                  Text(
                    'تُضاف صفحات الإعادة إلى المقرر الجديد تلقائيًا.',
                    style: TextStyle(
                      color: palette.mutedText,
                      fontSize: 12,
                      fontFamily: 'Cairo',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(dialogContext),
                child: Text(
                  'إلغاء',
                  style: TextStyle(
                    color: isSubmitting ? palette.mutedText : palette.mutedText,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
              ElevatedButton(
                key: const ValueKey('hifz-submit-request'),
                onPressed: (canSubmit && !isSubmitting)
                    ? () async {
                        setDialogState(() => isSubmitting = true);
                        final nav = Navigator.of(dialogContext);

                        final newPages = List.generate(
                          selectedEndPage - selectedStartPage + 1,
                          (i) => selectedStartPage + i,
                        );
                        final allRequiredPages = {
                          ...missingPages,
                          ...newPages,
                        }.toList();
                        allRequiredPages.sort();

                        final competitionProvider = context
                            .read<CompetitionProvider>();

                        try {
                          await competitionProvider.requestSession(
                            competitionId: competition.id,
                            studentId: studentId,
                            startPage: allRequiredPages.first,
                            endPage: allRequiredPages.last,
                            requiredPages: allRequiredPages,
                            verificationRoute: isNewRoute
                                ? verificationRoute
                                : null,
                            targetAssistantUid: (routeIsAssistants && hasAssistants)
                                ? selectedAssistantUid
                                : null,
                            targetPeerUid: (routeIsPeers && hasPeers)
                                ? selectedPeerUid
                                : null,
                          );

                          if (dialogContext.mounted && nav.canPop()) {
                            nav.pop();
                          }

                          final String successMessage;
                          if (isNewRoute) {
                            if (verificationRoute == 'assistants') {
                              if (selectedAssistantUid != null) {
                                final chosen = assistantProfiles.firstWhere(
                                  (p) => p['uid'] == selectedAssistantUid,
                                  orElse: () => <String, dynamic>{},
                                );
                                final aName = chosen['fullName'] ?? chosen['username'] ?? 'المساعد';
                                successMessage = 'تم إرسال طلب التسميع إلى $aName بنجاح!';
                              } else {
                                successMessage = 'تم إرسال طلب التسميع لمساعديك الشخصيين بنجاح!';
                              }
                            } else {
                              if (selectedPeerUid != null) {
                                final chosen = peerProfiles.firstWhere(
                                  (p) => p['uid'] == selectedPeerUid,
                                  orElse: () => <String, dynamic>{},
                                );
                                final pName = chosen['fullName'] ?? chosen['username'] ?? 'المتنافس';
                                successMessage = 'تم إرسال طلب التسميع إلى المتنافس $pName بنجاح!';
                              } else {
                                successMessage = 'تم إرسال طلب التسميع لجميع المتنافسين في المنافسة بنجاح!';
                              }
                            }
                          } else {
                            successMessage = 'تم إرسال طلب التسميع بنجاح!';
                          }

                          AppNotice.showGlobal(
                            SnackBar(
                              content: Text(
                                successMessage,
                                textDirection: TextDirection.rtl,
                              ),
                              backgroundColor: palette.success,
                              duration: const Duration(seconds: 3),
                            ),
                          );
                        } catch (e) {
                          if (dialogContext.mounted) {
                            setDialogState(() => isSubmitting = false);
                          }
                          AppNotice.showGlobal(
                            SnackBar(
                              content: Text(
                                'حدث خطأ: $e',
                                textDirection: TextDirection.rtl,
                              ),
                              backgroundColor: palette.danger,
                              duration: const Duration(seconds: 4),
                            ),
                          );
                        }
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                  disabledBackgroundColor: palette.track,
                  disabledForegroundColor: palette.mutedText,
                ),
                child: isSubmitting
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: palette.text,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'إرسال الطلب',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ],
          ),
        );
        },
      ));
    },
  );
}
