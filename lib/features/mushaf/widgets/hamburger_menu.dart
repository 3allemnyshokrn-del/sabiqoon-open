import '../../../core/theme/app_palette.dart';
import '../../../core/utils/user_guide.dart';
import '../../../core/ui/app_share_action.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';
import '../../../providers/auth_provider.dart' as app_auth;
import '../../../widgets/user_avatar.dart';
import '../../home/main_screen.dart';
import '../../social/social_screen.dart';
import '../../profile/profile_screen.dart';
import '../../ai/chat_ai_screen.dart';
import '../../ai/personal_ai_settings_screen.dart';
import '../../competitions/competitions_screen.dart';
import '../../sessions/study_plan_view_screen.dart';
import '../../home/widgets/appeal_dialog.dart';
import '../../home/widgets/feedback_bottom_sheet.dart';
import 'surah_index_dialog.dart';
import '../../boards/admin_tools_hub_screen.dart';
import '../../sessions/widgets/plan_chooser_dialog.dart';
import '../../settings/widgets/app_settings_dialog.dart';
import '../../../core/utils/env.dart';
import '../../../core/utils/password_account.dart';

class HamburgerMenu extends StatelessWidget {
  final void Function(int pageNumber)? onSurahSelected;
  final VoidCallback? onDownloadRequested;
  final VoidCallback? onAdviceRequested;
  final VoidCallback? onTadabburPromptRequested;
  final VoidCallback? onTadabburVideoRequested;
  final VoidCallback? onExit;

  const HamburgerMenu({
    super.key,
    this.onExit,
    this.onSurahSelected,
    this.onDownloadRequested,
    this.onAdviceRequested,
    this.onTadabburPromptRequested,
    this.onTadabburVideoRequested,
  });

  @override
  Widget build(BuildContext context) =>
      AppThemed(child: Builder(builder: _buildMenu));

