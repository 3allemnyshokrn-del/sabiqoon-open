import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/services/advanced_ai_service.dart';
import '../../../core/services/secure_ai_service.dart';
import '../../../core/models/question.dart';
import '../../widgets/user_avatar.dart';
import '../../core/ui/app_notice.dart';

class AdminAdvancedAiSettingsScreen extends StatefulWidget {
  const AdminAdvancedAiSettingsScreen({super.key});

  @override
  State<AdminAdvancedAiSettingsScreen> createState() =>
      _AdminAdvancedAiSettingsScreenState();
}

class _AdminAdvancedAiSettingsScreenState
    extends State<AdminAdvancedAiSettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  // Test Area Controllers
  late TextEditingController _testExplanationCtrl;
  late TextEditingController _testPromptCtrl;

  // Users List Management
  final TextEditingController _searchCtrl = TextEditingController();
  List<DocumentSnapshot> _users = [];
  final Set<String> _selectedUserIds = {};
  bool _isSelectAll = false;
  bool _isLoadingUsers = false;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isTesting = false;
  bool _defaultAiAccess = true; // Global Toggle

  List<Question> _testResults = [];
  String _testError = '';

  @override
  void initState() {
    super.initState();
    _testExplanationCtrl = TextEditingController(
      text:
          "سورة الإخلاص هي سورة مكية، تتحدث عن توحيد الله سبحانه وتعالى ونفي الشريك والصاحبة والولد عنه، وهي تعدل ثلث القرآن الكريم.",
    );
    _testPromptCtrl = TextEditingController(
      text: "قم بتوليد سؤالين حول فضل سورة الإخلاص ومحتواها.",
    );

    _loadSettings();
    _loadUsers('');
  }

  @override
  void dispose() {
    _testExplanationCtrl.dispose();
    _testPromptCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    setState(() => _isLoading = true);
    try {
      final snapshot = await FirebaseFirestore.instance
          .doc('settings/ai_access')
          .get();
      final defaultAiAccess = snapshot.data()?['defaultAiAccess'];
      if (!mounted) return;
      setState(() {
        _defaultAiAccess = defaultAiAccess is bool ? defaultAiAccess : true;
      });
    } catch (e) {
      if (!mounted) return;
      AppNotice.show(context, SnackBar(content: Text('خطأ أثناء جلب الإعدادات: $e')));
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    var saveStage = 'ترحيل إعدادات الذكاء الاصطناعي';
    try {
      await SecureAiService.migrateAiSecrets();
      saveStage = 'حفظ الصلاحيات العامة';
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('ai_access')
          .set({'defaultAiAccess': _defaultAiAccess}, SetOptions(merge: true));
      // Keep the server-side access check in sync and remove any legacy
      // client-readable provider credentials from the old configuration doc.
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('advanced_ai_config')
          .set({
            'defaultAiAccess': _defaultAiAccess,
            'geminiKeys': FieldValue.delete(),
            'groqKey': FieldValue.delete(),
            'openRouterKey': FieldValue.delete(),
            'openCodeKey': FieldValue.delete(),
          }, SetOptions(merge: true));

      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم حفظ الإعدادات المتقدمة بنجاح')),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(context,
          SnackBar(
            duration: const Duration(seconds: 15),
            content: SelectableText('فشل $saveStage: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _runAiTest() async {
    final text = _testExplanationCtrl.text.trim();
    final prompt = _testPromptCtrl.text.trim();

    if (text.isEmpty) {
      setState(() {
        _testError = 'الرجاء إدخال نص تعليمي للتجربة.';
        _testResults = [];
      });
      return;
    }

    setState(() {
      _isTesting = true;
      _testError = '';
      _testResults = [];
    });

    try {
      final questions = await SecureAiService.generateQuestions(
        prompt: prompt,
        explanationText: text,
      );

      setState(() {
        _testResults = questions;
      });
    } catch (e) {
      setState(() {
        _testError = e.toString();
      });
    } finally {
      setState(() => _isTesting = false);
    }
  }

  // Fetch users with search query prefix
  Future<void> _loadUsers(String query) async {
    if (!mounted) return;
    setState(() => _isLoadingUsers = true);

    try {
      Query q = FirebaseFirestore.instance.collection('users');
      final lowerQuery = query.trim().toLowerCase();

      if (lowerQuery.isEmpty) {
        final snap = await q.limit(50).get();
        setState(() {
          _users = snap.docs;
          _selectedUserIds.clear();
          _isSelectAll = false;
        });
      } else {
        final snap = await q
            .orderBy('username')
            .startAt([lowerQuery])
            .endAt(['$lowerQuery\uf8ff'])
            .limit(20)
            .get();
        setState(() {
          _users = snap.docs;
          _selectedUserIds.clear();
          _isSelectAll = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading users for AI override: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoadingUsers = false);
      }
    }
  }

  // Update selected users in bulk
  Future<void> _updateBulkOverride(bool? status) async {
    if (_selectedUserIds.isEmpty) return;

    setState(() => _isLoadingUsers = true);
    final batch = FirebaseFirestore.instance.batch();

    for (final uid in _selectedUserIds) {
      final docRef = FirebaseFirestore.instance.collection('users').doc(uid);
      if (status == null) {
        batch.update(docRef, {'aiOverrideStatus': FieldValue.delete()});
      } else {
        batch.update(docRef, {'aiOverrideStatus': status});
      }
    }

    try {
      await batch.commit();
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(
            content: Text('تم تحديث صلاحيات المستخدمين المحددين بنجاح'),
          ),
        );
        _selectedUserIds.clear();
        _isSelectAll = false;
      }
      await _loadUsers(_searchCtrl.text);
    } catch (e) {
      if (mounted) {
        AppNotice.show(context, SnackBar(content: Text('فشل التحديث الجماعي: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingUsers = false);
      }
    }
  }

  // Update a single user override
  Future<void> _updateSingleOverride(String uid, bool? status) async {
    setState(() => _isLoadingUsers = true);
    try {
      await AdvancedAiService.updateUserAiOverride(uid, status);
      if (mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تم تحديث صلاحية المستخدم بنجاح')),
        );
      }
      await _loadUsers(_searchCtrl.text);
    } catch (e) {
      if (mounted) {
        AppNotice.show(context, SnackBar(content: Text('فشل التحديث: $e')));
      }
      setState(() => _isLoadingUsers = false);
    }
  }

  Widget _buildBulkActionBar() {
    final palette = AppPalette.of(context);
    if (_selectedUserIds.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.accent),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          Text(
            'تم تحديد ${_selectedUserIds.length} مستخدم',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: palette.accent,
              fontSize: 13,
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => _updateBulkOverride(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.success,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            icon: const Icon(Icons.check_circle_outline, size: 14),
            label: const Text('ذكاء مدعوم', style: TextStyle(fontSize: 11)),
          ),
          ElevatedButton.icon(
            onPressed: () => _updateBulkOverride(false),
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.danger,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            icon: const Icon(Icons.remove_circle_outline, size: 14),
            label: const Text('ذكاء غير مدعوم', style: TextStyle(fontSize: 11)),
          ),
          ElevatedButton.icon(
            onPressed: () => _updateBulkOverride(null),
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.mutedText,
              foregroundColor: palette.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            icon: const Icon(Icons.settings_backup_restore, size: 14),
            label: const Text('تلقائي', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'إدارة صلاحيات الذكاء واختباره',
          style: TextStyle(fontSize: 17),
        ),
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: palette.accent))
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  // Section 1: Keys Configuration
                  Card.outlined(
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: palette.border),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.vpn_key, color: palette.accent),
                              const SizedBox(width: 8),
                              Flexible(child: Text(
                                'الوصول العام إلى خدمة الذكاء',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: palette.accent,
                                ),
                              )),
                            ],
                          ),
                          const SizedBox(height: 15),

                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: palette.accent.withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: palette.accent.withValues(alpha: .25),
                              ),
                            ),
                            child: Text(
                              'مفاتيح Gemini وGroq وOpenRouter وOpenCode لا تُحفظ داخل التطبيق أو Firestore.\n\n'
                              'تُدار الآن بأمان عبر Firebase Secret Manager، ويستخدمها الخادم فقط. بعد ضبطها ونشر الدوال يمكن اختبار الخدمة من قسم الأسئلة أدناه.',
                              textDirection: TextDirection.rtl,
                              style: TextStyle(
                                height: 1.6,
                                color: palette.text,
                              ),
                            ),
                          ),

                          const Divider(height: 30),

                          // Section: Global defaults and tiers
                          const Text(
                            'الإعدادات الافتراضية للمجموعات:',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SwitchListTile(
                            title: const Text(
                              'تفعيل الذكاء الاصطناعي تلقائياً لجميع المشتركين الجدد',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: const Text(
                              'المشترك في الوضع الطبيعي ينتمي لمجموعة "ذكاء مدعوم" إلا إذا استثناه الأدمن يدوياً.',
                              style: TextStyle(fontSize: 11),
                            ),
                            value: _defaultAiAccess,
                            activeThumbColor: palette.onAccent,
                            onChanged: (val) {
                              setState(() {
                                _defaultAiAccess = val;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),

                  // Save Button
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveSettings,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: palette.onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: _isSaving
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              color: palette.mutedText,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.save),
                    label: const Text(
                      'حفظ صلاحيات الذكاء',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Section 2: User Permissions Management Table
                  Card.outlined(
                    shape: RoundedRectangleBorder(
                      side: BorderSide(color: palette.border),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.manage_accounts, color: palette.accent),
                              const SizedBox(width: 8),
                              Flexible(child: Text(
                                'إدارة صلاحيات ومجموعات المستخدمين',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: palette.accent,
                                ),
                              )),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Search Box
                          TextField(
                            decoration: InputDecoration(
                              labelText:
                                  'بحث عن مستخدم (اسم المستخدم بالإنجليزية)',
                              prefixIcon: const Icon(Icons.search),
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _loadUsers('');
                                },
                              ),
                            ),
                            controller: _searchCtrl,
                            onSubmitted: _loadUsers,
                            textInputAction: TextInputAction.search,
                          ),
                          const SizedBox(height: 10),

                          _buildBulkActionBar(),

                          if (_isLoadingUsers)
                            Center(
                              child: Padding(
                                padding: EdgeInsets.all(16.0),
                                child: CircularProgressIndicator(
                                  color: palette.accent,
                                ),
                              ),
                            )
                          else if (_users.isEmpty)
                            Center(
                              child: Padding(
                                padding: EdgeInsets.all(16.0),
                                child: Text(
                                  'لم يتم العثور على مستخدمين.',
                                  style: TextStyle(
                                    color: palette.mutedText,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            )
                          else ...[
                            // Table Headers (Select All checkbox)
                            CheckboxListTile(
                              title: const Text(
                                'اختيار الكل',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              value: _isSelectAll,
                              activeColor: palette.accent,
                              controlAffinity: ListTileControlAffinity.leading,
                              onChanged: (val) {
                                setState(() {
                                  _isSelectAll = val ?? false;
                                  if (_isSelectAll) {
                                    _selectedUserIds.addAll(
                                      _users.map((doc) => doc.id),
                                    );
                                  } else {
                                    _selectedUserIds.clear();
                                  }
                                });
                              },
                            ),
                            const Divider(),

                            // User List
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _users.length,
                              separatorBuilder: (context, index) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final doc = _users[index];
                                final data = doc.data() as Map<String, dynamic>;
                                final String uid = doc.id;
                                final String username = data['username'] ?? '';
                                final String fullName = data['fullName'] ?? '';
                                final String role = data['role'] ?? 'student';
                                final bool? override = data['aiOverrideStatus'];

                                final bool isSelected = _selectedUserIds
                                    .contains(uid);

                                // Access resolution formula
                                bool finalAccess = _defaultAiAccess;
                                String statusText = 'تلقائي (مدعوم)';
                                if (role == 'admin') {
                                  finalAccess = true;
                                  statusText = 'آدمن (مدعوم)';
                                } else if (override != null) {
                                  finalAccess = override;
                                  statusText = override
                                      ? 'استثناء (مدعوم)'
                                      : 'استثناء (غير مدعوم)';
                                } else {
                                  statusText = _defaultAiAccess
                                      ? 'تلقائي (مدعوم)'
                                      : 'تلقائي (غير مدعوم)';
                                }

                                final Color statusColor = finalAccess
                                    ? palette.success
                                    : palette.danger;

                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Checkbox(
                                        value: isSelected,
                                        activeColor: palette.accent,
                                        onChanged: (val) {
                                          setState(() {
                                            if (val == true) {
                                              _selectedUserIds.add(uid);
                                            } else {
                                              _selectedUserIds.remove(uid);
                                            }
                                            _isSelectAll =
                                                _selectedUserIds.length ==
                                                _users.length;
                                          });
                                        },
                                      ),
                                      UserAvatar(
                                        imageUrl: data['profilePictureUrl'],
                                        gender: data['gender'],
                                        radius: 16,
                                        backgroundColor: finalAccess
                                            ? palette.success.withValues(alpha: .12)
                                            : palette.danger.withValues(alpha: .12),
                                      ),
                                    ],
                                  ),
                                  title: Text(
                                    fullName.isNotEmpty ? fullName : username,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '@$username | $role',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: palette.mutedText,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // Status Badge
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Text(
                                          statusText,
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: statusColor,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),

                                      // Action Dropdown
                                      PopupMenuButton<String>(
                                        icon: Icon(
                                          Icons.edit,
                                          size: 16,
                                          color: palette.accent,
                                        ),
                                        tooltip: 'تغيير مجموعة الذكاء للمشترك',
                                        onSelected: (value) {
                                          if (value == 'default') {
                                            _updateSingleOverride(uid, null);
                                          } else if (value == 'enable') {
                                            _updateSingleOverride(uid, true);
                                          } else if (value == 'disable') {
                                            _updateSingleOverride(uid, false);
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          const PopupMenuItem(
                                            value: 'default',
                                            child: Text(
                                              'تلقائي حسب النظام',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'enable',
                                            child: Text(
                                              'نقل لمجموعة (ذكاء مدعوم)',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: palette.success,
                                              ),
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'disable',
                                            child: Text(
                                              'نقل لمجموعة (ذكاء غير مدعوم)',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: palette.danger,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),

                  // Section 3: Live AI service test
                  Card.outlined(
                    color: palette.cardAlt,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: palette.border, width: 1),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.science, color: palette.violet),
                              SizedBox(width: 8),
                              Text(
                                'اختبار مباشر لخدمة الذكاء',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: palette.violet,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'هذا اختبار فعلي يرسل طلب توليد عبر البوابة ويظهر في شاشة المراقبة. لا تضع بيانات خاصة في نص التجربة.',
                            style: TextStyle(fontSize: 11, color: palette.mutedText),
                          ),
                          const SizedBox(height: 15),

                          // Text input
                          TextFormField(
                            controller: _testExplanationCtrl,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              labelText:
                                  'نص التجربة التعليمي (Explanation text)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Prompt input
                          TextFormField(
                            controller: _testPromptCtrl,
                            decoration: const InputDecoration(
                              labelText: 'التوجيه الإضافي (Prompt instruction)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 15),

                          // Run Test button
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _isTesting || _isSaving
                                  ? null
                                  : _runAiTest,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: palette.violet,
                                foregroundColor: palette.onAccent,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: _isTesting
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        color: palette.mutedText,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.play_arrow),
                              label: const Text('إرسال طلب اختبار'),
                            ),
                          ),

                          // Test Results or Errors
                          if (_testError.isNotEmpty) ...[
                            const SizedBox(height: 15),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: palette.danger.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: palette.danger),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'حدث خطأ أثناء فحص الخدمة:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: palette.danger,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    _testError,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: palette.danger,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          if (_testResults.isNotEmpty) ...[
                            const SizedBox(height: 15),
                            Text(
                              'الأسئلة التي تم توليدها بنجاح:',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: palette.success,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _testResults.length,
                              itemBuilder: (context, idx) {
                                final q = _testResults[idx];
                                return Card.outlined(
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: ListTile(
                                    title: Text(
                                      '${idx + 1}. ${q.questionText}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'الخيارات: ${q.options.join(" | ")}\nالخيار الصحيح (رقم): ${q.correctIndex}',
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
