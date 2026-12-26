import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_palette.dart';

import '../../core/services/secure_ai_service.dart';
import '../../core/ui/app_notice.dart';

class AdminAdvancedAiStatsScreen extends StatelessWidget {
  const AdminAdvancedAiStatsScreen({super.key});

  static const Duration _lookback = Duration(days: 30);
  static const int _maxRequests = 500;

  Future<void> _resetStats(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إعادة تعيين الإحصائيات'),
        content: const Text(
          'سيبدأ عرض المؤشرات من جديد. ستنتهي السجلات السابقة تلقائيًا بعد 30 يومًا.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).danger),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    try {
      await SecureAiService.resetAiGatewayMetrics();
      if (context.mounted) {
        AppNotice.show(context,
          const SnackBar(content: Text('تمت إعادة تعيين الإحصائيات')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        AppNotice.show(context,
          SnackBar(content: Text('تعذر إعادة تعيين الإحصائيات: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'مراقبة بوابة الذكاء الاصطناعي',
          style: TextStyle(fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'إعادة تعيين الإحصائيات',
            icon: const Icon(Icons.delete_sweep),
            onPressed: () => _resetStats(context),
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('ai_gateway_stats_control')
            .doc('current')
            .snapshots(),
        builder: (context, controlSnapshot) {
          if (controlSnapshot.hasError) {
            return const Center(child: Text('حدث خطأ أثناء تحميل البيانات.'));
          }
          if (controlSnapshot.connectionState == ConnectionState.waiting) {
            return Center(
              child: CircularProgressIndicator(color: AppPalette.of(context).accent),
            );
          }

          final resetAt = controlSnapshot.data?.data()?['resetAt'];
          final lookbackStart = DateTime.now().subtract(_lookback);
          final resetStart = resetAt is Timestamp ? resetAt.toDate() : null;
          final start = resetStart != null && resetStart.isAfter(lookbackStart)
              ? resetStart
              : lookbackStart;
          final eventsQuery = FirebaseFirestore.instance
              .collection('ai_gateway_events')
              .where('createdAt', isGreaterThan: Timestamp.fromDate(start))
              .orderBy('createdAt', descending: true)
              .limit(_maxRequests);

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: eventsQuery.snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Center(
                  child: CircularProgressIndicator(color: AppPalette.of(context).accent),
                );
              }
              if (snapshot.hasError) {
                return const Center(
                  child: Text('تعذر قراءة إحصائيات بوابة الذكاء الاصطناعي.'),
                );
              }
              return _buildMetrics(context, snapshot.data?.docs ?? const []);
            },
          );
        },
      ),
    );
  }

  Widget _buildMetrics(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) {
    final palette = AppPalette.of(context);
    var succeededRequests = 0;
    var failedRequests = 0;
    var referredRequests = 0;
    var fallbackRequests = 0;
    var attemptsCount = 0;
    var configuredSkips = 0;
    final requestDurations = <int>[];
    final operationMetrics = <String, _OperationMetrics>{};
    final modelMetrics = <String, _ModelMetrics>{};
    final errorCounts = <String, int>{};
    final skippedCounts = <String, int>{};
    final responseKindCounts = <String, int>{};
    final referralReasonCounts = <String, int>{};
    final finalProviderCounts = <String, int>{};

    for (final document in documents) {
      final data = document.data();
      final operation = (data['operation'] ?? 'unknown').toString();
      final operationMetric = operationMetrics.putIfAbsent(
        operation,
        _OperationMetrics.new,
      );
      operationMetric.requests++;
      final responseKind = data['responseKind'];
      if (responseKind is String && responseKind.isNotEmpty) {
        responseKindCounts[responseKind] =
            (responseKindCounts[responseKind] ?? 0) + 1;
      }
      final referralReason = data['referralReason'];
      if (referralReason is String && referralReason.isNotEmpty) {
        referralReasonCounts[referralReason] =
            (referralReasonCounts[referralReason] ?? 0) + 1;
      }
      final finalProvider = data['finalProvider'];
      if (finalProvider is String && finalProvider.isNotEmpty) {
        finalProviderCounts[finalProvider] =
            (finalProviderCounts[finalProvider] ?? 0) + 1;
      }
      switch (data['outcome']) {
        case 'success':
          succeededRequests++;
          operationMetric.successes++;
          break;
        case 'failure':
          failedRequests++;
          operationMetric.failures++;
          break;
        case 'referral':
          referredRequests++;
          operationMetric.referrals++;
          break;
      }
      if (data['fallbackUsed'] == true) fallbackRequests++;
      final requestDuration = _number(data['durationMs']);
      if (requestDuration != null) {
        requestDurations.add(requestDuration);
        operationMetric.durations.add(requestDuration);
      }

      final attempts = data['attempts'];
      if (attempts is List) {
        for (final rawAttempt in attempts) {
          if (rawAttempt is! Map) continue;
          final attempt = Map<String, dynamic>.from(rawAttempt);
          final provider = (attempt['provider'] ?? 'غير معروف').toString();
          final source = (attempt['keySource'] ?? 'app').toString();
          final model = (attempt['model'] ?? 'نموذج غير محدد').toString();
          final key = '$source|$provider|$model';
          final metrics = modelMetrics.putIfAbsent(
            key,
            () => _ModelMetrics(provider: provider, source: source, model: model),
          );
          metrics.attempts++;
          attemptsCount++;
          final duration = _number(attempt['durationMs']);
          if (duration != null) metrics.durations.add(duration);
          if (attempt['outcome'] == 'success') {
            metrics.successes++;
          } else {
            metrics.failures++;
            final category = (attempt['errorCategory'] ?? 'provider_http_error')
                .toString();
            errorCounts[category] = (errorCounts[category] ?? 0) + 1;
          }
        }
      }

      final skippedProviders = data['skippedProviders'];
      if (skippedProviders is List) {
        for (final rawSkip in skippedProviders) {
          if (rawSkip is! Map) continue;
          final skip = Map<String, dynamic>.from(rawSkip);
          final provider = (skip['provider'] ?? 'غير معروف').toString();
          final reason = (skip['reason'] ?? 'غير محدد').toString();
          final key = '$provider|$reason';
          skippedCounts[key] = (skippedCounts[key] ?? 0) + 1;
          if (reason == 'not_configured') configuredSkips++;
        }
      }
    }

    requestDurations.sort();
    final averageDuration = requestDurations.isEmpty
        ? 0
        : (requestDurations.reduce((left, right) => left + right) /
                  requestDurations.length)
              .round();
    final p95Duration = requestDurations.isEmpty
        ? 0
        : requestDurations[((requestDurations.length - 1) * 0.95).ceil()];
    final sortedModels = modelMetrics.values.toList()
      ..sort((left, right) => right.attempts.compareTo(left.attempts));
    final sortedOperations = operationMetrics.entries.toList()
      ..sort((left, right) => right.value.requests.compareTo(left.value.requests));
    final sortedErrors = errorCounts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final sortedSkips = skippedCounts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final sortedResponseKinds = responseKindCounts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final sortedReferralReasons = referralReasonCounts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final sortedFinalProviders = finalProviderCounts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    final requestCount = documents.length;
    final failureRate = requestCount == 0
        ? 0.0
        : failedRequests / requestCount;
    final fallbackRate = requestCount == 0
        ? 0.0
        : fallbackRequests / requestCount;
    final latestCreatedAt = documents.isEmpty
        ? null
        : documents.first.data()['createdAt'];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'آخر ${documents.length} طلب خلال 30 يومًا (بحد أقصى $_maxRequests طلب).',
          style: TextStyle(color: palette.mutedText, fontSize: 13),
          textAlign: TextAlign.center,
        ),
        if (latestCreatedAt is Timestamp) ...[
          const SizedBox(height: 4),
          Text(
            'آخر تسجيل: ${_formatTimestamp(latestCreatedAt)}',
            style: TextStyle(color: palette.mutedText, fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 12),
        _buildOperationalAlerts(context,
          requestCount: requestCount,
          failedRequests: failedRequests,
          failureRate: failureRate,
          fallbackRequests: fallbackRequests,
          fallbackRate: fallbackRate,
          p95Duration: p95Duration,
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _summaryCard(
                  width: cardWidth,
                  title: 'اكتمل بنجاح',
                  value: succeededRequests,
                  color: palette.success,
                ),
                _summaryCard(
                  width: cardWidth,
                  title: 'فشل الطلب كاملًا',
                  value: failedRequests,
                  color: palette.danger,
                ),
                _summaryCard(
                  width: cardWidth,
                  title: 'إحالة / تعذر المصدر',
                  value: referredRequests,
                  color: palette.warning,
                ),
                _summaryCard(
                  width: cardWidth,
                  title: 'نجح بعد بديل',
                  value: fallbackRequests,
                  color: palette.accent,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                Text('محاولات النماذج: $attemptsCount'),
                Text('متوسط زمن الطلب: ${_formatDuration(averageDuration)}'),
                Text('زمن 95% من الطلبات أقل من: ${_formatDuration(p95Duration)}'),
                Text('مزودو التطبيق غير المهيئين: $configuredSkips'),
              ],
            ),
          ),
        ),
        if (sortedOperations.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text(
            'النتائج حسب الوظيفة',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...sortedOperations.map(
            (entry) => _operationCard(entry.key, entry.value),
          ),
        ],
        if (sortedResponseKinds.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text(
            'شكل الاستجابات',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...sortedResponseKinds.map(
            (entry) => ListTile(
              dense: true,
              leading: Icon(Icons.chat_outlined, color: palette.accent),
              title: Text(_responseKindLabel(entry.key)),
              trailing: Text('${entry.value}'),
            ),
          ),
        ],
        if (sortedReferralReasons.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'أسباب إحالة المستخدم لمصدر آخر',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...sortedReferralReasons.map(
            (entry) => ListTile(
              dense: true,
              leading: Icon(
                Icons.forward_to_inbox_outlined,
                color: palette.warning,
              ),
              title: Text(_referralReasonLabel(entry.key)),
              trailing: Text('${entry.value}'),
            ),
          ),
        ],
        if (sortedFinalProviders.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'المزود النهائي للطلب',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...sortedFinalProviders.map(
            (entry) => ListTile(
              dense: true,
              leading: Icon(Icons.cloud_done_outlined, color: palette.info),
              title: Text(_providerLabel(entry.key)),
              trailing: Text('${entry.value}'),
            ),
          ),
        ],
        const SizedBox(height: 20),
        const Text(
          'أداء كل نموذج',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (sortedModels.isEmpty)
          const Card.outlined(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'لا توجد محاولات مسجلة بعد. ستظهر البيانات بعد أول طلب يمر ببوابة الذكاء الاصطناعي.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          ...sortedModels.map((model) => _modelCard(context, model)),
        if (sortedErrors.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'أسباب إخفاق محاولات النماذج',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...sortedErrors.map(
            (entry) => ListTile(
              dense: true,
              leading: Icon(Icons.error_outline, color: palette.warning),
              title: Text(_errorLabel(entry.key)),
              trailing: Text('${entry.value}'),
            ),
          ),
        ],
        if (sortedSkips.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'مزودون لم تُجرَّب نماذجهم في بعض الطلبات',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          ...sortedSkips.map((entry) {
            final parts = entry.key.split('|');
            return ListTile(
              dense: true,
              leading: Icon(Icons.skip_next, color: palette.mutedText),
              title: Text(_providerLabel(parts.first)),
              subtitle: Text(_skipReasonLabel(parts.length > 1 ? parts[1] : '')),
              trailing: Text('${entry.value}'),
            );
          }),
        ],
        const SizedBox(height: 16),
        Text(
          'الإخفاق هنا يعني فشل محاولة نموذج. أما «فشل الطلب كاملًا» فيعني أن كل البدائل أخفقت.',
          style: TextStyle(color: palette.mutedText, fontSize: 12),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildOperationalAlerts(BuildContext context, {
    required int requestCount,
    required int failedRequests,
    required double failureRate,
    required int fallbackRequests,
    required double fallbackRate,
    required int p95Duration,
  }) {
    final palette = AppPalette.of(context);
    final alerts = <(IconData, Color, String)>[];
    if (requestCount >= 10 && failedRequests >= 3 && failureRate >= 0.10) {
      alerts.add((
        Icons.error_outline,
        palette.danger,
        'ارتفاع إخفاق الطلبات: $failedRequests من $requestCount (${(failureRate * 100).toStringAsFixed(1)}%). راجع أسباب الإخفاق أدناه.',
      ));
    }
    if (requestCount >= 10 && p95Duration >= 10000) {
      alerts.add((
        Icons.speed,
        palette.warning,
        'بطء ملحوظ: زمن 95% من العينة وصل إلى ${_formatDuration(p95Duration)}. راجع المزود والوظيفة المتأثرة.',
      ));
    }
    if (requestCount >= 10 && fallbackRequests >= 3 && fallbackRate >= 0.25) {
      alerts.add((
        Icons.alt_route,
        palette.yellow,
        'اعتماد متكرر على البدائل: $fallbackRequests من $requestCount (${(fallbackRate * 100).toStringAsFixed(1)}%). افحص المزود الأساسي.',
      ));
    }

    final Color background;
    final IconData statusIcon;
    final String statusText;
    if (requestCount < 10) {
      background = palette.cardAlt;
      statusIcon = Icons.info_outline;
      statusText = requestCount == 0
          ? 'لا توجد طلبات كافية مسجلة لإصدار تنبيه.'
          : 'العينة أقل من 10 طلبات؛ لا تكفي لإظهار تنبيه تشغيلي موثوق.';
    } else if (alerts.isEmpty) {
      background = palette.success.withValues(alpha: .12);
      statusIcon = Icons.check_circle_outline;
      statusText = 'لم تتجاوز العينة حدود التنبيه الأولية.';
    } else {
      background = palette.warning.withValues(alpha: .12);
      statusIcon = Icons.warning_amber_rounded;
      statusText = 'توجد مؤشرات تشغيلية تستحق المراجعة.';
    }

    return Card.outlined(
      color: background,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(statusIcon, color: palette.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    statusText,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            for (final alert in alerts) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(alert.$1, size: 20, color: alert.$2),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      alert.$3,
                      style: TextStyle(color: alert.$2),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'تنبيهات فرز داخل لوحة الإدارة على آخر 30 يومًا وبحد أقصى $_maxRequests طلب؛ لا تغطي نشاطًا خارج بوابة الذكاء الاصطناعي ولا تثبت خلو بقية النظام من الأعطال.',
              style: TextStyle(color: palette.mutedText, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard({
    required double width,
    required String title,
    required int value,
    required Color color,
  }) {
    return SizedBox(
      width: width,
      child: Card.outlined(
        color: color.withValues(alpha: 0.10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                '$value',
                style: TextStyle(
                  color: color,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _modelCard(BuildContext context, _ModelMetrics metrics) {
    final palette = AppPalette.of(context);
    final total = metrics.successes + metrics.failures;
    final rate = total == 0 ? 0.0 : metrics.successes * 100 / total;
    final average = metrics.durations.isEmpty
        ? 0
        : (metrics.durations.reduce((left, right) => left + right) /
                  metrics.durations.length)
              .round();
    final color = rate >= 85
        ? palette.success
        : rate >= 50
        ? palette.warning
        : palette.danger;

    return Card.outlined(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    metrics.model,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_providerLabel(metrics.provider)} • ${metrics.source == 'user' ? 'مفتاح المستخدم' : 'مفتاح التطبيق'}',
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'محاولات: ${metrics.attempts}  •  نجاح: ${metrics.successes}  •  إخفاق: ${metrics.failures}  •  متوسط الزمن: ${_formatDuration(average)}',
                    style: TextStyle(color: palette.mutedText, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '${rate.toStringAsFixed(1)}%',
              style: TextStyle(color: color, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _operationCard(String operation, _OperationMetrics metrics) {
    final durations = [...metrics.durations]..sort();
    final average = metrics.durations.isEmpty
        ? 0
        : (metrics.durations.reduce((left, right) => left + right) /
                  metrics.durations.length)
              .round();
    final p95 = durations.isEmpty
        ? 0
        : durations[((durations.length - 1) * 0.95).ceil()];
    return Card.outlined(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        title: Text(_operationLabel(operation)),
        subtitle: Text(
          'نجاح: ${metrics.successes} • إخفاق: ${metrics.failures} • إحالة: ${metrics.referrals} • متوسط ${_formatDuration(average)} • p95 ${_formatDuration(p95)}',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${metrics.requests} طلب'),
            Text('متوسط ${_formatDuration(average)}'),
          ],
        ),
      ),
    );
  }

  static int? _number(dynamic value) => value is num ? value.toInt() : null;

  static String _formatDuration(int milliseconds) {
    if (milliseconds < 1000) return '${milliseconds}ms';
    return '${(milliseconds / 1000).toStringAsFixed(1)}ث';
  }

  static String _formatTimestamp(Timestamp timestamp) {
    final date = timestamp.toDate().toLocal().toIso8601String();
    return date.substring(0, 16).replaceFirst('T', ' ');
  }

  static String _providerLabel(String provider) {
    switch (provider) {
      case 'gemini':
        return 'Gemini';
      case 'openai':
        return 'OpenAI API';
      case 'openrouter':
        return 'OpenRouter';
      case 'groq':
        return 'Groq';
      case 'opencode':
        return 'OpenCode';
      case 'personal':
        return 'مزود المستخدم';
      default:
        return provider;
    }
  }

  static String _operationLabel(String operation) {
    switch (operation) {
      case 'tadabbur':
        return 'التدبر';
      case 'questions':
        return 'توليد الأسئلة';
      case 'text':
        return 'المساعد النصي';
      case 'tts':
        return 'القراءة الصوتية';
      default:
        return operation;
    }
  }

  static String _responseKindLabel(String kind) {
    switch (kind) {
      case 'answered':
        return 'إجابة مكتملة';
      case 'refer':
        return 'إحالة لمصدر آخر';
      case 'clarification':
        return 'طلب توضيح قبل الإجابة';
      default:
        return kind;
    }
  }

  static String _referralReasonLabel(String reason) {
    switch (reason) {
      case 'page_text_missing':
        return 'نص الصفحة غير متوفر';
      case 'page_verses_unavailable':
        return 'آيات الصفحة غير متوفرة';
      default:
        return reason;
    }
  }

  static String _errorLabel(String category) {
    switch (category) {
      case 'authentication':
        return 'مفتاح أو صلاحية غير صحيحة';
      case 'unsupported_model_or_endpoint':
        return 'اسم نموذج أو رابط غير مدعوم';
      case 'timeout':
        return 'انتهت مهلة الرد';
      case 'quota_or_rate_limit':
        return 'حصة الاستخدام أو حد الطلبات';
      case 'provider_server_error':
        return 'عطل من مزود الذكاء الاصطناعي';
      case 'invalid_response':
        return 'رد فارغ أو بتنسيق غير صالح';
      case 'network_error':
        return 'تعذر الاتصال بالشبكة أو المزود';
      case 'provider_unavailable':
        return 'لم يستجب أي مزود';
      case 'provider_http_error':
        return 'رفض المزود الطلب';
      case 'access_denied':
        return 'الذكاء الاصطناعي غير مفعّل للحساب';
      case 'invalid_request':
        return 'بيانات الطلب غير صالحة';
      case 'no_provider_configured':
        return 'لا يوجد مزود مهيأ لهذا الطلب';
      default:
        return 'خطأ داخلي';
    }
  }

  static String _skipReasonLabel(String reason) {
    switch (reason) {
      case 'not_configured':
        return 'لم يُضف مفتاح هذا المزود في إعدادات التطبيق';
      case 'not_needed_after_success':
        return 'لم نحتج إليه لأن نموذجًا قبله نجح';
      case 'invalid_configuration':
        return 'إعداد المفتاح الشخصي غير مكتمل';
      case 'unsupported_provider':
        return 'المزود غير مدعوم';
      default:
        return reason;
    }
  }
}

class _ModelMetrics {
  _ModelMetrics({required this.provider, required this.source, required this.model});

  final String provider;
  final String source;
  final String model;
  int attempts = 0;
  int successes = 0;
  int failures = 0;
  final List<int> durations = [];
}

class _OperationMetrics {
  int requests = 0;
  int successes = 0;
  int failures = 0;
  int referrals = 0;
  final List<int> durations = [];
}
