part of '../social_screen.dart';

/// The students and assistants lists.
extension _SocialLists on _SocialScreenState {
  Widget _buildStudentsList() {
    if (_studentsProfiles.isEmpty && _relationshipRequests.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshLists,
        color: AppPalette.of(context).accent,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Center(
              child: Text(
                "لا يوجد طلاب تتابعهم حالياً\nاسحب للأسفل للتحديث",
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      );
    }

    final requestsCount = _relationshipRequests.length;
    final profilesCount = _studentsProfiles.length;

    return RefreshIndicator(
      onRefresh: _refreshLists,
      color: AppPalette.of(context).accent,
      child: ListView.builder(
        itemCount: requestsCount + profilesCount,
        itemBuilder: (context, index) {
          if (index < requestsCount) {
            final request = _relationshipRequests[index];
            return Builder(
              builder: (context) {
                final userSnapProfile = _profileFor(request.studentUid);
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
                  color: AppPalette.of(context).accent.withValues(alpha: 0.12),
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: AppPalette.of(context).border,
                      width: 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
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
                                    "${request.studentName} ${badgesCount > 0 ? '🏆 $badgesCount' : ''}",
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    "يريد إضافتك كمساعد له",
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
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _rejectRelationshipRequest(request.id),
                              icon: const Icon(Icons.close, size: 16),
                              label: const Text("رفض"),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppPalette.of(context).danger,
                                side: BorderSide(
                                  color: AppPalette.of(context).danger,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _acceptRelationshipRequest(request),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text("قبول"),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppPalette.of(context).accent,
                                foregroundColor: AppPalette.of(
                                  context,
                                ).onAccent,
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

          final profileIndex = index - requestsCount;
          var user = _studentsProfiles[profileIndex];
          final studentUid = user['uid'] ?? '';
          final studentName = user['fullName'] ?? '';

          final memProgress = _memorizationProgress[studentUid];
          final readProgress = _readingProgress[studentUid];

          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ListTile(
              leading: UserAvatar(
                imageUrl: user['profilePictureUrl'],
                gender: user['gender'],
                radius: 20,
              ),
              title: Text(
                '$studentName ${user['badgesCount'] != null && user['badgesCount'] > 0 ? '🏆 ${user['badgesCount']}' : ''}',
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("@${user['username'] ?? ''}"),
                  if (memProgress != null || readProgress != null)
                    const SizedBox(height: 4),
                  if (memProgress != null || readProgress != null)
                    Row(
                      children: [
                        if (memProgress != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.psychology,
                                size: 14,
                                color: AppPalette.of(context).accent,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '${(memProgress * 100).toStringAsFixed(1)}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppPalette.of(context).accent,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        if (memProgress != null && readProgress != null)
                          const SizedBox(width: 12),
                        if (readProgress != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.menu_book,
                                size: 14,
                                color: AppPalette.of(context).info,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '${(readProgress * 100).toStringAsFixed(1)}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppPalette.of(context).info,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                ],
              ),
              trailing: IconButton(
                icon: Icon(
                  Icons.person_remove,
                  color: AppPalette.of(context).danger,
                ),
                onPressed: () => _confirmRemoveUser(
                  uid: studentUid,
                  name: studentName,
                  isAssistant: false,
                ),
              ),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => StudentPartsScreen(
                      studentUid: studentUid,
                      studentName: studentName,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildAssistantsList() {
    if (_assistantsProfiles.isEmpty &&
        _outgoingRequests.isEmpty &&
        _incomingOffers.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refreshLists,
        color: AppPalette.of(context).accent,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Center(
              child: Text(
                "لا يوجد مساعدون مضافون\nاسحب للأسفل للتحديث",
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      );
    }

    final outgoingCount = _outgoingRequests.length;
    final incomingCount = _incomingOffers.length;
    final profilesCount = _assistantsProfiles.length;

    return RefreshIndicator(
      onRefresh: _refreshLists,
      color: AppPalette.of(context).accent,
      child: ListView.builder(
        itemCount: outgoingCount + incomingCount + profilesCount,
        itemBuilder: (context, index) {
          if (index < outgoingCount) {
            final request = _outgoingRequests[index];
            return Builder(
              builder: (context) {
                final snapshotProfile = _profileFor(request.assistantUid);
                String? profilePictureUrl;
                String? gender;
                if (snapshotProfile != null) {
                  final data = snapshotProfile;
                  profilePictureUrl = data['profilePictureUrl'];
                  gender = data['gender'];
                }
                return Card(
                  color: AppPalette.of(context).warning.withValues(alpha: 0.12),
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: ListTile(
                    leading: UserAvatar(
                      imageUrl: profilePictureUrl,
                      gender: gender,
                      radius: 20,
                    ),
                    title: Text(request.assistantName),
                    subtitle: Text(
                      'في انتظار قبول الطلب...',
                      style: TextStyle(
                        color: AppPalette.of(context).warning,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    trailing: IconButton(
                      icon: Icon(
                        Icons.cancel,
                        color: AppPalette.of(context).danger,
                      ),
                      onPressed: () => _cancelOutgoingRequest(request.id),
                    ),
                  ),
                );
              },
            );
          } else if (index < outgoingCount + incomingCount) {
            final request = _incomingOffers[index - outgoingCount];
            return _buildIncomingOfferCard(request);
          }

          final profileIndex = index - outgoingCount - incomingCount;
          var user = _assistantsProfiles[profileIndex];
          final assistantUid = user['uid'] ?? '';
          final isRequested = _activeRequest?.assistantUid == assistantUid;

          return Card(
            color: isRequested
                ? AppPalette.of(context).warning.withValues(alpha: 0.12)
                : null,
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ListTile(
              leading: UserAvatar(
                imageUrl: user['profilePictureUrl'],
                gender: user['gender'],
                radius: 20,
              ),
              title: Text(user['fullName'] ?? ''),
              subtitle: isRequested
                  ? Text(
                      'في انتظار المساعد...',
                      style: TextStyle(
                        color: AppPalette.of(context).warning,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : Text("@${user['username'] ?? ''}"),
              trailing: isRequested
                  ? IconButton(
                      icon: Icon(
                        Icons.cancel,
                        color: AppPalette.of(context).danger,
                      ),
                      onPressed: () {
                        if (_activeRequest != null) {
                          context.read<SessionProvider>().cancelDirectRequest(
                            _activeRequest!.id,
                          );
                        }
                      },
                    )
                  : IconButton(
                      icon: Icon(
                        Icons.person_remove,
                        color: AppPalette.of(context).danger,
                      ),
                      onPressed: () => _confirmRemoveUser(
                        uid: assistantUid,
                        name: user['fullName'] ?? '',
                        isAssistant: true,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}
