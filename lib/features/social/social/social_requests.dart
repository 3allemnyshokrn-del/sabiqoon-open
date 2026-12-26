part of '../social_screen.dart';

/// Public help requests and incoming offers.
extension _SocialRequests on _SocialScreenState {
  Widget _buildIncomingOfferCard(StudentRequest request) {
    return Builder(
      builder: (context) {
        final snapshotProfile = _profileFor(request.assistantUid);
        String cv = '';
        String? profilePictureUrl;
        String? gender;
        if (snapshotProfile != null) {
          final data = snapshotProfile;
          cv = data['quranicCv'] ?? '';
          profilePictureUrl = data['profilePictureUrl'];
          gender = data['gender'];
        }
        return Card(
          color: AppPalette.of(context).accent.withValues(alpha: 0.12),
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: AppPalette.of(context).border, width: 1),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UserAvatar(
                      imageUrl: profilePictureUrl,
                      gender: gender,
                      radius: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            request.assistantName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            "مستعد لمساعدتك في التسميع!",
                            style: TextStyle(
                              fontSize: 13,
                              color: AppPalette.of(context).accent,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (cv.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppPalette.of(context).card,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppPalette.of(context).border),
                    ),
                    child: Text(
                      "السيرة القرآنية:\n$cv",
                      style: TextStyle(
                        fontSize: 12,
                        color: AppPalette.of(context).text,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _rejectRelationshipRequest(request.id),
                      icon: const Icon(Icons.close, size: 16),
                      label: const Text("رفض"),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppPalette.of(context).danger,
                        side: BorderSide(color: AppPalette.of(context).danger),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: () => _acceptRelationshipRequest(request),
                      icon: const Icon(Icons.check, size: 16),
                      label: const Text("قبول كمساعد"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppPalette.of(context).accent,
                        foregroundColor: AppPalette.of(context).onAccent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showRequestOptionsDialog() {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user != null && !user.scheduleCompleted) {
      showScheduleRequiredDialog(context);
      return;
    }

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("طلب مساعد", textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _showSearchDialog();
              },
              icon: const Icon(Icons.person_search),
              label: const Text("طلب مساعد محدد"),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(context);
                if (_activePublicRequest != null) {
                  await _cancelPublicRequest(_activePublicRequest!.id);
                } else {
                  await _publishPublicRequest();
                }
              },
              icon: Icon(
                _activePublicRequest != null ? Icons.cancel : Icons.public,
              ),
              label: Text(
                _activePublicRequest != null
                    ? "إلغاء طلب المساعدة العام"
                    : "نشر طلب مساعدة للجميع",
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _activePublicRequest != null
                    ? AppPalette.of(context).danger
                    : AppPalette.of(context).warning,
                foregroundColor: AppPalette.of(context).onAccent,
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _publishPublicRequest() async {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user == null) return;

    final now = DateTime.now();
    final recentRequests = user.publicRequestDates
        .where((d) => now.difference(d).inDays <= 30)
        .toList();
    final remaining = (2 - recentRequests.length).clamp(0, 2);

    if (remaining <= 0) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text("عذراً", textAlign: TextAlign.center),
            content: const Text(
              "لقد استنفدت الحد الأقصى لطلبات المساعدة العامة (طلبان) خلال آخر 30 يوماً. يمكنك الاستمرار في تقديم طلب مساعد محدد.",
              textAlign: TextAlign.center,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("حسناً"),
              ),
            ],
          ),
        );
      }
      return;
    }

    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("يرجى الانتباه", textAlign: TextAlign.center),
        content: Text(
          "الحد الأقصى للطلبات العامة في الشهر عدد 2 طلب فقط.\n\nرصيد الطلبات المسموحة لك لهذا الشهر: $remaining",
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("إلغاء"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).warning,
              foregroundColor: AppPalette.of(context).onAccent,
            ),
            child: const Text("موافق ونشر"),
          ),
        ],
      ),
    );

    if (proceed != true) return;

    try {
      await _relationshipService.createPublicRequest(
        studentUid: user.uid,
        studentName: user.fullName.isNotEmpty ? user.fullName : user.username,
        studentGender: user.gender.isNotEmpty ? user.gender : 'ذكر',
      );
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(
            content: Text('تم نشر طلبك العام بنجاح! سيظهر للمساعدين المتاحين'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text(e.toString().replaceAll('Exception: ', ''))),
        );
      }
    }
  }

  Widget _buildPublicRequestsList() {
    final userGender =
        context.read<app_auth.AuthProvider>().user?.gender ?? 'ذكر';
    return StreamBuilder<List<StudentRequest>>(
      stream: _relationshipService.getPublicRequestsStream(userGender),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final requests = snapshot.data ?? [];
        if (requests.isEmpty) {
          return RefreshIndicator(
            onRefresh: _refreshLists,
            color: AppPalette.of(context).accent,
            child: ListView(
              children: const [
                SizedBox(height: 120),
                Center(
                  child: Text(
                    "لا توجد طلبات مساعدة عامة حالياً",
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          itemCount: requests.length,
          itemBuilder: (context, index) {
            final req = requests[index];
            final isSelf =
                context.read<app_auth.AuthProvider>().user?.uid ==
                req.studentUid;
            final hasOfferedHelp = _assistantSentOffers.any(
              (offer) =>
                  offer.studentUid == req.studentUid &&
                  offer.status == 'pending',
            );
            final hasBeenRejected = _assistantSentOffers.any(
              (offer) =>
                  offer.studentUid == req.studentUid &&
                  offer.status == 'rejected',
            );

            if (hasBeenRejected) return const SizedBox.shrink();

            return Builder(
              builder: (context) {
                final userSnapProfile = _profileFor(req.studentUid);
                int badgesCount = 0;
                String? profilePictureUrl;
                String? gender;
                if (userSnapProfile != null) {
                  final userData = userSnapProfile;
                  badgesCount = userData['badgesCount'] ?? 0;
                  profilePictureUrl = userData['profilePictureUrl'];
                  gender = userData['gender'];
                }
                return Card(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: ListTile(
                    leading: UserAvatar(
                      imageUrl: profilePictureUrl,
                      gender: gender,
                      radius: 20,
                    ),
                    title: Text(
                      "${req.studentName} ${badgesCount > 0 ? '🏆 $badgesCount' : ''}",
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      "يبحث عن مساعد للتسميع",
                      style: TextStyle(color: AppPalette.of(context).accent),
                    ),
                    trailing: isSelf
                        ? TextButton.icon(
                            onPressed: () => _cancelPublicRequest(req.id),
                            icon: Icon(
                              Icons.delete,
                              color: AppPalette.of(context).danger,
                              size: 20,
                            ),
                            label: Text(
                              "إلغاء",
                              style: TextStyle(
                                color: AppPalette.of(context).danger,
                              ),
                            ),
                          )
                        : ElevatedButton(
                            onPressed: hasOfferedHelp
                                ? null
                                : () => _offerHelpToPublicRequest(req),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppPalette.of(context).warning,
                              foregroundColor: AppPalette.of(context).onAccent,
                              disabledBackgroundColor: AppPalette.of(
                                context,
                              ).track,
                              disabledForegroundColor: AppPalette.of(
                                context,
                              ).text,
                            ),
                            child: Text(
                              hasOfferedHelp ? "تم إرسال العرض" : "أنا مستعد",
                            ),
                          ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _cancelPublicRequest(String requestId) async {
    try {
      await _relationshipService.cancelPublicRequest(requestId);
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('تم إلغاء طلبك العام بنجاح')),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text('حدث خطأ أثناء الإلغاء: $e')),
        );
      }
    }
  }

  Future<void> _offerHelpToPublicRequest(StudentRequest req) async {
    final user = context.read<app_auth.AuthProvider>().user;
    if (user == null) return;
    try {
      await _relationshipService.offerAssistantHelp(
        publicRequestId: req.id,
        studentUid: req.studentUid,
        studentName: req.studentName,
        assistantUid: user.uid,
        assistantName: user.fullName.isNotEmpty ? user.fullName : user.username,
      );
      if (mounted) {
        AppNotice.show(
          context,
          const SnackBar(content: Text('تم إرسال عرض مساعدتك للطالب بنجاح!')),
        );
      }
    } catch (e) {
      if (mounted) {
        AppNotice.show(
          context,
          SnackBar(content: Text(e.toString().replaceAll('Exception: ', ''))),
        );
      }
    }
  }
}
