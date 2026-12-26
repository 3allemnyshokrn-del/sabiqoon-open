import 'package:universal_io/io.dart' as io;
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../core/app_version.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../auth/privacy_policy_screen.dart';
import '../../widgets/trophy_wall_dialog.dart';
import '../../widgets/user_avatar.dart';
import 'recitation_schedule_setup.dart';
import '../../core/ui/app_notice.dart';
import '../../core/utils/password_account.dart';

class AccountDeletionSection extends StatefulWidget {
  const AccountDeletionSection({super.key});

  @override
  State<AccountDeletionSection> createState() => _AccountDeletionSectionState();
}

class _AccountDeletionSectionState extends State<AccountDeletionSection>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  void _refresh() {
    if (mounted) context.read<app_auth.AuthProvider>().refreshDeletionStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _confirm(app_auth.AuthProvider auth, String? cancelId) async {
    final uid = auth.user?.uid;
    final cancelling = cancelId != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(cancelling ? 'إلغاء طلب الحذف' : 'طلب حذف الحساب'),
        content: Text(cancelling
            ? 'هل تريد إلغاء طلب الحذف؟'
            : 'سيُحذف حسابك وبياناتك الشخصية وتسجيلاتك تلقائيًا بعد ٣٠ يومًا. '
              'ستبقى نتائج المنافسات دون اسمك. يمكنك تسجيل الدخول وإلغاء الطلب قبل الموعد.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(cancelling ? 'إلغاء طلب الحذف' : 'إرسال طلب الحذف'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || uid == null || auth.user?.uid != uid) return;
    if (cancelId == null) {
      await auth.requestAccountDeletion();
    } else {
      await auth.cancelAccountDeletion(cancelId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<app_auth.AuthProvider>();
    final request = auth.deletion;
    final pending = request?.status == 'pending';
    final deadline = request?.deleteAfter?.toLocal();
    final closed = auth.deletionClosed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (auth.deletionMessage != null) Text(auth.deletionMessage!),
        if (pending && deadline != null)
          Text('طلب الحذف قيد الانتظار. موعد الحذف: '
              '${deadline.toString().split('.').first} ${deadline.timeZoneName}'),
        if (closed)
          const Text('انتهت مهلة الإلغاء')
        else if (auth.deletionBusy)
          const LinearProgressIndicator()
        else if (request == null)
          TextButton(onPressed: _refresh, child: const Text('تحديث حالة الطلب'))
        else
          OutlinedButton.icon(
            onPressed: () => _confirm(auth, pending ? request.requestId : null),
            icon: Icon(pending ? Icons.undo : Icons.delete_forever),
            label: Text(pending ? 'إلغاء طلب الحذف' : 'طلب حذف الحساب'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppPalette.of(context).danger,
              side: BorderSide(color: AppPalette.of(context).danger),
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
      ],
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  
  late TextEditingController _usernameController;
  late TextEditingController _emailController;
  late final bool _showLoginUsername;
  late TextEditingController _cvController;
  late bool _isPublicAssistant;
  
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final auth = context.read<app_auth.AuthProvider>();
    final user = auth.user;
    final loginUsername = auth.passwordLoginUsername;
    _showLoginUsername = loginUsername != null;
    _usernameController = TextEditingController(text: user?.username ?? '');
    _emailController = TextEditingController(text: loginUsername ?? user?.email ?? '');
    _cvController = TextEditingController(text: user?.quranicCv ?? '');
    _isPublicAssistant = user?.isPublicAssistant ?? false;
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _cvController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    
    try {
      final authProvider = context.read<app_auth.AuthProvider>();
      await authProvider.updateUserProfile(
        username: _usernameController.text,
        isPublicAssistant: _isPublicAssistant,
        quranicCv: _cvController.text,
      );
      
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم حفظ البيانات بنجاح')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(content: Text(e.toString().replaceAll('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _changeAvatar() async {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user == null) return;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                const Text(
                  'تعديل الصورة الشخصية',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(Icons.photo_library, color: AppPalette.of(context).accent),
                  title: const Text('تحميل صورة من المعرض'),
                  onTap: () {
                    Navigator.pop(context);
                    _pickAndUploadImage();
                  },
                ),
                ListTile(
                  leading: Icon(Icons.face, color: AppPalette.of(context).accent),
                  title: const Text('اختر رمزاً جاهزاً من التطبيق'),
                  onTap: () {
                    Navigator.pop(context);
                    _showBuiltInAvatarsDialog();
                  },
                ),
                if (user.profilePictureUrl != null)
                  ListTile(
                    leading: Icon(Icons.delete, color: AppPalette.of(context).danger),
                    title: Text('حذف الصورة الشخصية', style: TextStyle(color: AppPalette.of(context).danger)),
                    onTap: () async {
                      final authProvider = context.read<app_auth.AuthProvider>();
                      Navigator.pop(context);
                      setState(() => _isLoading = true);
                      try {
                        await authProvider.removeProfilePicture();
                        if (mounted) {
                          AppNotice.showGlobal(
                            const SnackBar(content: Text('تم حذف الصورة الشخصية بنجاح')),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          AppNotice.showGlobal(
                            SnackBar(content: Text('خطأ أثناء حذف الصورة: $e')),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _isLoading = false);
                      }
                    },
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickAndUploadImage() async {
    final authProvider = context.read<app_auth.AuthProvider>();
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.image);
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.size > 3 * 1024 * 1024) {
        if (mounted) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('حجم الصورة أكبر من 3 ميجابايت.'),
            ),
          );
        }
        return;
      }

      const supportedExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif'};
      final extension = file.extension?.toLowerCase();
      if (extension != null && !supportedExtensions.contains(extension)) {
        if (mounted) {
          AppNotice.show(
            context,
            const SnackBar(
              content: Text('استخدم صورة PNG أو JPEG أو WebP أو GIF.'),
            ),
          );
        }
        return;
      }

      final bytes = file.bytes ??
          (file.path != null ? await io.File(file.path!).readAsBytes() : null);
      if (bytes == null || bytes.isEmpty || !mounted) return;

      var dialogOpen = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => PopScope(
          canPop: false,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text(
                'جاري التحقق من الصورة ورفعها',
                style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
              ),
              content: const Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  SizedBox(width: 14),
                  Expanded(child: Text('يتم فحص نوع الملف قبل حفظه.')),
                ],
              ),
            ),
          ),
        ),
      );

