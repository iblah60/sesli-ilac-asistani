import 'package:material_ui/material_ui.dart';

import 'med_form.dart';
import 'models.dart';
import 'notifications.dart';

typedef DataUpdater = void Function(AppData newData);

class ScheduledItem {
  final Medication med;
  final DoseSlot slot;
  final DateTime date;

  ScheduledItem({required this.med, required this.slot, required this.date});

  String get slotKey => slotKeyOf(med, date, slot);
}

List<ScheduledItem> scheduledItemsFor(AppData data, DateTime date) {
  final items = <ScheduledItem>[];
  for (final med in data.medications) {
    for (final slot in med.slotsForDate(date)) {
      items.add(ScheduledItem(med: med, slot: slot, date: date));
    }
  }
  items.sort((a, b) {
    final byTime = a.slot.time.compareTo(b.slot.time);
    return byTime != 0 ? byTime : a.med.name.compareTo(b.med.name);
  });
  return items;
}

void toggleTaken(
  AppData data,
  DataUpdater onUpdate,
  ScheduledItem item,
) {
  final key = dateKey(item.date);
  final current = List<TakenRecord>.from(data.taken[key] ?? const []);
  final idx = current.indexWhere((r) => r.slotKey == item.slotKey);
  if (idx >= 0) {
    current.removeAt(idx);
  } else {
    current.add(
      TakenRecord(
        medicationId: item.med.id,
        slotKey: item.slotKey,
        name: item.med.name,
        dose: item.slot.dose,
        unit: item.med.unit,
        time: item.slot.time,
      ),
    );
  }
  final taken = Map<String, List<TakenRecord>>.from(data.taken);
  if (current.isEmpty) {
    taken.remove(key);
  } else {
    taken[key] = current;
  }
  onUpdate(data.copyWith(taken: taken));
}

void deleteMedication(
  BuildContext context,
  AppData data,
  DataUpdater onUpdate,
  Medication med,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('İlaç silinsin mi?'),
      content: Text(
          '"${med.name}" programdan kaldırılacak. Geçmiş kayıtları korunur.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('İptal'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Sil', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  final meds = data.medications.where((m) => m.id != med.id).toList();
  onUpdate(data.copyWith(medications: meds));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${med.name} silindi')),
    );
  }
}

Future<void> openMedForm(
  BuildContext context,
  AppData data,
  DataUpdater onUpdate, {
  Medication? existing,
}) async {
  final result = await Navigator.of(context).push<Medication>(
    MaterialPageRoute(
      builder: (_) => MedicationFormPage(
        existing: existing,
        defaultVoiceTemplate: data.voiceTemplate,
      ),
    ),
  );
  if (result == null) return;
  final meds = List<Medication>.from(data.medications);
  final idx = meds.indexWhere((m) => m.id == result.id);
  if (idx >= 0) {
    meds[idx] = result;
  } else {
    meds.add(result);
  }
  onUpdate(data.copyWith(medications: meds));
}

