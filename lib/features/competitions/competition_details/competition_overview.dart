part of '../competition_details_screen.dart';

/// The competition header and leaderboard.
extension _CompetitionOverview on _CompetitionDetailsScreenState {
  Widget _competitionInfoLine(IconData icon, String text, {Color? color}) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: color ?? AppPalette.of(context).mutedText,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: color ?? AppPalette.of(context).mutedText,
                  fontSize: 12,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ),
      );

  /// [myProgressUserId] is set only when the viewer is a member whose own
  /// progress should be shown. It stays null for everyone else.
  Widget _buildChallengeHeaderCard(
    Competition comp,
    bool isExpired, {
    String? myProgressUserId,
  }) {
    final peerVerification =
        comp.defaultVerificationRoute == 'peers' ||
        comp.verificationType == 'peer' ||
        comp.verificationType == 'peers';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppPalette.of(context).card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.of(context).border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          key: PageStorageKey('competition-info-${comp.id}'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: Text(
            'من صفحة ${comp.startPage} إلى ${comp.endPage}',
            style: TextStyle(
              color: AppPalette.of(context).text,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${comp.participantsCount} متنافس · '
                '${isExpired ? 'منتهٍ' : 'نشط'} · الدورة ${comp.cycleNumber}',
                style: TextStyle(
                  color: AppPalette.of(context).accent,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 10),
              CompetitionTimeProgressIndicator(
                key: const ValueKey('competition-time-progress'),
                startDate: comp.startDate,
                endDate: comp.endDate,
              ),
              if (myProgressUserId != null) ...[
                const SizedBox(height: 10),
                CompetitionPagesProgressIndicator(
                  key: const ValueKey('competition-pages-progress'),
                  firestore: _firestore,
                  competition: comp,
                  userId: myProgressUserId,
                ),
              ],
            ],
          ),
          iconColor: AppPalette.of(context).accent,
          collapsedIconColor: AppPalette.of(context).mutedText,
          children: [
            _competitionInfoLine(
              Icons.emoji_events_outlined,
              switch (comp.type) {
                'hifz' => 'منافسة حفظ القرآن الكريم',
                'tadabbur' => 'منافسة تدبر القرآن الكريم',
                _ => 'منافسة تلاوة وقراءة',
              },
            ),
            if (comp.type == 'tadabbur')
              _competitionInfoLine(
                Icons.lightbulb_outline,
                'الإنجاز للصفحات ذات مادة التدبر والأسئلة المؤهلة فقط',
              ),
            _competitionInfoLine(
              Icons.person_outline,
              comp.creatorRole == 'admin'
                  ? 'من إنشاء المشرف'
                  : 'من إنشاء مساعد',
            ),
            if (comp.isWeeklyFriday)
              _competitionInfoLine(
                Icons.autorenew,
                'الدورة الحالية: ${comp.cycleNumber}',
              ),
            _competitionInfoLine(
              Icons.date_range,
              'الفترة: ${_formatDate(comp.startDate)} - ${_formatDate(comp.endDate)}',
            ),
            _competitionInfoLine(
              Icons.verified_user_outlined,
              switch (comp.type) {
                'recitation' => 'التحقق: تلاوة ذاتية',
                'tadabbur' => 'التحقق: أسئلة الدورة ومفاتيحها من الخادم',
                _ =>
                  peerVerification
                      ? 'التحقق: تسميع المتنافسين (تبادلي)'
                      : 'التحقق: مساعد معتمد فقط',
              },
            ),
            FutureBuilder<String?>(
              future: _getUserFullName(comp.creatorId),
              builder: (context, snapshot) => _competitionInfoLine(
                Icons.workspace_premium,
                'منشئ المنافسة: ${snapshot.data ?? 'جاري التحميل…'}',
                color: AppPalette.of(context).yellow,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLeaderboardTab(Competition comp) {
    final user = context.read<AuthProvider>().user;
    return CompetitionLeaderboard(
      key: ValueKey('${comp.id}:${comp.cycleId}'),
      source: _standingsFor(comp),
      currentUserId: user?.uid ?? '',
      currentUserName: user?.username.trim().isNotEmpty == true
          ? user!.username.trim()
          : 'أنت',
      isJoined: user != null && comp.participants.contains(user.uid),
      showQuality: comp.type == 'hifz',
      totalPages: comp.type == 'tadabbur'
          ? (comp.tadabburEligiblePagesCount ??
                (comp.endPage - comp.startPage + 1))
          : comp.endPage - comp.startPage + 1,
    );
  }
}
