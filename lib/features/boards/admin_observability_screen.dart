import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';
import 'package:flutter/services.dart';

class AdminObservabilityScreen extends StatefulWidget {
  const AdminObservabilityScreen({super.key});

  @override
  State<AdminObservabilityScreen> createState() =>
      _AdminObservabilityScreenState();
}

class _AdminObservabilityScreenState extends State<AdminObservabilityScreen> {
  static const _pageSize = 50;

  final List<_ClientIncident> _incidents = [];
  Map<String, dynamic>? _cursor;
  bool _loading = false;
  bool _hasMore = true;
  String? _errorMessage;
  String _platformFilter = 'all';
  String _severityFilter = 'all';

  List<_ClientIncident> get _visibleIncidents => _incidents.where((incident) {
    final platformMatches =
        _platformFilter == 'all' || incident.platform == _platformFilter;
    final severityMatches =
        _severityFilter == 'all' || incident.severity == _severityFilter;
    return platformMatches && severityMatches;
  }).toList();

  Future<void> _load({bool refresh = false}) async {
    if (_loading || (!refresh && !_hasMore)) return;
    setState(() {
      _loading = true;
      _errorMessage = null;
      if (refresh) {
        _incidents.clear();
        _cursor = null;
        _hasMore = true;
      }
    });

    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable(
            'getRecentClientIncidents',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 12)),
          )
          .call<Map<String, dynamic>>({
            'limit': _pageSize,
            if (_cursor != null) 'cursor': _cursor,
          });
      final data = response.data;
      final items = data['items'];
      if (items is! List) {
        throw const FormatException('قائمة الأحداث غير صالحة.');
      }

      final loaded = items
          .whereType<Map>()
          .map(
            (item) => _ClientIncident.fromMap(Map<String, dynamic>.from(item)),
          )
          .toList();
      final nextCursor = data['nextCursor'];
      if (nextCursor is Map) {
        _cursor = Map<String, dynamic>.from(nextCursor);
      } else {
        _cursor = null;
      }

      if (!mounted) return;
      setState(() {
        _incidents.addAll(loaded);
        _hasMore = _cursor != null && loaded.isNotEmpty;
        _loading = false;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = switch (error.code) {
          'unauthenticated' => 'سجّل الدخول بحساب المدير لعرض البلاغات.',
          'permission-denied' =>
            'تعذر التحقق من التطبيق أو الحساب. لا يمكن عرض البلاغات.',
          'unavailable' ||
          'deadline-exceeded' => 'تعذر الاتصال بخدمة المراقبة. حاول مرة أخرى.',
          _ => 'تعذر تحميل تقارير الأعطال حاليًا.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'تعذر قراءة بيانات المراقبة. حاول تحديث الصفحة.';
      });
    }
  }

  Future<void> _copyIncident(_ClientIncident incident) async {
    final text = StringBuffer()
      ..writeln('رقم المشكلة: ${incident.fingerprint}')
      ..writeln('المنصة: ${incident.platformLabel}')
      ..writeln('الإصدار: ${incident.release}')
      ..writeln('الميزة: ${incident.featureLabel}')
      ..writeln('النوع: ${incident.errorType}')
      ..writeln('الوقت: ${incident.createdAt.toLocal()}')
      ..writeln('الملخص: ${incident.summary}');
    if (incident.safeStack.isNotEmpty) {
      text
        ..writeln()
        ..writeln(incident.safeStack);
    }
    await Clipboard.setData(ClipboardData(text: text.toString()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('نُسخت تفاصيل المشكلة المنقحة.')),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleIncidents;
    return Scaffold(
      appBar: AppBar(
        title: const Text('مراقبة صحة التطبيق'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : () => _load(refresh: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(refresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            _buildInfoCard(),
            const SizedBox(height: 12),
            _buildFilters(),
            const SizedBox(height: 8),
            if (_errorMessage != null) _buildErrorCard(),
            if (_incidents.isEmpty && _loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_incidents.isEmpty && _errorMessage == null)
              _buildEmptyState()
            else if (visible.isEmpty)
              _buildNoMatchesState()
            else ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'المعروض ${visible.length} من ${_incidents.length} بلاغًا محمّلًا',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: AppPalette.of(context).mutedText),
                ),
              ),
              ...visible.map(_buildIncidentCard),
            ],
            if (_loading && _incidents.isNotEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (!_loading && _hasMore && _incidents.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                  onPressed: () => _load(),
                  icon: const Icon(Icons.expand_more),
                  label: const Text('تحميل الأقدم'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard() => Card.outlined(
    color: AppPalette.of(context).accent.withValues(alpha: .12),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: AppPalette.of(context).border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: EdgeInsets.all(15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.security_outlined, color: AppPalette.of(context).accent),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'يعرض هذا القسم تقارير الأعطال التي وصلت من الإصدارات المجهزة للمراقبة خلال آخر 30 يومًا. تُحجب رسائل المستخدمين والبيانات الخاصة، لذلك قد لا يظهر كل عطل أو كل جهاز متأثر.',
              textDirection: TextDirection.rtl,
              style: TextStyle(height: 1.45),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildFilters() => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    children: [
      _filterDropdown(
        value: _platformFilter,
        label: 'المنصة',
        values: const {
          'all': 'كل المنصات',
          'web': 'الويب',
          'android': 'أندرويد',
          'ios': 'آيفون',
        },
        onChanged: (value) => setState(() => _platformFilter = value),
      ),
      _filterDropdown(
        value: _severityFilter,
        label: 'الخطورة',
        values: const {
          'all': 'كل الدرجات',
          'fatal': 'توقف حرج',
          'error': 'خطأ',
          'nonfatal': 'خطأ غير موقف',
        },
        onChanged: (value) => setState(() => _severityFilter = value),
      ),
    ],
  );

  Widget _filterDropdown({
    required String value,
    required String label,
    required Map<String, String> values,
    required ValueChanged<String> onChanged,
  }) => DropdownButton<String>(
    value: value,
    underline: const SizedBox.shrink(),
    borderRadius: BorderRadius.circular(12),
    items: values.entries
        .map(
          (entry) => DropdownMenuItem(
            value: entry.key,
            child: Text('$label: ${entry.value}'),
          ),
        )
        .toList(),
    onChanged: (next) {
      if (next != null) onChanged(next);
    },
  );

  Widget _buildErrorCard() => Card.outlined(
    color: AppPalette.of(context).danger.withValues(alpha: .12),
    child: ListTile(
      leading: Icon(Icons.cloud_off_outlined, color: AppPalette.of(context).warning),
      title: Text(_errorMessage!, textDirection: TextDirection.rtl),
      trailing: IconButton(
        tooltip: 'إعادة المحاولة',
        onPressed: _loading ? null : () => _load(refresh: _incidents.isEmpty),
        icon: const Icon(Icons.refresh),
      ),
    ),
  );

  Widget _buildEmptyState() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 42),
    child: Column(
      children: [
        Icon(
          Icons.health_and_safety_outlined,
          size: 48,
          color: AppPalette.of(context).accent,
        ),
        const SizedBox(height: 12),
        const Text('لا توجد بلاغات أعطال مسجلة في الفترة الحالية.'),
      ],
    ),
  );

  Widget _buildNoMatchesState() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 36),
    child: Center(child: Text('لا توجد نتائج تطابق خيارات التصفية.')),
  );

  Widget _buildIncidentCard(_ClientIncident incident) {
    final palette = AppPalette.of(context);
    final color = switch (incident.severity) {
      'fatal' => palette.danger,
      'error' => palette.warning,
      _ => palette.mutedText,
    };
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: palette.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(
            incident.severity == 'fatal' ? Icons.error : Icons.warning_amber,
            color: color,
          ),
        ),
        title: Text(
          '${incident.featureLabel} • ${incident.errorType}',
          textDirection: TextDirection.rtl,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            '${incident.platformLabel} • ${incident.release} • ${_formatDate(incident.createdAt)}',
            textDirection: TextDirection.rtl,
            style: TextStyle(fontSize: 11, color: palette.mutedText),
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Text('معرّف المجموعة: ${incident.fingerprint}'),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: Text('الملخص: ${incident.summary}'),
          ),
          if (incident.safeStack.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.cardAlt,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                incident.safeStack,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
              ),
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _copyIncident(incident),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('نسخ التفاصيل المنقحة'),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    final date =
        '${local.year}/${local.month.toString().padLeft(2, '0')}/'
        '${local.day.toString().padLeft(2, '0')}';
    final time =
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date $time';
  }
}