Future<void> openVoiceTemplateSheet(
  BuildContext context,
  AppData data,
  DataUpdater onUpdate,
) async {
  final controller = TextEditingController(text: data.voiceTemplate);
  final sampleMed = data.medications.firstOrNull;
  final sampleSlot = sampleMed?.schedule.values.expand((e) => e).firstOrNull;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final preview = renderVoiceTemplate(
            controller.text,
            name: sampleMed?.name ?? 'Levotiroksin',
            dose: sampleSlot?.dose ?? 125,
            unit: sampleMed?.unit ?? 'mg',
            time: sampleSlot?.time ?? '08:00',
            note: sampleMed?.note ?? 'aç karnına',
          );

          void insertToken(String token) {
            final cur = controller.text;
            final spacer = cur.isEmpty || cur.endsWith(' ') ? '' : ' ';
            final next = '$cur$spacer$token';
            controller.value = TextEditingValue(
              text: next,
              selection: TextSelection.collapsed(offset: next.length),
            );
            setModalState(() {});
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sesli Bildirim Metni',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'İlaç saati geldiğinde telefonun sesli okuyacağı cümleyi belirleyin. İsterseniz aşağıdaki etiketleri kullanabilirsiniz:',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    maxLines: 3,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Okunacak metin şablonu',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: const ['{ilac}', '{doz}', '{birim}', '{saat}', '{not}']
                        .map(
                          (t) => ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('+ $t'),
                            onPressed: () => insertToken(t),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Önizleme',
                          style: Theme.of(ctx).textTheme.labelSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(preview),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => ReminderService.instance.speakNow(preview),
                        icon: const Icon(Icons.volume_up_outlined, size: 18),
                        label: const Text('Sesi Test Et'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          controller.text = kDefaultVoiceTemplate;
                          setModalState(() {});
                        },
                        child: const Text('Varsayılan'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () {
                          final trimmed = controller.text.trim();
                          onUpdate(
                            data.copyWith(
                              voiceTemplate: trimmed.isEmpty
                                  ? kDefaultVoiceTemplate
                                  : trimmed,
                            ),
                          );
                          Navigator.of(ctx).pop();
                        },
                        child: const Text('Kaydet'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  controller.dispose();
}

class TodayScreen extends StatelessWidget {
  final AppData data;
  final DataUpdater onUpdate;
  final VoidCallback onAdd;
  final VoidCallback onToggleReminders;
  final VoidCallback onOpenPermissions;

  const TodayScreen({
    super.key,
    required this.data,
    required this.onUpdate,
    required this.onAdd,
    required this.onToggleReminders,
    required this.onOpenPermissions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final items = scheduledItemsFor(data, today);
    final takenRecords = data.takenOn(today);
    final takenCount = items
        .where((item) => takenRecords.any((r) => r.slotKey == item.slotKey))
        .length;
    final progress = items.isEmpty ? 0.0 : takenCount / items.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bugün'),
        actions: [
          IconButton(
            tooltip: 'İzin ayarları',
            onPressed: onOpenPermissions,
            icon: const Icon(Icons.verified_user_outlined),
          ),
          IconButton(
            tooltip: data.remindersEnabled
                ? 'Hatırlatıcıları kapat'
                : 'Hatırlatıcıları aç',
            onPressed: onToggleReminders,
            icon: Icon(data.remindersEnabled
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined),
          ),
          IconButton(
            tooltip: 'İlaç ekle',
            onPressed: onAdd,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          Card(
            color: colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatTurkishDate(today),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        takenCount == items.length && items.isNotEmpty
                            ? 'Bugünkü dozlar tamam ✓'
                            : '$takenCount / ${items.length} doz içildi',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${(progress * 100).round()}%',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(8),
                    backgroundColor:
                        colorScheme.onPrimaryContainer.withValues(alpha: 0.15),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: Icon(
              data.remindersEnabled
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              color: data.remindersEnabled
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            title: Text(data.remindersEnabled
                ? 'Saatli hatırlatıcılar açık'
                : 'Saatli hatırlatıcılar kapalı'),
            subtitle: const Text('Dokunarak aç / kapat'),
            trailing: Switch(
              value: data.remindersEnabled,
              onChanged: (_) => onToggleReminders(),
            ),
          ),
          if (data.remindersEnabled)
            Card(
              margin: const EdgeInsets.only(bottom: 4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          data.voiceEnabled
                              ? Icons.record_voice_over_outlined
                              : Icons.voice_over_off_outlined,
                          color: data.voiceEnabled
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                data.voiceEnabled
                                    ? 'Sesli okuma açık'
                                    : 'Sesli okuma kapalı',
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                data.voiceTemplate,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: data.voiceEnabled,
                          onChanged: (v) =>
                              onUpdate(data.copyWith(voiceEnabled: v)),
                        ),
                      ],
                    ),
                    if (data.voiceEnabled)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () =>
                              openVoiceTemplateSheet(context, data, onUpdate),
                          icon: const Icon(Icons.edit_note_outlined, size: 18),
                          label: const Text('Okunacak metni düzenle'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text('Bugün içilecekler', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          if (data.medications.isEmpty)
            _emptyState(
              context,
              icon: Icons.medication_outlined,
              title: 'Henüz ilaç eklenmedi',
              message: 'İlaçlarını, saatlerini ve haftalık dozlarını ekleyerek başla.',
              onAdd: onAdd,
            )
          else if (items.isEmpty)
            _emptyState(
              context,
              icon: Icons.calendar_today_outlined,
              title: 'Bugün için planlı ilaç yok',
              message: 'İlaçlar ekranından haftalık programını düzenleyebilirsin.',
              onAdd: onAdd,
            )
          else ...[
            for (final item in items) ...[
              _todayTile(context, item, data),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  Widget _todayTile(BuildContext context, ScheduledItem item, AppData data) {
    final colorScheme = Theme.of(context).colorScheme;
    final isTaken = data.takenOn(item.date)
        .any((r) => r.slotKey == item.slotKey);

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: isTaken
                  ? colorScheme.primaryContainer
                  : colorScheme.surfaceContainerHighest,
              child: Icon(
                isTaken ? Icons.check : Icons.medication_outlined,
                color: isTaken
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
                    item.med.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      decoration: isTaken ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(item.slot.time),
                        padding: EdgeInsets.zero,
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          doseText(item.slot.dose, item.med.unit),
                        ),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                  if (item.med.note != null) ...[
                    const SizedBox(height: 4),
                    Text(item.med.note!,
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            isTaken
                ? OutlinedButton.icon(
                    onPressed: () => toggleTaken(data, onUpdate, item),
                    icon: const Icon(Icons.undo, size: 16),
                    label: const Text('Geri al'),
                  )
                : FilledButton.icon(
                    onPressed: () => toggleTaken(data, onUpdate, item),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('İçtim'),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
    required VoidCallback onAdd,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('İlaç ekle'),
          ),
        ],
      ),
    );
  }
}

class MedicationsScreen extends StatelessWidget {
  final AppData data;
  final DataUpdater onUpdate;
  final VoidCallback onAdd;

  const MedicationsScreen({
    super.key,
    required this.data,
    required this.onUpdate,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final todayWeekday = DateTime.now().weekday;

    return Scaffold(
      appBar: AppBar(title: const Text('İlaçlar ve Program')),
      body: data.medications.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.medication_outlined,
                        size: 64, color: theme.colorScheme.primary),
                    const SizedBox(height: 12),
                    Text('Henüz ilaç yok',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    const Text(
                      'Hafta içi / hafta sonu ve sabah–akşam farklı dozlarını belirleyebilirsin.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: onAdd,
                      icon: const Icon(Icons.add),
                      label: const Text('İlk ilacı ekle'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: data.medications.length,
              itemBuilder: (context, index) {
                final med = data.medications[index];
                final times = <String>{
                  for (final slots in med.schedule.values)
                    for (final s in slots) s.time,
                }.toList()
                  ..sort();
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.medication_outlined,
                                color: theme.colorScheme.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(med.name,
                                      style: theme.textTheme.titleMedium),
                                  if (times.isNotEmpty || med.note != null)
                                    Text(
                                      [
                                        if (times.isNotEmpty)
                                          'Saat: ${times.join(', ')}',
                                        if (med.note != null) med.note!,
                                      ].join(' · '),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            for (var day = 1; day <= 7; day++)
                              Expanded(
                                child: _dayCell(
                                  context,
                                  day: day,
                                  doseLabel: med.dayDoseLabel(day),
                                  times: med.timesLabel(day),
                                  isToday: day == todayWeekday,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => openMedForm(
                                  context, data, onUpdate, existing: med),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('Düzenle'),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  deleteMedication(context, data, onUpdate, med),
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('Sil'),
                              style: TextButton.styleFrom(
                                foregroundColor: theme.colorScheme.error,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _dayCell(
    BuildContext context, {
    required int day,
    required String doseLabel,
    required String times,
    required bool isToday,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      decoration: BoxDecoration(
        color: isToday
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(kWeekdayNames[day - 1],
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                color: isToday
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant,
              )),
          const SizedBox(height: 4),
          Text(
            doseLabel,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: doseLabel == '—'
                  ? colorScheme.onSurfaceVariant.withValues(alpha: 0.5)
                  : isToday
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.primary,
            ),
          ),
          if (times.isNotEmpty)
            Text(
              times.replaceAll(' + ', ','),
              style: theme.textTheme.labelSmall?.copyWith(fontSize: 9),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}

class HistoryScreen extends StatelessWidget {
  final AppData data;

  const HistoryScreen({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = List.generate(7, (i) => today.subtract(Duration(days: i)));
    final hasHistory = days.any((d) => data.takenOn(d).isNotEmpty);

    return Scaffold(
      appBar: AppBar(title: const Text('Geçmiş (Son 7 Gün)')),
      body: !hasHistory
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history,
                        size: 64, color: theme.colorScheme.primary),
                    const SizedBox(height: 12),
                    Text('Henüz içim kaydı yok',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    const Text(
                      'Bugün ekranından "İçtim" dediğinde burada görünür.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: days.length,
              itemBuilder: (context, index) {
                final date = days[index];
                final planned = scheduledItemsFor(data, date);
                final records = data.takenOn(date);
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(formatShortDate(date),
                                style: theme.textTheme.titleSmall),
                            Text('${records.length} / ${planned.length} doz',
                                style: theme.textTheme.bodySmall),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (records.isEmpty)
                          Text('İçim kaydı yok',
                              style: theme.textTheme.bodySmall),
                        for (final r in records)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                Icon(Icons.check_circle_outline,
                                    size: 16,
                                    color: theme.colorScheme.primary),
                                const SizedBox(width: 8),
                                Expanded(child: Text(r.name)),
                                if (r.time != null) ...[
                                  Text(r.time!,
                                      style: theme.textTheme.bodySmall),
                                  const SizedBox(width: 8),
                                ],
                                Text(r.label,
                                    style: theme.textTheme.bodySmall),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