      try {
        await authProvider.uploadProfilePicture(bytes);
        if (mounted && dialogOpen) {
          dialogOpen = false;
          Navigator.of(context).pop();
          AppNotice.show(
            context,
            const SnackBar(content: Text('تم رفع وتحديث صورتك الشخصية بنجاح')),
          );
        }
      } catch (error) {
        if (mounted && dialogOpen) {
          dialogOpen = false;
          Navigator.of(context).pop();
          AppNotice.show(
            context,
            SnackBar(
              content: Text(
                'تعذر رفع الصورة: ${error.toString().replaceAll('Exception: ', '')}',
              ),
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('تعذر فتح الصورة المختارة.')),
        );
      }
    }
  }

  void _showBuiltInAvatarsDialog() {
    final avatars = [
      {'key': 'avatar_male'},
      {'key': 'avatar_female'},
      {'key': 'avatar_boy'},
      {'key': 'avatar_girl'},
      {'key': 'avatar_elderly_male'},
      {'key': 'avatar_elderly_female'},
    ];

    showDialog(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('اختر رمزاً جاهزاً', textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Cairo')),
          content: SizedBox(
            width: double.maxFinite,
            child: GridView.builder(
              shrinkWrap: true,
              itemCount: avatars.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.0,
              ),
              itemBuilder: (context, index) {
                final item = avatars[index];
                return InkWell(
                  onTap: () async {
                    final authProvider = context.read<app_auth.AuthProvider>();
                    Navigator.pop(context);
                    setState(() => _isLoading = true);
                    try {
                      await authProvider.setBuiltInAvatar(item['key'] ?? '');
                      if (mounted) {
                        AppNotice.showGlobal(
                          const SnackBar(content: Text('تم تحديث الصورة الشخصية بنجاح')),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        AppNotice.showGlobal(
                          SnackBar(content: Text('فشل تحديث الصورة: $e')),
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _isLoading = false);
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: AppPalette.of(context).border, width: 1.5),
                      borderRadius: BorderRadius.circular(12),
                      color: AppPalette.of(context).accent.withValues(alpha: 0.12),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Center(
                      child: UserAvatar(
                        imageUrl: item['key'] ?? '',
                        radius: 28,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء'),
            ),
          ],
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final user = context.watch<app_auth.AuthProvider>().user;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الملف الشخصي'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: GestureDetector(
                        onTap: _changeAvatar,
                        child: Stack(
                          children: [
                            UserAvatar(
                              imageUrl: user?.profilePictureUrl,
                              gender: user?.gender,
                              highestBadge: user?.highestBadge,
                              radius: 50,
                            ),
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: palette.accent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.edit,
                                  color: palette.onAccent,
                                  size: 18,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: TextButton.icon(
                        onPressed: () {
                          if (user != null) {
                            showTrophyWall(context, user.uid, 'أوسمتي');
                          }
                        },
                        icon: Icon(Icons.emoji_events, color: palette.yellow, size: 24),
                        label: Text(
                          'جدارية الأوسمة (🏆 ${user?.badgesCount ?? 0})',
                          style: TextStyle(
                            color: palette.yellow,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    
                    // Recitation Schedule Setup Button
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const RecitationScheduleSetupScreen()),
                          );
                        },
                        icon: Icon(Icons.calendar_month, color: palette.onAccent),
                        label: Text('مواعيد التسميع (تعديل)', style: TextStyle(color: palette.onAccent, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: palette.accent,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    
                    // Email Field (Read-only)
                    TextFormField(
                      controller: _emailController,
                      readOnly: true,
                      decoration: InputDecoration(
                        labelText: _showLoginUsername ? 'اسم المستخدم للدخول' : 'البريد الإلكتروني',
                        prefixIcon: Icon(_showLoginUsername ? Icons.person : Icons.email),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        filled: true,
                        fillColor: palette.track,
                      ),
                    ),
                    const SizedBox(height: 16),
                    
                    // Username Field
                    TextFormField(
                      controller: _usernameController,
                      decoration: InputDecoration(
                        labelText: 'اسم المستخدم',
                        prefixIcon: const Icon(Icons.person),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'يجب إدخال اسم المستخدم';
                        }
                        if (value.contains(' ')) {
                          return 'اسم المستخدم يجب أن يكون بدون مسافات نهائياً';
                        }
                        if (value.trim().length < 3) {
                          return 'اسم المستخدم يجب أن يكون 3 أحرف على الأقل';
                        }
                        // The server applies the same rule to a new name;
                        // an older unchanged name stays valid.
                        final current = context.read<app_auth.AuthProvider>().user?.username;
                        if (normalizeUsername(value) != current &&
                            !isPasswordUsername(value)) {
                          return usernameRuleMessage;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 24),

                    // Public Assistant Switch
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: palette.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          RichText(
                            text: TextSpan(
                              style: TextStyle(fontSize: 12, color: palette.text, height: 1.5, fontFamily: 'Tajawal'),
                              children: [
                                const TextSpan(text: 'الخطوة التالية '),
                                TextSpan(
                                  text: 'اختيارية',
                                  style: TextStyle(fontWeight: FontWeight.bold, color: palette.danger, fontSize: 13),
                                ),
                                const TextSpan(text: ' و يمكنك تفعيلها فقط في حالة انك مستعد لتلقي طلبات المساعدة من مستخدمين على التطبيق من غير اصدقاءك او غير معروفين لك مسبقاً ، و حتى يتعرفوا عليك نطلب منك أن تكتب باختصار حول مستواك في حفظ و تجويد القران الكريم..'),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'تلقي طلبات المساعدة',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      'مستعد لتلقي طلبات المساعدة في التسميع من غير اصدقائي على التطبيق',
                                      style: TextStyle(
                                        color: palette.mutedText,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          Switch(
                            value: _isPublicAssistant,
                            activeTrackColor: palette.accent,
                            onChanged: (value) {
                              setState(() {
                                _isPublicAssistant = value;
                              });
                            },
                          ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Quranic CV Field
                    TextFormField(
                      controller: _cvController,
                      maxLines: 4,
                      maxLength: 500,
                      decoration: InputDecoration(
                        labelText: 'كيف أنت مع القرآن؟ (السيرة القرآنية)',
                        hintText: 'حدثنا عن حفظك للقران ومستواك مثل عدد الاجزاء التي تحفظها و مستوى اجادتك للقراءة بتجويد و هل حفظت على يد شيخ متقن أم حفظ ذاتي و هل لديك شهادات في التجويد او اجازات ، وهل قمت بالتحفيظ قبل ذلك ....',
                        alignLabelWithHint: true,
                        prefixIcon: const Padding(
                          padding: EdgeInsets.only(bottom: 60),
                          child: Icon(Icons.menu_book),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      validator: (value) {
                        if (_isPublicAssistant) {
                          if (value == null || value.trim().isEmpty) {
                            return 'يجب تعبئة السيرة القرآنية عند تفعيل استقبال الطلبات';
                          }
                          if (value.trim().length < 30) {
                            return 'يجب أن لا تقل السيرة عن 30 حرف (أدخلت ${value.trim().length})';
                          }
                        }
                        if (value != null && value.trim().isNotEmpty && value.trim().length > 500) {
                          return 'يجب أن لا تزيد السيرة عن 500 حرف';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 32),

                    // Save Button
                    ElevatedButton(
                      onPressed: _saveProfile,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        backgroundColor: palette.accent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'حفظ التعديلات',
                        style: TextStyle(fontSize: 18, color: palette.onAccent, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 40),
                    
                    // Privacy Policy link
                    TextButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (context) => const PrivacyPolicyScreen()),
                        );
                      },
                      icon: Icon(Icons.privacy_tip, color: palette.mutedText),
                      label: Text('سياسة الخصوصية وشروط الاستخدام', style: TextStyle(color: palette.mutedText)),
                    ),
                    
                    const SizedBox(height: 16),

                    const AccountDeletionSection(),
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        'رقم النسخة: \u2066$appVersionLabel\u2069',
                        style: TextStyle(fontSize: 12, color: palette.mutedText),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        );
  }
}
