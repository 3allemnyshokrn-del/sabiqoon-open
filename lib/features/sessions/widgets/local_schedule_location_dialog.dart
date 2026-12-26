import 'package:flutter/material.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_themed.dart';
import 'package:provider/provider.dart';

import '../../../providers/user_routines_provider.dart';

class LocalScheduleLocationDialog extends StatefulWidget {
  const LocalScheduleLocationDialog({super.key});

  static Future<bool> ensureConfigured(BuildContext context) async {
    final routines = context.read<UserRoutinesProvider>();
    if (routines.hasSolarLocation) return true;
    return showPicker(context);
  }

  static Future<bool> showPicker(BuildContext context) async {
    return await showDialog<bool>(
          context: context,
          builder: (_) => const AppThemed(child: LocalScheduleLocationDialog()),
        ) ??
        false;
  }

  @override
  State<LocalScheduleLocationDialog> createState() =>
      _LocalScheduleLocationDialogState();
}

class _LocalScheduleLocationDialogState
    extends State<LocalScheduleLocationDialog> {
  static const _cities = <({String name, double latitude, double longitude})>[
    (name: 'الرياض', latitude: 24.7136, longitude: 46.6753),
    (name: 'مكة المكرمة', latitude: 21.3891, longitude: 39.8579),
    (name: 'المدينة المنورة', latitude: 24.5247, longitude: 39.5692),
    (name: 'جدة', latitude: 21.4858, longitude: 39.1925),
    (name: 'الدمام', latitude: 26.4207, longitude: 50.0888),
    (name: 'القاهرة', latitude: 30.0444, longitude: 31.2357),
    (name: 'الإسكندرية', latitude: 31.2001, longitude: 29.9187),
    (name: 'عمّان', latitude: 31.9539, longitude: 35.9106),
    (name: 'القدس', latitude: 31.7683, longitude: 35.2137),
    (name: 'دبي', latitude: 25.2048, longitude: 55.2708),
    (name: 'الدوحة', latitude: 25.2854, longitude: 51.5310),
    (name: 'الدار البيضاء', latitude: 33.5731, longitude: -7.5898),
    (name: 'إسطنبول', latitude: 41.0082, longitude: 28.9784),
    (name: 'لندن', latitude: 51.5072, longitude: -0.1276),
    (name: 'نيويورك', latitude: 40.7128, longitude: -74.0060),
  ];

  bool _busy = false;
  String? _error;

  Future<void> _useDevice() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<UserRoutinesProvider>().useDeviceSolarLocation();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error.toString()) {
          _ when error.toString().contains('location-service-disabled') =>
            'خدمة الموقع متوقفة. يمكنك تشغيلها أو اختيار مدينة يدويًا.',
          _ when error.toString().contains('location-denied-forever') =>
            'إذن الموقع مرفوض من إعدادات الجهاز. اختر مدينة يدويًا أو غيّر الإذن من الإعدادات.',
          _ when error.toString().contains('location-denied') =>
            'لم يُسمح للتطبيق باستخدام الموقع. اختر مدينة يدويًا.',
          _ => 'تعذر تحديد الموقع الآن. اختر مدينة يدويًا.',
        };
      });
    }
  }

  Future<void> _useCity(
    ({String name, double latitude, double longitude}) city,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<UserRoutinesProvider>().useCitySolarLocation(
        latitude: city.latitude,
        longitude: city.longitude,
        label: city.name,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'تعذر حفظ المدينة على هذا الجهاز.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      'توقيت محلي حسب الشمس',
      style: TextStyle(color: AppPalette.of(context).text),
    ),
    content: SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'نستخدم موقعك مرة واحدة لحساب الغروب والفجر على هذا الجهاز فقط. لا نرسل الإحداثيات إلى حسابك. يمكنك بدلًا من ذلك اختيار أقرب مدينة، ويظل التوقيت بحسب ساعة جهازك.',
            style: TextStyle(color: AppPalette.of(context).mutedText, height: 1.5),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _useDevice,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
            label: const Text('استخدم موقع الجهاز'),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                'أو اختر مدينة قريبة',
                style: TextStyle(color: AppPalette.of(context).accent),
              ),
            ),
          ),
          SizedBox(
            height: 220,
            child: ListView.builder(
              itemCount: _cities.length,
              itemBuilder: (context, index) {
                final city = _cities[index];
                return ListTile(
                  dense: true,
                  enabled: !_busy,
                  title: Text(
                    city.name,
                    style: TextStyle(color: AppPalette.of(context).text),
                  ),
                  trailing: Icon(
                    Icons.chevron_left,
                    color: AppPalette.of(context).mutedText,
                  ),
                  onTap: () => _useCity(city),
                );
              },
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: AppPalette.of(context).warning)),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.of(context).pop(false),
        child: const Text('لاحقًا'),
      ),
    ],
  );
}
