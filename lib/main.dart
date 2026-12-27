import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'notifications.dart';
import 'onboarding.dart';
import 'screens.dart';
import 'storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ReminderService.instance.init();
  runApp(const IlacTakipApp());
}

class IlacTakipApp extends StatefulWidget {
  const IlacTakipApp({super.key});

  @override
  State<IlacTakipApp> createState() => _IlacTakipAppState();
}

class _IlacTakipAppState extends State<IlacTakipApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  AppData? _data;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Storage.load().then((loaded) {
      if (!mounted) return;
      setState(() => _data = loaded);
      // Cihaz yeniden başladığında veya uygulama güncellendiğinde alarmları yenile
      ReminderService.instance.reschedule(loaded);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Gece yarısı geçişlerinde gün bilgisini güncelle
      setState(() {});
    }
  }

  void _update(AppData next) {
    final prev = _data;
    final scheduleChanged = prev == null ||
        !identical(prev.medications, next.medications) ||
        prev.remindersEnabled != next.remindersEnabled ||
        prev.voiceEnabled != next.voiceEnabled ||
        prev.voiceTemplate != next.voiceTemplate ||
        prev.voiceGender != next.voiceGender;
    setState(() => _data = next);
    Storage.save(next);
    if (scheduleChanged) {
      ReminderService.instance.reschedule(next);
    }
  }

  void _openAdd() {
    final data = _data;
    final navContext = _navigatorKey.currentContext;
    if (data == null || navContext == null) return;
    openMedForm(navContext, data, _update);
  }

  void _openPermissions() {
    final data = _data;
    final navContext = _navigatorKey.currentContext;
    if (data == null || navContext == null) return;
    Navigator.of(navContext).push(
      MaterialPageRoute<void>(
        builder: (ctx) => OnboardingScreen(
          voiceTemplate: data.voiceTemplate,
          voiceGender: data.voiceGender,
          onComplete: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  Future<void> _toggleReminders() async {
    final data = _data;
    if (data == null) return;
    if (data.remindersEnabled) {
      _update(data.copyWith(remindersEnabled: false));
      return;
    }
    final granted = await ReminderService.instance.requestPermissions();
    if (!mounted) return;
    if (!granted) {
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text(
            'Bildirim izni verilmedi. Ayarlar > Uygulamalar > İlaç Takip üzerinden açabilirsin.',
          ),
        ),
      );
      return;
    }
    _update(data.copyWith(remindersEnabled: true));
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      title: 'İlaç Takip',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B7A75)),
        useMaterial3: true,
      ),
      home: data == null
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : !data.onboardingCompleted
              ? OnboardingScreen(
                  voiceTemplate: data.voiceTemplate,
                  voiceGender: data.voiceGender,
                  onComplete: () => _update(
                    data.copyWith(onboardingCompleted: true),
                  ),
                )
              : Scaffold(
                  body: IndexedStack(
                    index: _tab,
                    children: [
                      TodayScreen(
                        data: data,
                        onUpdate: _update,
                        onAdd: _openAdd,
                        onToggleReminders: _toggleReminders,
                        onOpenPermissions: _openPermissions,
                      ),
                  MedicationsScreen(
                    data: data,
                    onUpdate: _update,
                    onAdd: _openAdd,
                  ),
                  HistoryScreen(data: data),
                ],
              ),
              floatingActionButton: _tab == 2
                  ? null
                  : FloatingActionButton.extended(
                      onPressed: _openAdd,
                      icon: const Icon(Icons.add),
                      label: Text(_tab == 0 ? 'İlaç ekle' : 'Yeni ilaç'),
                    ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.today_outlined),
                    selectedIcon: Icon(Icons.today),
                    label: 'Bugün',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.medication_outlined),
                    selectedIcon: Icon(Icons.medication),
                    label: 'İlaçlar',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.history_outlined),
                    selectedIcon: Icon(Icons.history),
                    label: 'Geçmiş',
                  ),
                ],
              ),
            ),
    );
  }
}