  Widget _buildMenu(BuildContext context) {
    final p = AppPalette.of(context);
    final auth = context.watch<app_auth.AuthProvider>();
    final isAdmin = auth.isAdmin;
    return Container(
      width: 300,
      color: p.background,
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(context),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _buildSection(context, 'التنقل', [
                      _MenuItem(
                        Icons.grid_view,
                  'تفاصيل الإتقان',
                        () => _push(context, const MainScreen()),
                      ),
                      if (onSurahSelected != null)
                        _MenuItem(
                          Icons.format_list_bulleted,
                          'فهرس السور',
                          () => _openSurahIndex(context),
                        ),
                    ]),
                    _buildSection(context, 'الخطط والمنافسات', [
                      _MenuItem(
                        Icons.book_outlined,
                        'خطة الحفظ',
                        () => _push(
                          context,
                          const StudyPlanViewScreen(planType: 'memorization'),
                        ),
                      ),
                      _MenuItem(
                        Icons.menu_book_outlined,
                        'خطة التلاوة',
                        () => _push(
                          context,
                          const StudyPlanViewScreen(planType: 'reading'),
                        ),
                      ),
                      _MenuItem(
                        Icons.emoji_events_outlined,
                        'المنافسات',
                        () => _push(context, const CompetitionsScreen()),
                      ),
                      _MenuItem(
                        Icons.playlist_add_check,
                        'الخطط والأوراد القرآنية',
                        () => _openPlanChooser(context),
                      ),
                    ]),
                    _buildSection(context, 'التواصل', [
                      _MenuItem(
                        Icons.group_outlined,
                        'مجتمعي',
                        () => _push(context, const SocialScreen()),
                      ),
                      _MenuItem(
                        Icons.person_outlined,
                        'الملف الشخصي',
                        () => _push(context, const ProfileScreen()),
                      ),
                    ]),
                _buildSection(context, 'المساعدة', [
                  // The request button leads here too, but only in the
                  // memorization modes.
                  if (auth.user?.isSuspended ?? false)
                    _MenuItem(Icons.gavel_outlined, 'طلب استئناف', () {
                      final host = Navigator.of(context, rootNavigator: true).overlay!.context;
                      _popRoot(context);
                      showDialog<void>(
                        context: host,
                        builder: (_) => AppThemed(child: const AppealDialog()),
                      );
                    }),
                  _MenuItem(Icons.menu_book_outlined, userGuideLabel, () {
                    final host = Navigator.of(context, rootNavigator: true).overlay!.context;
                    _popRoot(context);
                    openUserGuide(host);
                  }),
                  _MenuItem(Icons.share_outlined, 'شارك التطبيق', () => _share(context)),
                  _MenuItem(
                    Icons.feedback_outlined,
                    'شاركنا باقتراح',
                    () {
                      _popRoot(context);
                      FeedbackBottomSheet.show(context);
                    },
                  ),
                  if (Env.aiChatEnabled) ...[
                      _MenuItem(
                        Icons.psychology_outlined,
                        'المساعد الذكي',
                        () => _push(context, const ChatAiScreen()),
                      ),
                      _MenuItem(
                        Icons.key_outlined,
                        'مفتاح API الشخصي',
                        () => _push(
                          context,
                          const PersonalAiSettingsScreen(),
                        ),
                      ),
                  ],
                ]),
                    _buildSection(context, 'الإعدادات العامة', [
                      _MenuItem(
                        Icons.settings_outlined,
                        'إعدادات التطبيق والتتبع',
                        () {
                          _popRoot(context);
                          AppSettingsDialog.show(context);
                        },
                      ),
                    ]),
                if (onDownloadRequested != null || onAdviceRequested != null) ...[
                  const Divider(),
                      _buildSection(context, 'إجراءات', [
                        if (onDownloadRequested != null)
                          _MenuItem(
                            Icons.cloud_download,
                            'مدير التحميلات (Offline)',
                            () {
                              _popRoot(context);
                              onDownloadRequested!.call();
                            },
                          ),
                        if (onAdviceRequested != null)
                          _MenuItem(Icons.lightbulb, 'نصيحة الحفظ المتقن', () {
                            _popRoot(context);
                            onAdviceRequested!.call();
                          }),
                  ]),
                ],
                    if (isAdmin) ...[
                      const Divider(),
                      _buildSection(context, 'الإدارة', [
                        _MenuItem(
                          Icons.admin_panel_settings_outlined,
                          'مركز الإدارة',
                          () => _push(context, const AdminToolsHubScreen()),
                        ),
                        if (onTadabburPromptRequested != null)
                          _MenuItem(
                            Icons.auto_awesome,
                            'إضافة النص والأسئلة التدبرية',
                            () {
                              _popRoot(context);
                              onTadabburPromptRequested!.call();
                            },
                          ),
                        if (onTadabburVideoRequested != null)
                          _MenuItem(
                            Icons.video_library_outlined,
                            'إضافة رابط فيديو التدبر',
                            () {
                              _popRoot(context);
                              onTadabburVideoRequested!.call();
                            },
                          ),
                      ]),
                    ],
                    if (onExit != null)
                      ListTile(
                        leading: Icon(
                          Icons.logout,
                          color: p.danger,
                        ),
                        title: Text(
                          'خروج',
                          style: TextStyle(color: p.text),
                        ),
                        onTap: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialog) => AppThemed(child: AlertDialog(
                              title: Text('تأكيد الخروج'),
                              content: const Text(
                                'سيتم تسجيل خروجك من الحساب. هل تريد المتابعة؟',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog, false),
                                  child: const Text('إلغاء'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog, true),
                                  child: const Text('تسجيل الخروج'),
                                ),
                              ],
                            )),
                          );
                          if (confirmed == true && context.mounted) {
                            _popRoot(context);
                            onExit!();
                          }
                        },
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final p = AppPalette.of(context);
    final user = context.read<app_auth.AuthProvider>().user;
    final name = user?.username != null && user!.username.isNotEmpty
        ? user.username
        : (user?.fullName.isNotEmpty == true ? user!.fullName : 'مستخدم');
    // Username accounts sign in with an internal address; never show it.
    final rawEmail = user?.email ?? '';
    final email = usernameFromLoginEmail(rawEmail) == null ? rawEmail : '';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [p.cardAlt, p.card],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserAvatar(
                imageUrl: user?.profilePictureUrl,
                gender: user?.gender,
                radius: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        color: p.text,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Amiri',
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (email.isNotEmpty)
                      Text(
                        email,
                        style: TextStyle(
                          color: p.mutedText,
                          fontSize: 12,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    String title,
    List<_MenuItem> items,
  ) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            title,
            style: TextStyle(
              color: p.accent,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ),
        ...items.map(
          (item) => ListTile(
            leading: Icon(item.icon, color: p.mutedText, size: 20),
            title: Text(
              item.label,
              style: TextStyle(color: p.text, fontSize: 14),
            ),
            dense: true,
            onTap: item.onTap,
          ),
        ),
      ],
    );
  }

  void _push(BuildContext context, Widget screen) {
    final navigator = Navigator.of(context, rootNavigator: true);
    navigator.pop();
    navigator.push(MaterialPageRoute(builder: (_) => screen));
  }

  void _openPlanChooser(BuildContext context) {
    _popRoot(context);
    PlanChooserDialog.show(context);
  }

  void _openSurahIndex(BuildContext context) {
    Navigator.pop(context);
    showDialog(
      context: context,
      builder: (_) => AppThemed(child: SurahIndexDialog(
        onSurahSelected: (pageNumber) {
          onSurahSelected?.call(pageNumber);
        },
      )),
    );
  }

  static bool _sharing = false;

  Future<void> _share(BuildContext context) async {
    if (_sharing) return;
    _sharing = true;
    try {
      final host = Navigator.of(context, rootNavigator: true).overlay!.context;
      _popRoot(context);
      if (host.mounted) await AppShareAction.share(host);
    } finally {
      _sharing = false;
    }
  }

  void _popRoot(BuildContext context) {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) navigator.pop();
  }
}

class _MenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  _MenuItem(this.icon, this.label, this.onTap);
}
