part of '../competitions_screen.dart';

class _ResponsiveCompetitionHeader extends StatelessWidget {
  final Competition comp;
  final bool isCompleted;
  final bool isExpanded;
  final bool isJoined;
  final Stream<bool>? personalCompletionStream;
  final bool isJoiningCompetition;
  final VoidCallback onReactivate;
  final VoidCallback onJoin;

  const _ResponsiveCompetitionHeader({
    required this.comp,
    required this.isCompleted,
    required this.isExpanded,
    required this.isJoined,
    required this.personalCompletionStream,
    required this.isJoiningCompetition,
    required this.onReactivate,
    required this.onJoin,
  });

  Widget _badge({
    required Widget child,
    required Color color,
    required Color borderColor,
    EdgeInsets margin = EdgeInsets.zero,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: borderColor, width: 0.5),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canReactivate = comp.canBeManuallyReactivatedBy(
      actorUid: auth.user?.uid,
      isAdmin: auth.isAdmin,
    );
    final typeBadge = _badge(
      color: switch (comp.type) {
        'hifz' => AppPalette.of(context).info.withValues(alpha: 0.12),
        'tadabbur' => AppPalette.of(context).violet.withValues(alpha: 0.12),
        _ => AppPalette.of(context).warning.withValues(alpha: 0.12),
      },
      borderColor: switch (comp.type) {
        'hifz' => AppPalette.of(context).info,
        'tadabbur' => AppPalette.of(context).violet,
        _ => AppPalette.of(context).warning,
      },
      margin: const EdgeInsets.only(left: 8),
      child: Text(
        switch (comp.type) {
          'hifz' => 'حفظ 📖',
          'tadabbur' => 'تدبر 💡',
          _ => 'تلاوة 🎙️',
        },
        style: TextStyle(
          color: switch (comp.type) {
            'hifz' => AppPalette.of(context).info,
            'tadabbur' => AppPalette.of(context).violet,
            _ => AppPalette.of(context).warning,
          },
          fontSize: 10,
          fontWeight: FontWeight.bold,
          fontFamily: 'Cairo',
        ),
      ),
    );

    final creatorIsAdmin = comp.creatorRole == 'admin';
    final creatorLabel = creatorIsAdmin ? 'من إنشاء المشرف' : 'من إنشاء مساعد';
    final creatorBadge = Tooltip(
      message: creatorLabel,
      child: _badge(
        color: creatorIsAdmin
            ? AppPalette.of(context).yellow.withValues(alpha: 0.12)
            : AppPalette.of(context).info.withValues(alpha: 0.12),
        borderColor: creatorIsAdmin
            ? AppPalette.of(context).yellow.withValues(alpha: 0.7)
            : AppPalette.of(context).info.withValues(alpha: 0.7),
        margin: const EdgeInsets.only(left: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              creatorIsAdmin ? Icons.shield_outlined : Icons.person_outline,
              size: 11,
              color: creatorIsAdmin
                  ? AppPalette.of(context).yellow
                  : AppPalette.of(context).info,
              semanticLabel: creatorLabel,
            ),
            const SizedBox(width: 3),
            Text(
              creatorLabel,
              style: TextStyle(
                color: creatorIsAdmin
                    ? AppPalette.of(context).yellow
                    : AppPalette.of(context).info,
                fontSize: 9,
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
          ],
        ),
      ),
    );

    final competitionTitle = comp.displayTitle.trim();
    final displayTitle = competitionTitle.isNotEmpty
        ? competitionTitle
        : 'منافسة من ص ${comp.startPage} إلى ص ${comp.endPage}';
    final title = Text(
      displayTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: displayTitle,
      style: TextStyle(
        color: AppPalette.of(context).text,
        fontSize: 14,
        fontWeight: FontWeight.bold,
        fontFamily: 'Cairo',
      ),
    );

    final durationBadge = _badge(
      color: AppPalette.of(context).accent.withValues(alpha: 0.12),
      borderColor: AppPalette.of(context).accent.withValues(alpha: 0.3),
      child: Text(
        '${comp.durationDays} يوم',
        style: TextStyle(
          color: AppPalette.of(context).accent,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          fontFamily: 'Cairo',
        ),
      ),
    );

    final cycleBadge = comp.isWeeklyFriday
        ? _badge(
            color: AppPalette.of(context).info.withValues(alpha: 0.12),
            borderColor: AppPalette.of(context).info.withValues(alpha: 0.3),
            child: Text(
              'الدورة ${comp.cycleNumber}',
              style: TextStyle(
                color: AppPalette.of(context).info,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
          )
        : null;

    final statusBadge = _badge(
      color: isCompleted
          ? AppPalette.of(context).danger.withValues(alpha: 0.12)
          : AppPalette.of(context).success.withValues(alpha: 0.12),
      borderColor: isCompleted
          ? AppPalette.of(context).danger
          : AppPalette.of(context).success,
      child: Text(
        isCompleted ? 'منتهي 🔴' : 'نشط 🟢',
        style: TextStyle(
          color: isCompleted
              ? AppPalette.of(context).danger
              : AppPalette.of(context).success,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          fontFamily: 'Cairo',
        ),
      ),
    );

    final completionBadge = isJoined && personalCompletionStream != null
        ? StreamBuilder<bool>(
            stream: personalCompletionStream,
            builder: (context, snap) {
              if (snap.data != true) return const SizedBox.shrink();
              return _badge(
                color: AppPalette.of(context).yellow.withValues(alpha: 0.12),
                borderColor: AppPalette.of(
                  context,
                ).yellow.withValues(alpha: 0.55),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('🏅', style: TextStyle(fontSize: 11)),
                    SizedBox(width: 3),
                    Text(
                      'تم الإنجاز',
                      style: TextStyle(
                        color: AppPalette.of(context).yellow,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ],
                ),
              );
            },
          )
        : null;

    final actionButton = isCompleted
        ? canReactivate
              ? ElevatedButton(
                  onPressed: onReactivate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPalette.of(context).info,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 0,
                    ),
                    minimumSize: const Size(0, 26),
                  ),
                  child: Text(
                    'إعادة تفعيل',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppPalette.of(context).onAccent,
                      fontFamily: 'Cairo',
                    ),
                  ),
                )
              : null
        : !isJoined
        ? ElevatedButton(
            onPressed: isJoiningCompetition ? null : onJoin,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppPalette.of(context).accent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              minimumSize: const Size(0, 26),
            ),
            child: Text(
              'انضمام',
              style: TextStyle(
                fontSize: 10,
                color: AppPalette.of(context).onAccent,
                fontFamily: 'Cairo',
              ),
            ),
          )
        : null;

    final leadingBadges = <Widget>[typeBadge, ?completionBadge, creatorBadge];
    final trailingBadges = <Widget>[
      durationBadge,
      ?cycleBadge,
      statusBadge,
      ?actionButton,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 560;
        final expandIcon = Icon(
          isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
          color: AppPalette.of(context).mutedText,
          semanticLabel: isExpanded
              ? 'طي تفاصيل المنافسة'
              : 'عرض تفاصيل المنافسة',
        );
        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 6),
                  expandIcon,
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.start,
                children: [...leadingBadges, ...trailingBadges],
              ),
            ],
          );
        }
        return Row(
          children: [
            ...leadingBadges,
            Expanded(child: title),
            ...trailingBadges,
            const SizedBox(width: 4),
            expandIcon,
          ],
        );
      },
    );
  }
}
