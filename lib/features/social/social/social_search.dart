part of '../social_screen.dart';

/// Finding a user and sending a link request.
extension _SocialSearch on _SocialScreenState {
  void _showSearchDialog() {
    final TextEditingController searchController = TextEditingController();
    List<Map<String, dynamic>> suggestions = [];
    bool isLoading = false;
    Timer? debounce;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) {
          void onSearchChanged(String val) {
            if (debounce?.isActive ?? false) debounce!.cancel();

            final target = val.trim().toLowerCase();
            if (target.isEmpty) {
              setStateDialog(() {
                suggestions = [];
                isLoading = false;
              });
              return;
            }

            setStateDialog(() => isLoading = true);

            debounce = Timer(const Duration(milliseconds: 250), () async {
              try {
                final docs = await searchPublicProfiles(
                  FirebaseFirestore.instance,
                  target,
                );
                if (!context.mounted ||
                    searchController.text.trim().toLowerCase() != target)
                  return;
                setStateDialog(() {
                  suggestions = docs;
                  isLoading = false;
                });
              } catch (e) {
                debugPrint('Error searching users: $e');
                if (!context.mounted ||
                    searchController.text.trim().toLowerCase() != target)
                  return;
                setStateDialog(() => isLoading = false);
              }
            });
          }

          return AlertDialog(
            title: const Text("البحث عن مستخدم", textAlign: TextAlign.center),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("ابحث بالاسم أو اسم المستخدم"),
                  const SizedBox(height: 15),
                  TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    decoration: InputDecoration(
                      labelText: "اسم المستخدم",
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.alternate_email),
                      suffixIcon: isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: Padding(
                                padding: EdgeInsets.all(12.0),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                searchController.clear();
                                onSearchChanged('');
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: suggestions.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              searchController.text.isEmpty
                                  ? "ابدأ الكتابة للبحث..."
                                  : "لا توجد نتائج مطابقة",
                              style: TextStyle(
                                color: AppPalette.of(context).mutedText,
                              ),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: suggestions.length,
                            separatorBuilder: (context, index) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final userData = suggestions[index];
                              final fullName = userData['fullName'] ?? '';
                              final username = userData['username'] ?? '';
                              final badgesCount = userData['badgesCount'] ?? 0;
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: UserAvatar(
                                  imageUrl: userData['profilePictureUrl'],
                                  gender: userData['gender'],
                                  radius: 18,
                                ),
                                title: Text(
                                  "$fullName ${badgesCount > 0 ? '🏆 $badgesCount' : ''}",
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Text(
                                  "@$username",
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onTap: () {
                                  if (debounce?.isActive ?? false)
                                    debounce!.cancel();
                                  Navigator.pop(context);
                                  _showUserFoundDialog(userData);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  if (debounce?.isActive ?? false) debounce!.cancel();
                  Navigator.pop(context);
                },
                child: const Text("إلغاء"),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showUserFoundDialog(Map<String, dynamic> userData) {
    final authProv = context.read<app_auth.AuthProvider>();
    final currentUser = authProv.user;
    if (currentUser == null) return;

    final foundUid = (userData['uid'] as String?) ?? '';
    final isSelf = currentUser.uid == foundUid;
    final isLinked = _assistantIds.contains(foundUid);
    final isPending = _outgoingRequests.any((r) => r.assistantUid == foundUid);
    final String? statusText = isSelf
        ? "هذا حسابك الشخصي"
        : isLinked
        ? "مضاف كمساعد لك بالفعل"
        : isPending
        ? "أرسلت له طلب إضافة، وهو في انتظار رده"
        : null;
    final canAdd = statusText == null;
    const buttonText = "إرسال طلب إضافة كمساعد لي";
    bool isSending = false;
    String? sendError;

    showDialog(
      context: context,
      barrierDismissible: true /* changed for safety */,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: const Text(
            "تم العثور على المستخدم",
            textAlign: TextAlign.center,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UserAvatar(
                imageUrl: userData['profilePictureUrl'],
                gender: userData['gender'],
                radius: 30,
              ),
              const SizedBox(height: 10),
              Text(
                "${userData['fullName'] ?? ''} ${userData['badgesCount'] != null && userData['badgesCount'] > 0 ? '🏆 ${userData['badgesCount']}' : ''}",
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text("@${userData['username']}"),
              if (statusText != null) ...[
                const SizedBox(height: 10),
                Text(
                  statusText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isSelf
                        ? AppPalette.of(context).danger
                        : AppPalette.of(context).accent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              if (sendError != null) ...[
                const SizedBox(height: 10),
                Text(
                  sendError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppPalette.of(context).danger),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSending ? null : () => Navigator.pop(context),
              child: const Text("إلغاء"),
            ),
            if (canAdd)
              ElevatedButton(
                onPressed: isSending
                    ? null
                    : () async {
                        setStateDialog(() {
                          isSending = true;
                          sendError = null;
                        });
                        try {
                          await _sendAddRequest(userData);

                          if (context.mounted) {
                            Navigator.pop(context);
                            AppNotice.show(
                              context,
                              const SnackBar(
                                content: Text("تم إرسال طلب الإضافة بنجاح"),
                              ),
                            );
                          }
                        } catch (e) {
                          debugPrint('Error sending request: $e');
                          // Server rejections carry a ready Arabic message;
                          // never show the technical error code.
                          final serverMessage = e is FirebaseFunctionsException
                              ? e.message
                              : null;
                          setStateDialog(() {
                            isSending = false;
                            sendError =
                                (serverMessage != null &&
                                    serverMessage.trim().isNotEmpty)
                                ? serverMessage
                                : "تعذر إرسال الطلب. تحقق من الاتصال ثم أعد المحاولة.";
                          });
                        }
                      },
                child: isSending
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppPalette.of(context).onAccent,
                        ),
                      )
                    : Text(buttonText),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendAddRequest(Map<String, dynamic> userData) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final currentUser = authProv.user;
    if (currentUser == null) return;

    final foundUid = userData['uid'] ?? '';
    final foundName = userData['fullName'] ?? '';

    // The user sending the request is always the student, and the target user is always the assistant.
    final studentUid = currentUser.uid;
    final studentName = currentUser.fullName;
    final assistantUid = foundUid;
    final assistantName = foundName;

    await _relationshipService.createRelationshipRequest(
      studentUid: studentUid,
      studentName: studentName,
      assistantUid: assistantUid,
      assistantName: assistantName,
      initiatorUid: currentUser.uid,
    );
  }

  Future<void> _acceptRelationshipRequest(StudentRequest request) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;

    try {
      await _relationshipService.acceptRelationshipRequest(
        request: request,
        currentUserUid: user.uid,
      );
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text("تم قبول الطلب بنجاح")),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text("خطأ أثناء قبول الطلب: $e")),
        );
      }
    }
  }

  Future<void> _rejectRelationshipRequest(String requestId) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;
    try {
      await _relationshipService.rejectRelationshipRequest(
        requestId,
        actingUid: user.uid,
      );
      if (mounted) {
        AppNotice.show(context, const SnackBar(content: Text("تم رفض الطلب")));
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text("خطأ أثناء رفض الطلب: $e")),
        );
      }
    }
  }

  Future<void> _cancelOutgoingRequest(String requestId) async {
    final authProv = context.read<app_auth.AuthProvider>();
    final user = authProv.user;
    if (user == null) return;
    try {
      await _relationshipService.rejectRelationshipRequest(
        requestId,
        actingUid: user.uid,
      );
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text("تم إلغاء الطلب")),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text("خطأ أثناء الإلغاء: $e")),
        );
      }
    }
  }

  void _confirmRemoveUser({
    required String uid,
    required String name,
    required bool isAssistant,
  }) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          isAssistant ? "إزالة المساعد" : "إزالة الطالب",
          textAlign: TextAlign.center,
        ),
        content: Text(
          isAssistant
              ? "هل أنت متأكد من إزالة المساعد $name؟ لن يتمكن من التسميع لك بعد الآن."
              : "هل أنت متأكد من إزالة الطالب $name؟ لن تتمكن من التسميع له بعد الآن.",
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              final authProv = context.read<app_auth.AuthProvider>();
              final currentUser = authProv.user;
              if (currentUser == null) return;

              try {
                await _relationshipService.unlinkAssistantAndStudent(
                  studentUid: isAssistant ? currentUser.uid : uid,
                  assistantUid: isAssistant ? uid : currentUser.uid,
                  currentUserUid: currentUser.uid,
                );
                AppNotice.showGlobal(
                  const SnackBar(content: Text("تمت الإزالة بنجاح")),
                );
              } catch (e) {
                AppNotice.showGlobal(
                  SnackBar(content: Text("خطأ أثناء الإزالة: $e")),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).danger,
            ),
            child: Text(
              "إزالة",
              style: TextStyle(color: AppPalette.of(context).onAccent),
            ),
          ),
        ],
      ),
    );
  }
}
