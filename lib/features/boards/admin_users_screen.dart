import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import '../../core/models/app_user.dart';
import '../../core/services/firestore_service.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart' as app_auth;
import '../../widgets/user_avatar.dart';
import '../../core/ui/app_notice.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  final TextEditingController _searchController = TextEditingController();
  
  List<AppUser> _users = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _performSearch(''); // load initially
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _performSearch(String query) async {
    setState(() => _isLoading = true);
    final results = await _firestoreService.searchUsers(query);
    if (mounted) {
      setState(() {
        _users = results;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleRole(AppUser user) async {
    final currentUserUid = context.read<app_auth.AuthProvider>().user?.uid;
    if (currentUserUid == user.uid) {
      AppNotice.show(context,
        const SnackBar(content: Text('لا يمكنك تغيير صلاحياتك بنفسك.')),
      );
      return;
    }

    final isCurrentlyAdmin = user.role == UserRole.admin;
    final newRoleStr = isCurrentlyAdmin ? 'student' : 'admin';
    final actionText = isCurrentlyAdmin ? 'سحب صلاحية الإدارة من' : 'ترقية';

    // Confirm dialog
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('تأكيد الصلاحيات'),
        content: Text('هل أنت متأكد من أنك تريد $actionText المستخدم (${user.fullName.isNotEmpty ? user.fullName : user.username})؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: isCurrentlyAdmin ? AppPalette.of(context).danger : AppPalette.of(context).accent),
            child: Text('تأكيد', style: TextStyle(color: AppPalette.of(context).onAccent)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isLoading = true);
      try {
        await _firestoreService.updateUserRole(user.uid, newRoleStr);
        if (mounted) {
          AppNotice.show(context,
            SnackBar(content: Text('تم تغيير صلاحيات ${user.username} بنجاح')),
          );
          // Refresh list
          _performSearch(_searchController.text);
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
          AppNotice.show(context,
            SnackBar(content: Text('حدث خطأ أثناء التحديث: $e')),
          );
        }
      }
    }
  }

  Future<void> _liftSuspension(AppUser user) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('رفع القيود'),
        content: Text('هل أنت متأكد من أنك تريد رفع القيود عن المستخدم (${user.fullName.isNotEmpty ? user.fullName : user.username}) وتصفير عداد المخالفات؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).accent),
            child: Text('تأكيد', style: TextStyle(color: AppPalette.of(context).onAccent)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isLoading = true);
      try {
        await _firestoreService.liftSuspension(user.uid);
        if (mounted) {
          AppNotice.show(context,
            SnackBar(content: Text('تم رفع القيود عن ${user.username} بنجاح')),
          );
          _performSearch(_searchController.text);
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
          AppNotice.show(context,
            SnackBar(content: Text('حدث خطأ أثناء رفع القيود: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة الصلاحيات والمستخدمين'),
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'بحث بالاسم، الإيميل، أو اسم المستخدم',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _searchController.clear();
                    _performSearch('');
                  },
                ),
              ),
              onSubmitted: _performSearch,
              textInputAction: TextInputAction.search,
            ),
          ),

          // Results
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _users.isEmpty
                    ? const Center(child: Text('لم يتم العثور على مستخدمين'))
                    : ListView.builder(
                        itemCount: _users.length,
                        itemBuilder: (context, index) {
                          final user = _users[index];
                          final isAdmin = user.role == UserRole.admin;

                          return Card.outlined(
                            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                            child: ListTile(
                              leading: UserAvatar(
                                imageUrl: user.profilePictureUrl,
                                gender: user.gender,
                                radius: 20,
                              ),
                              title: Text(user.fullName.isNotEmpty ? user.fullName : user.username),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('@${user.username}'),
                                  if (user.isPublicAssistant)
                                    Text('متطوع لاستقبال الطلبات', style: TextStyle(color: palette.success, fontSize: 12)),
                                  if (user.isSuspended)
                                    Text('موقوف (مخالفات: ${user.warningCount})', style: TextStyle(color: palette.danger, fontSize: 12, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              isThreeLine: user.isPublicAssistant || user.isSuspended,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (user.isSuspended)
                                    IconButton(
                                      icon: Icon(Icons.lock_open, color: palette.success),
                                      tooltip: 'رفع القيود',
                                      onPressed: () => _liftSuspension(user),
                                    ),
                                  ElevatedButton.icon(
                                    onPressed: () => _toggleRole(user),
                                    icon: Icon(isAdmin ? Icons.remove_moderator : Icons.add_moderator, size: 18),
                                    label: Text(isAdmin ? 'تخفيض' : 'ترقية'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isAdmin ? palette.danger.withValues(alpha: .12) : palette.accent.withValues(alpha: .12),
                                      foregroundColor: isAdmin ? palette.danger : palette.accent,
                                      elevation: 0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
