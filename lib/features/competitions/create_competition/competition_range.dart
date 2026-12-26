// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

part of '../create_competition_screen.dart';

/// Choosing the range of pages.
extension _CompetitionRange on _CreateCompetitionScreenState {
  String _toEngNum(String input) {
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    const english = '0123456789';
    String res = input;
    for (int i = 0; i < arabic.length; i++) {
      res = res.replaceAll(arabic[i], english[i]);
    }
    return res;
  }

  /// يقرأ الحقل النصي بعد تحويل الأرقام الهندية وإزالة المسافات.
  int? _parseManualPage(TextEditingController controller) {
    final text = _toEngNum(controller.text).trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  /// المصدر الوحيد المعتمد للنطاق: يُستخدم للمعاينة وحالة الزر وللإرسال.
  /// يُعيد null طالما لم يتم اختيار وضع صالح بمدخلات صالحة — دون أي قيمة احتياطية.
  ({int start, int end})? get _effectiveRange {
    if (_rangeMode == _RangeMode.wholeJuz) {
      final juz = _selectedJuz;
      if (juz == null || juz < 1 || juz > 30) return null;
      final start = juzToPage(juz);
      final end = juz >= 30 ? 604 : juzToPage(juz + 1) - 1;
      return (start: start, end: end);
    }
    if (_rangeMode == _RangeMode.wholeJuzRange) {
      final firstJuz = _selectedJuz;
      final lastJuz = _selectedJuzEnd;
      if (firstJuz == null ||
          lastJuz == null ||
          firstJuz < 1 ||
          lastJuz > 30 ||
          firstJuz > lastJuz) {
        return null;
      }
      final start = juzToPage(firstJuz);
      final end = lastJuz >= 30 ? 604 : juzToPage(lastJuz + 1) - 1;
      return (start: start, end: end);
    }
    if (_rangeMode == _RangeMode.manualPages) {
      final start = _parseManualPage(_startPageCtrl);
      final end = _parseManualPage(_endPageCtrl);
      if (start == null || end == null) return null;
      if (start < 1 || start > 604 || end < 1 || end > 604) return null;
      if (start > end) return null; // صفحة واحدة (start == end) مسموحة.
      return (start: start, end: end);
    }
    return null;
  }

  /// إشارة نصية مساعدة في وضع «صفحات مخصصة» تفرّق بين الحقل الفارغ والمدخل
  /// الصالح وبين النطاق المعكوس (يُعرض تحتها تنبيه واضح).
  String? _manualHint({required bool reversed}) {
    if (_rangeMode != _RangeMode.manualPages) return null;
    final startText = _toEngNum(_startPageCtrl.text).trim();
    final endText = _toEngNum(_endPageCtrl.text).trim();
    if (startText.isEmpty || endText.isEmpty) {
      return 'أدخل رقمي الصفحة (من 1 إلى 604) لمعرفة النطاق';
    }
    final start = int.tryParse(startText);
    final end = int.tryParse(endText);
    if (start == null || end == null) {
      return 'الرجاء إدخال أرقام صحيحة فقط';
    }
    if (start < 1 || start > 604 || end < 1 || end > 604) {
      return 'رقم الصفحة يجب أن يكون بين 1 و 604';
    }
    if (reversed) {
      return 'صفحة البداية أكبر من صفحة النهاية — يرجى تصحيح النطاق';
    }
    return null;
  }

  bool get _manualRangeReversed {
    if (_rangeMode != _RangeMode.manualPages) return false;
    final start = _parseManualPage(_startPageCtrl);
    final end = _parseManualPage(_endPageCtrl);
    if (start == null || end == null) return false;
    if (start < 1 || start > 604 || end < 1 || end > 604) return false;
    return start > end;
  }

  /// عند مغادرة أي وضع تُصفَّر مدخلاته حتى لا تنتقل قيمه إلى الوضع الآخر.
  void _changeRangeMode(_RangeMode? mode) {
    if (_rangeMode == mode) return;
    setState(() {
      _rangeMode = mode;
      _selectedJuz = null;
      _selectedJuzEnd = null;
      _startPageCtrl.clear();
      _endPageCtrl.clear();
    });
  }

  Widget _buildModeChip({
    required _RangeMode mode,
    required String label,
    required bool selected,
  }) {
    return ChoiceChip(
      key: Key('range_mode_${mode.name}'),
      label: Text(
        label,
        style: TextStyle(
          color: selected
              ? AppPalette.of(context).accent
              : AppPalette.of(context).mutedText,
          fontFamily: 'Cairo',
          fontSize: 12,
        ),
      ),
      selected: selected,
      onSelected: (_) => _changeRangeMode(selected ? null : mode),
      backgroundColor: AppPalette.of(context).card,
      selectedColor: AppPalette.of(context).accent.withValues(alpha: 0.12),
      showCheckmark: false,
      side: BorderSide(
        color: AppPalette.of(context).accent.withValues(alpha: 0.4),
      ),
    );
  }

  Widget _buildRangeModeSelector() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'مقرر المنافسة',
            style: TextStyle(
              color: AppPalette.of(context).text,
              fontWeight: FontWeight.bold,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _rangeMode == null
                ? 'لم يتم اختيار نطاق المنافسة بعد'
                : _rangeMode == _RangeMode.wholeJuz
                ? 'النطاق من جزء كامل (يُحتسب تلقائياً)'
                : 'النطاق من صفحات مخصصة',
            style: TextStyle(
              color: AppPalette.of(context).mutedText,
              fontSize: 11,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              _buildModeChip(
                mode: _RangeMode.wholeJuz,
                label: 'جزء كامل',
                selected: _rangeMode == _RangeMode.wholeJuz,
              ),
              _buildModeChip(
                mode: _RangeMode.wholeJuzRange,
                label: 'من جزء إلى جزء',
                selected: _rangeMode == _RangeMode.wholeJuzRange,
              ),
              _buildModeChip(
                mode: _RangeMode.manualPages,
                label: 'صفحات مخصصة',
                selected: _rangeMode == _RangeMode.manualPages,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWholeJuzFields() {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DropdownButtonFormField<int>(
        key: const Key('juz_dropdown'),
        initialValue: _selectedJuz,
        dropdownColor: AppPalette.of(context).card,
        style: TextStyle(
          color: AppPalette.of(context).text,
          fontFamily: 'Cairo',
        ),
        decoration: InputDecoration(
          labelText: 'الجزء (من 1 إلى 30)',
          labelStyle: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
          ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(
              color: AppPalette.of(context).accent.withValues(alpha: 0.5),
            ),
          ),
          border: const OutlineInputBorder(),
        ),
        hint: Text(
          'اختر الجزء',
          style: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
          ),
        ),
        items: [
          for (var juz = 1; juz <= 30; juz++)
            DropdownMenuItem<int>(value: juz, child: Text('الجزء $juz')),
        ],
        onChanged: (val) => setState(() => _selectedJuz = val),
      ),
    );
  }

  Widget _buildWholeJuzRangeFields() {
    Widget juzSelector({
      required Key key,
      required String label,
      required String hint,
      required int? value,
      required int firstOption,
      required ValueChanged<int?> onChanged,
    }) {
      return DropdownButtonFormField<int>(
        key: key,
        initialValue: value,
        dropdownColor: AppPalette.of(context).card,
        style: TextStyle(
          color: AppPalette.of(context).text,
          fontFamily: 'Cairo',
        ),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
          ),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(
              color: AppPalette.of(context).accent.withValues(alpha: 0.5),
            ),
          ),
          border: const OutlineInputBorder(),
        ),
        hint: Text(
          hint,
          style: TextStyle(
            color: AppPalette.of(context).mutedText,
            fontFamily: 'Cairo',
          ),
        ),
        items: [
          for (var juz = firstOption; juz <= 30; juz++)
            DropdownMenuItem<int>(value: juz, child: Text('الجزء $juz')),
        ],
        onChanged: onChanged,
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          juzSelector(
            key: const Key('juz_range_start_dropdown'),
            label: 'من الجزء',
            hint: 'اختر البداية',
            value: _selectedJuz,
            firstOption: 1,
            onChanged: (value) => setState(() {
              _selectedJuz = value;
              if (value == null || (_selectedJuzEnd ?? 0) < value) {
                _selectedJuzEnd = null;
              }
            }),
          ),
          const SizedBox(height: 12),
          juzSelector(
            key: const Key('juz_range_end_dropdown'),
            label: 'إلى الجزء',
            hint: _selectedJuz == null ? 'اختر البداية أولاً' : 'اختر النهاية',
            value: _selectedJuzEnd,
            firstOption: _selectedJuz ?? 30,
            onChanged: (value) => setState(() => _selectedJuzEnd = value),
          ),
        ],
      ),
    );
  }

  Widget _buildManualPageField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.number,
      onChanged: (_) => setState(() {}),
      style: TextStyle(color: AppPalette.of(context).text, fontFamily: 'Cairo'),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: AppPalette.of(context).mutedText,
          fontFamily: 'Cairo',
        ),
        hintText: 'مثال: 182',
        hintStyle: TextStyle(
          color: AppPalette.of(context).border,
          fontFamily: 'Cairo',
          fontSize: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(
            color: AppPalette.of(context).accent.withValues(alpha: 0.5),
          ),
        ),
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _buildManualFields() {
    final reversed = _manualRangeReversed;
    final hint = _manualHint(reversed: reversed);
    final startField = _buildManualPageField(
      fieldKey: const Key('start_page_field'),
      controller: _startPageCtrl,
      label: 'صفحة البداية (من)',
    );
    final endField = _buildManualPageField(
      fieldKey: const Key('end_page_field'),
      controller: _endPageCtrl,
      label: 'صفحة النهاية (إلى)',
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 420) {
                return Column(
                  children: [startField, const SizedBox(height: 12), endField],
                );
              }
              return Row(
                children: [
                  Expanded(child: startField),
                  const SizedBox(width: 16),
                  Expanded(child: endField),
                ],
              );
            },
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Semantics(
              label: hint,
              child: Text(
                hint,
                key: const Key('manual_range_hint'),
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: reversed
                      ? AppPalette.of(context).warning
                      : AppPalette.of(context).mutedText,
                  fontSize: 12,
                  fontFamily: 'Cairo',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// ملخّص النطاق قرب زر الإنشاء: البداية، النهاية، وعدد الصفحات الشامل،
  /// بنص عربي مقروء وموسوم Semantics لدعم قارئ الشاشة.
  Widget _buildRangeSummary() {
    final range = _effectiveRange;
    final count = range == null ? 0 : range.end - range.start + 1;
    final label = range == null
        ? 'لم يتم اختيار نطاق المنافسة بعد'
        : 'نطاق المنافسة من الصفحة ${range.start} إلى الصفحة ${range.end}، '
              '${count == 1 ? 'صفحة واحدة' : '$count صفحة'}';
    return Semantics(
      label: label,
      child: Container(
        key: const Key('range_summary'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppPalette.of(context).accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppPalette.of(context).border),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Text(
            label,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: AppPalette.of(context).accent,
              fontFamily: 'Cairo',
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }
}
