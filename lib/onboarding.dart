import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'notifications.dart';

class OnboardingScreen extends StatefulWidget {
  final String voiceTemplate;
  final String voiceGender;
  final VoidCallback onComplete;

  const OnboardingScreen({
    super.key,
    required this.voiceTemplate,
    this.voiceGender = kVoiceGenderFemale,
    required this.onComplete,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  PermissionStatus _status = const PermissionStatus(
    notifications: false,
    exactAlarm: false,
    batteryOptimizationIgnored: false,
  );
  bool _loading = true;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    final status = await ReminderService.instance.getPermissionStatus();
    if (!mounted) return;
    setState(() {
      _status = status;
      _loading = false;
    });
  }

  Future<void> _requestAllCore() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      if (!_status.notifications) {
        await ReminderService.instance.requestNotificationPermission();
      }
      await _refreshStatus();
      if (!_status.exactAlarm) {
        await ReminderService.instance.requestExactAlarmPermission();
      }
      await _refreshStatus();
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _testVoice() async {
    final sample = renderVoiceTemplate(
      widget.voiceTemplate,
      name: 'Levotiroksin',
      dose: 125,
      unit: 'mg',
      time: '08:00',
      note: 'aç karnına',
    );
    await ReminderService.instance.speakNow(
      sample,
      voiceGender: widget.voiceGender,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('İlk Kurulum ve İzinler'),
        actions: [
          TextButton(
            onPressed: widget.onComplete,
            child: const Text('Atla'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.medication_liquid_outlined,
                  size: 56,
                  color: colorScheme.onPrimaryContainer,
                ),
                const SizedBox(height: 12),
                Text(
                  'İlaç Takip\'e Hoş Geldiniz',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'İlaç saatleriniz geldiğinde tam vaktinde bildirim ve Türkçe sesli uyarı alabilmeniz için aşağıdaki izinleri vermeniz önerilir.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _permissionCard(
            context,
            icon: Icons.notifications_active_outlined,
            title: 'Bildirim İzni',
            subtitle: 'İlaç saati geldiğinde bildirim kartı göstermek için gerekli.',
            granted: _status.notifications,
            onTap: () async {
              await ReminderService.instance.requestNotificationPermission();
              await _refreshStatus();
            },
          ),
          const SizedBox(height: 10),
          _permissionCard(
            context,
            icon: Icons.alarm_on_outlined,
            title: 'Kesin Alarm İzni',
            subtitle: 'Bildirim ve sesli okumanın gecikmeden tam dakikasında çalması için.',
            granted: _status.exactAlarm,
            onTap: () async {
              await ReminderService.instance.requestExactAlarmPermission();
              await _refreshStatus();
            },
          ),
          const SizedBox(height: 10),
          _permissionCard(
            context,
            icon: Icons.battery_saver_outlined,
            title: 'Arka Plan / Pil İzni (Önerilen)',
            subtitle: 'Uygulama kapalıyken telefonun sesli uyarıyı engellememesi için.',
            granted: _status.batteryOptimizationIgnored,
            onTap: () async {
              await ReminderService.instance.requestBatteryOptimization();
              await _refreshStatus();
            },
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _testVoice,
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Türkçe sesli uyarıyı test et'),
          ),
          const SizedBox(height: 20),
          if (!_status.coreGranted) ...[
            FilledButton.icon(
              onPressed: _loading || _requesting ? null : _requestAllCore,
              icon: const Icon(Icons.verified_user_outlined),
              label: Text(
                _requesting ? 'İzinler isteniyor...' : 'Gerekli İzinleri Ver',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: widget.onComplete,
              child: const Text('İzinleri sonra ayarla ve devam et'),
            ),
          ] else ...[
            FilledButton.icon(
              onPressed: widget.onComplete,
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('Başla'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _permissionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: granted
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
              child: Icon(
                granted ? Icons.check : icon,
                color: granted
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            granted
                ? Text(
                    'Açık',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : FilledButton.tonal(
                    onPressed: onTap,
                    child: const Text('İzin ver'),
                  ),
          ],
        ),
      ),
    );
  }
}