class _ClientIncident {
  const _ClientIncident({
    required this.fingerprint,
    required this.platform,
    required this.release,
    required this.featureCode,
    required this.severity,
    required this.errorType,
    required this.summary,
    required this.safeStack,
    required this.createdAt,
  });

  final String fingerprint;
  final String platform;
  final String release;
  final String featureCode;
  final String severity;
  final String errorType;
  final String summary;
  final String safeStack;
  final DateTime createdAt;

  String get platformLabel => switch (platform) {
    'web' => 'الويب',
    'android' => 'أندرويد',
    'ios' => 'آيفون',
    _ => 'غير معروف',
  };

  String get featureLabel => switch (featureCode) {
    'bootstrap' => 'بدء التطبيق',
    'auth' => 'الدخول',
    'mushaf' => 'المصحف',
    'recitation' => 'التسميع',
    'competition' => 'المنافسات',
    'study_plan' => 'الخطط',
    'ai' => 'الذكاء الاصطناعي',
    'notifications' => 'الإشعارات',
    'settings' => 'الإعدادات',
    'sharing' => 'المشاركة',
    _ => 'ميزة عامة',
  };

  factory _ClientIncident.fromMap(Map<String, dynamic> data) {
    final createdAt = DateTime.tryParse(data['createdAt'] as String? ?? '');
    return _ClientIncident(
      fingerprint: data['fingerprint'] as String? ?? 'unknown',
      platform: data['platform'] as String? ?? 'web',
      release: data['release'] as String? ?? 'unknown',
      featureCode: data['featureCode'] as String? ?? 'unknown',
      severity: data['severity'] as String? ?? 'error',
      errorType: data['errorType'] as String? ?? 'UnknownError',
      summary:
          data['sanitizedSummary'] as String? ?? 'message omitted for privacy',
      safeStack: data['safeStack'] as String? ?? '',
      createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}
