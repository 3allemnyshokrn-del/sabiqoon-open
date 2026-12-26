// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../recitation_request_dialog.dart';

/// The sections of the dialog.
extension _RequestSections on _RecitationRequestDialogState {
  Widget _buildExtraControls(int partId) {
    final extraNewCount = _extraNewBoardIdsByPart[partId]?.length ?? 0;
    final extraReviewCount = _extraReviewBoardIdsByPart[partId]?.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 16),
        Text(
          widget.planType == 'reading'
              ? 'التلاوة الإضافية — التطبيق يقترح الصفحات التالية'
              : 'الإضافي الاختياري — التطبيق يقترح الصفحات التالية',
          style: TextStyle(
            color: AppPalette.of(context).violet,
            fontWeight: FontWeight.bold,
            fontSize: 11,
          ),
        ),
        Row(
          children: [
            Text(
              widget.planType == 'reading' ? 'قراءة' : 'جديد',
              style: const TextStyle(fontSize: 11),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: extraNewCount == 0
                  ? null
                  : () => _changeExtraCount(partId, forNew: true, delta: -1),
              icon: const Icon(Icons.remove_circle_outline, size: 18),
            ),
            Text('$extraNewCount'),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  _changeExtraCount(partId, forNew: true, delta: 1),
              icon: const Icon(Icons.add_circle_outline, size: 18),
            ),
            if (widget.planType == 'memorization') ...[
              const SizedBox(width: 12),
              const Text('مراجعة', style: TextStyle(fontSize: 11)),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: extraReviewCount == 0
                    ? null
                    : () => _changeExtraCount(partId, forNew: false, delta: -1),
                icon: const Icon(Icons.remove_circle_outline, size: 18),
              ),
              Text('$extraReviewCount'),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    _changeExtraCount(partId, forNew: false, delta: 1),
                icon: const Icon(Icons.add_circle_outline, size: 18),
              ),
            ],
          ],
        ),
        if (extraNewCount > 0 || extraReviewCount > 0)
          Text(
            widget.planType == 'reading'
                ? 'الصفحات الإضافية هتظهر منفصلة عن ورد اليوم في طلب التسميع.'
                : 'لن تُحسب كإنجاز موثق إلا بعد التسميع والتقييم واعتماد المساعد.',
            style: TextStyle(
              color: AppPalette.of(context).violet,
              fontSize: 10,
            ),
          ),
      ],
    );
  }

  Widget _buildPreparationView() {
    return SizedBox(
      height: 190,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 18),
            const Text(
              'جاري تجهيز مقرر التسميع...',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontFamily: 'Cairo',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'يتم تحميل الصفحات المقررة حسب خطتك',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreparationErrorView() {
    return SizedBox(
      height: 190,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              color: AppPalette.of(context).warning,
              size: 36,
            ),
            const SizedBox(height: 12),
            Text(
              _preparationError ?? 'تعذر تجهيز مقرر التسميع.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _loadPlan,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCollapsibleSection({
    required String id,
    required String title,
    required String summary,
    required bool hasSelections,
    required Widget Function() child,
  }) {
    final expanded = _expandedSections.contains(id);
    final indicatorColor = hasSelections
        ? AppPalette.of(context).success
        : AppPalette.of(context).mutedText;
    final borderColor = hasSelections
        ? AppPalette.of(context).success
        : AppPalette.of(context).border;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: hasSelections
          ? AppPalette.of(context).success.withValues(alpha: 0.08)
          : AppPalette.of(context).cardAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: BorderSide(color: borderColor),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedSections.remove(id);
                } else {
                  _expandedSections.add(id);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: indicatorColor,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: hasSelections
                                ? AppPalette.of(context).success
                                : AppPalette.of(context).mutedText,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        if (summary.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppPalette.of(context).mutedText,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    color: indicatorColor,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: child(),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionLegend() {
    Widget item(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    );

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 4,
      children: [
        item(AppPalette.of(context).success, 'توجد اختيارات'),
        item(AppPalette.of(context).mutedText, 'لا يوجد اختيارات'),
      ],
    );
  }

  Widget _buildPartSelectorSection() {
    final parts = _selectedPartIds.toList()..sort();
    final summary = parts.isEmpty
        ? 'لا توجد أجزاء مختارة'
        : 'الأجزاء المختارة: ${parts.join('، ')}';
    final planParts = _plan?.orderedRouteParts.toSet().toList() ?? <int>[];
    planParts.sort();

    return _buildCollapsibleSection(
      id: 'parts',
      title: 'الأجزاء',
      summary: summary,
      hasSelections: parts.isNotEmpty,
      child: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (planParts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'الأجزاء الموجودة في خطتك: ${planParts.join('، ')}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.of(context).accent,
                  fontSize: 11,
                ),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 8,
            children: List.generate(30, (index) {
              final partId = index + 1;
              final isSelected = _selectedPartIds.contains(partId);
              final hasPlan =
                  _plan?.positions.any(
                    (position) => position.partId == partId,
                  ) ??
                  false;
              return ChoiceChip(
                label: Text(
                  '$partId',
                  style: TextStyle(
                    fontSize: hasPlan ? 14 : 12,
                    fontWeight: hasPlan ? FontWeight.bold : FontWeight.normal,
                    color: isSelected
                        ? AppPalette.of(context).onAccent
                        : (hasPlan ? AppPalette.of(context).accent : null),
                  ),
                ),
                selected: isSelected,
                selectedColor: AppPalette.of(context).accent,
                backgroundColor: hasPlan
                    ? AppPalette.of(context).accent.withValues(alpha: 0.08)
                    : null,
                showCheckmark: false,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                onSelected: (value) {
                  if (value) {
                    setState(() {
                      _selectionCustomized = true;
                      _selectedPartIds.add(partId);
                      _selectedNewBoardIdsByPart[partId] = {};
                      _selectedReviewBoardIdsByPart[partId] = {};
                      _selectedNearReviewBoardIdsByPart[partId] = {};
                      _selectedReinforcementBoardIdsByPart[partId] = {};
                    });
                    _loadBoardsAndSuggest(_plan, partId);
                    return;
                  }
                  setState(() {
                    _selectionCustomized = true;
                    _selectedPartIds.remove(partId);
                    _selectedNewBoardIdsByPart.remove(partId);
                    _selectedReviewBoardIdsByPart.remove(partId);
                    _selectedNearReviewBoardIdsByPart.remove(partId);
                    _selectedReinforcementBoardIdsByPart.remove(partId);
                    _scheduledNewBoardIdsByPart.remove(partId);
                    _scheduledReviewBoardIdsByPart.remove(partId);
                    _extraNewBoardIdsByPart.remove(partId);
                    _extraReviewBoardIdsByPart.remove(partId);
                    _allBoardIdsByPart.remove(partId);
                  });
                },
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildPartCategoryGroup(
    int partId,
    _RecitationBoardCategory category,
  ) {
    final allBoards = _allBoardIdsByPart[partId] ?? const <int>[];
    final selectedBoards = _selectionMap(category)[partId] ?? const <int>{};
    final accent = _categoryAccent(category);
    final isPlanControlled = _plan?.positionForPart(partId) != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${_partName(partId)} • ${selectedBoards.length} مختار',
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontWeight: FontWeight.w600,
                fontSize: 11,
              ),
            ),
          ),
          if (allBoards.isEmpty && _loadingSuggestion)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (allBoards.isEmpty)
            Text(
              'لا توجد صفحات لهذا الجزء',
              style: TextStyle(
                color: AppPalette.of(context).mutedText,
                fontSize: 11,
              ),
            )
          else
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: allBoards.map((boardId) {
                final name =
                    _boardNamesByPart[partId]?[boardId] ?? 'صفحة $boardId';
                return FilterChip(
                  label: Text(name, style: const TextStyle(fontSize: 11)),
                  selected: selectedBoards.contains(boardId),
                  selectedColor: accent.withValues(alpha: 0.12),
                  checkmarkColor: accent,
                  onSelected: isPlanControlled
                      ? null
                      : (selected) => _toggleBoardSelection(
                          category,
                          partId,
                          boardId,
                          selected,
                        ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildBoardCategorySection(_RecitationBoardCategory category) {
    final selection = _selectionMap(category);
    final count = _selectionCount(selection);
    final activeParts = _partsWithSelection(selection);
    final summary = count == 0
        ? 'لا يوجد اختيارات'
        : '$count ${count == 1 ? 'صفحة' : 'صفحات'} • ${activeParts.length == 1 ? 'الجزء' : 'الأجزاء'} ${activeParts.join('، ')}';
    final selectedParts = _selectedPartIds.toList()..sort();

    return _buildCollapsibleSection(
      id: 'category_${category.name}',
      title: _categoryTitle(category),
      summary: summary,
      hasSelections: count > 0,
      child: () => selectedParts.isEmpty
          ? const Text(
              'اختر جزءًا أولًا لعرض الصفحات.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: selectedParts
                  .map((partId) => _buildPartCategoryGroup(partId, category))
                  .toList(),
            ),
    );
  }

  Widget _buildExtraSelectionSection() {
    final extraCount =
        _selectionCount(_extraNewBoardIdsByPart) +
        _selectionCount(_extraReviewBoardIdsByPart);
    final extraParts = <int>{
      ..._partsWithSelection(_extraNewBoardIdsByPart),
      ..._partsWithSelection(_extraReviewBoardIdsByPart),
    }.toList()..sort();
    final summary = extraCount == 0
        ? 'لا توجد صفحات إضافية'
        : '$extraCount ${extraCount == 1 ? 'صفحة إضافية' : 'صفحات إضافية'} • الأجزاء ${extraParts.join('، ')}';
    final selectedParts = _selectedPartIds.toList()..sort();

    return _buildCollapsibleSection(
      id: 'extra',
      title: 'الإضافي',
      summary: summary,
      hasSelections: extraCount > 0,
      child: () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'إضافة اختيارية بعد المقرر الأساسي',
              style: TextStyle(fontSize: 12),
            ),
            subtitle: Text(
              _canRequestExtraSelection
                  ? 'يمكنك إضافة صفحات بعد المقرر الأساسي.'
                  : 'اختر جزءًا من خطتك لإضافة صفحات اختيارية.',
              style: const TextStyle(fontSize: 10),
            ),
            value: _extraSelectionEnabled,
            onChanged:
                _loadingExtraSuggestion ||
                    (!_extraSelectionEnabled && !_canRequestExtraSelection)
                ? null
                : (enabled) {
                    setState(() {
                      _extraSelectionEnabled = enabled;
                      _selectionCustomized = true;
                      if (!enabled) _clearExtraSelections();
                    });
                  },
          ),
          if (_extraSelectionEnabled)
            ...selectedParts
                .where(
                  (partId) =>
                      _plan?.positionForPart(partId) != null &&
                      _canRequestExtraForPart(partId),
                )
                .map(
                  (partId) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _partName(partId),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                        _buildExtraControls(partId),
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildRequestSettingsSection() {
    final summary = _isScheduled
        ? 'موعد مجدول${_selectedDate == null ? '' : ' • ${_selectedDate!.day}/${_selectedDate!.month}/${_selectedDate!.year}'}'
        : 'طلب فوري • صالح $_validityHours ساعة';
    return _buildCollapsibleSection(
      id: 'request_settings',
      title: 'موعد الطلب وخياراته',
      summary: summary,
      hasSelections: false,
      child: () => SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.settings),
          label: Text(_isScheduled ? 'تغيير الموعد' : 'تعديل خيارات الطلب'),
          onPressed: _showAdvancedSettingsDialog,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
        ),
      ),
    );
  }

  Widget _buildRoutingSection() {
    final destinationSummary = _selectedAssistantUid == null
        ? 'نشر عام لجميع المساعدين'
        : (_selectedAssistantName ?? 'مساعد محدد');
    return _buildCollapsibleSection(
      id: 'routing',
      title: 'توجيه الطلب',
      summary: destinationSummary,
      hasSelections: false,
      child: () => DropdownButtonFormField<String?>(
        initialValue: _selectedAssistantUid,
        isExpanded: true,
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('نشر عام (لجميع المساعدين)'),
          ),
          ..._assistantsProfiles.map((profile) {
            final name = (profile['fullName'] as String?)?.trim() ?? '';
            final username = (profile['username'] as String?)?.trim() ?? '';
            final label = username.isEmpty
                ? (name.isEmpty ? 'مساعد' : name)
                : (name.isEmpty ? '@$username' : '$name (@$username)');
            final isOnline =
                profile['isOnline'] == true || profile['status'] == 'online';
            return DropdownMenuItem<String?>(
              value: profile['uid'] as String?,
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isOnline
                          ? AppPalette.of(context).success
                          : AppPalette.of(context).mutedText,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
                ],
              ),
            );
          }),
        ],
        onChanged: (value) {
          setState(() {
            _selectedAssistantUid = value;
            if (value != null) {
              final profile = _assistantsProfiles.firstWhere(
                (item) => item['uid'] == value,
              );
              _selectedAssistantName =
                  profile['fullName'] ?? profile['username'] ?? 'مساعد';
            } else {
              _selectedAssistantName = null;
            }
          });
        },
      ),
    );
  }

  Widget _buildDialogContent() {
    if (_isPreparing) return _buildPreparationView();
    if (_preparationError != null) return _buildPreparationErrorView();

    final categories = (_plan?.planType ?? widget.planType) == 'reading'
        ? const [_RecitationBoardCategory.newBoards]
        : _RecitationBoardCategory.values;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_preparationNotice != null)
            _buildCollapsibleSection(
              id: 'notice',
              title: 'ملاحظة على المقرر',
              summary: _preparationNotice!.length > 58
                  ? '${_preparationNotice!.substring(0, 58)}…'
                  : _preparationNotice!,
              hasSelections: false,
              child: () => Text(
                _preparationNotice!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.of(context).warning,
                  fontSize: 11,
                ),
              ),
            ),
          const Text(
            'اختر الأجزاء والصفحات التي تريد تسميعها',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 8),
          _buildSelectionLegend(),
          const SizedBox(height: 8),
          _buildPartSelectorSection(),
          for (final category in categories)
            _buildBoardCategorySection(category),
          if (_plan != null && _plan!.positions.isNotEmpty)
            _buildExtraSelectionSection(),
          _buildRequestSettingsSection(),
          _buildRoutingSection(),
          if (_isSubmitting)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(minHeight: 3),
            ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton() {
    return ElevatedButton(
      onPressed: _isSubmitting || _isPreparing || _preparationError != null
          ? null
          : _submit,
      style: ElevatedButton.styleFrom(minimumSize: const Size(0, 46)),
      child: Text(
        _selectedAssistantUid == null
            ? 'نشر طلب تسميع'
            : 'إشعار $_selectedAssistantName',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildCompactDialog() {
    return Dialog.fullscreen(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppPalette.of(context).border),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                  const Expanded(
                    child: Text(
                      'طلب تسميع جديد',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(child: _buildDialogContent()),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                border: Border(
                  top: BorderSide(color: AppPalette.of(context).border),
                ),
              ),
              child: Row(
                children: [
                  Expanded(child: _buildSubmitButton()),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
