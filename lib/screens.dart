import 'package:flutter/services.dart';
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
  ScheduledItem item, {
  BuildContext? context,
}) {
  final key = dateKey(item.date);
  final current = List<TakenRecord>.from(data.taken[key] ?? const []);
  final idx = current.indexWhere((r) => r.slotKey == item.slotKey);
  var meds = data.medications;
  String? stockAlert;

  if (idx >= 0) {
    final removed = current.removeAt(idx);
    if (removed.deductedStock != null && removed.deductedStock! > 0) {
      final medIdx = meds.indexWhere((m) => m.id == removed.medicationId);
      if (medIdx >= 0 && meds[medIdx].hasStock) {
        final target = meds[medIdx];
        final restored = target.effectiveRemaining + removed.deductedStock!;
        final updatedList = List<Medication>.from(meds);
        updatedList[medIdx] = target.copyWith(remainingStock: restored);
        meds = updatedList;
      }
    }
  } else {
    double? deducted;
    final medIdx = meds.indexWhere((m) => m.id == item.med.id);
    if (medIdx >= 0 && meds[medIdx].hasStock) {
      final target = meds[medIdx];
      final rem = target.effectiveRemaining;
      final amount = rem >= target.stockPerDose ? target.stockPerDose : rem;
      final nextRem = (rem - amount).clamp(0.0, double.infinity);
      final updatedMed = target.copyWith(remainingStock: nextRem);
      final updatedList = List<Medication>.from(meds);
      updatedList[medIdx] = updatedMed;
      meds = updatedList;
      deducted = amount;

      if (updatedMed.isOutOfStock) {
        stockAlert = '${updatedMed.name} stoğu bitti!';
      } else if (updatedMed.isLowStock) {
        stockAlert =
            '${updatedMed.name} stoğu azaldı: ${formatDose(nextRem)} adet kaldı';
      }
    }
    current.add(
      TakenRecord(
        medicationId: item.med.id,
        slotKey: item.slotKey,
        name: item.med.name,
        dose: item.slot.dose,
        unit: item.med.unit,
        time: item.slot.time,
        deductedStock: deducted,
      ),
    );
  }
  final taken = Map<String, List<TakenRecord>>.from(data.taken);
  if (current.isEmpty) {
    taken.remove(key);
  } else {
    taken[key] = current;
  }
  onUpdate(data.copyWith(taken: taken, medications: meds));

  if (stockAlert != null && context != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(stockAlert),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

Future<void> openRefillStockDialog(
  BuildContext context,
  AppData data,
  DataUpdater onUpdate,
  Medication med,
) async {
  final defaultAdd =
      (med.totalStock != null && med.totalStock! > 0) ? med.totalStock! : 30.0;
  final addCtrl = TextEditingController(text: formatDose(defaultAdd));
  final setCtrl =
      TextEditingController(text: formatDose(med.effectiveRemaining));

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      var modeAdd = true;
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Text('${med.name} · Stok Yenile'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mevcut kalan: ${med.stockSummary}',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Stok ekle'),
                      selected: modeAdd,
                      onSelected: (_) => setDialogState(() => modeAdd = true),
                    ),
                    ChoiceChip(
                      label: const Text('Kalanı ayarla'),
                      selected: !modeAdd,
                      onSelected: (_) => setDialogState(() => modeAdd = false),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: modeAdd ? addCtrl : setCtrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: InputDecoration(
                    labelText: modeAdd
                        ? 'Eklenecek miktar (yeni kutu)'
                        : 'Yeni kalan miktar',
                    suffixText: 'adet',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('İptal'),
              ),
              FilledButton(
                onPressed: () {
                  final raw = (modeAdd ? addCtrl.text : setCtrl.text)
                      .trim()
                      .replaceAll(',', '.');
                  final val = double.tryParse(raw);
                  if (val == null || val < 0 || (modeAdd && val <= 0)) return;
                  final nextRemaining =
                      modeAdd ? med.effectiveRemaining + val : val;
                  final nextTotal = (med.totalStock == null ||
                          nextRemaining > med.totalStock!)
                      ? nextRemaining
                      : med.totalStock;
                  final meds = List<Medication>.from(data.medications);
                  final idx = meds.indexWhere((m) => m.id == med.id);
                  if (idx >= 0) {
                    meds[idx] = med.copyWith(
                      remainingStock: nextRemaining,
                      totalStock: nextTotal,
                    );
                    onUpdate(data.copyWith(medications: meds));
                  }
                  Navigator.of(ctx).pop();
                },
                child: const Text('Kaydet'),
              ),
            ],
          );
        },
      );
    },
  );
  addCtrl.dispose();
  setCtrl.dispose();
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
        voiceGender: data.voiceGender,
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
  var selectedGender = data.voiceGender;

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
                  Row(
                    children: [
                      Text(
                        'Ses seçimi:',
                        style: Theme.of(ctx).textTheme.labelLarge,
                      ),
                      const SizedBox(width: 10),
                      ChoiceChip(
                        avatar: const Icon(Icons.woman_outlined, size: 18),
                        label: const Text('Kadın'),
                        selected: selectedGender == kVoiceGenderFemale,
                        onSelected: (_) => setModalState(
                          () => selectedGender = kVoiceGenderFemale,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: const Icon(Icons.man_outlined, size: 18),
                        label: const Text('Erkek'),
                        selected: selectedGender == kVoiceGenderMale,
                        onSelected: (_) => setModalState(
                          () => selectedGender = kVoiceGenderMale,
                        ),
                      ),
                    ],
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
                        onPressed: () => ReminderService.instance.speakNow(
                          preview,
                          voiceGender: selectedGender,
                        ),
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
                              voiceGender: selectedGender,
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
    final lowStockMeds =
        data.medications.where((m) => m.needsStockWarning).toList();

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
          if (lowStockMeds.isNotEmpty) ...[
            const SizedBox(height: 8),
            _lowStockBanner(context, lowStockMeds),
          ],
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
                    if (data.voiceEnabled) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.woman_outlined, size: 16),
                            label: const Text('Kadın sesi'),
                            selected: data.voiceGender == kVoiceGenderFemale,
                            onSelected: (_) => onUpdate(
                              data.copyWith(voiceGender: kVoiceGenderFemale),
                            ),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.man_outlined, size: 16),
                            label: const Text('Erkek sesi'),
                            selected: data.voiceGender == kVoiceGenderMale,
                            onSelected: (_) => onUpdate(
                              data.copyWith(voiceGender: kVoiceGenderMale),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                openVoiceTemplateSheet(context, data, onUpdate),
                            icon: const Icon(Icons.edit_note_outlined, size: 18),
                            label: const Text('Okunacak metni düzenle'),
                          ),
                        ],
                      ),
                    ],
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
                      if (item.med.hasStock)
                        _stockChip(context, item.med),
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
                    onPressed: () =>
                        toggleTaken(data, onUpdate, item, context: context),
                    icon: const Icon(Icons.undo, size: 16),
                    label: const Text('Geri al'),
                  )
                : FilledButton.icon(
                    onPressed: () =>
                        toggleTaken(data, onUpdate, item, context: context),
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('İçtim'),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _lowStockBanner(BuildContext context, List<Medication> meds) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final anyEmpty = meds.any((m) => m.isOutOfStock);
    final bgColor =
        anyEmpty ? colorScheme.errorContainer : const Color(0xFFFFF3CD);
    final fgColor =
        anyEmpty ? colorScheme.onErrorContainer : const Color(0xFF7A4F01);

    return Card(
      color: bgColor,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              anyEmpty
                  ? Icons.error_outline
                  : Icons.warning_amber_rounded,
              color: fgColor,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    anyEmpty ? 'Stok Uyarısı' : 'Düşük Stok Uyarısı',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: fgColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final m in meds)
                    Text(
                      m.isOutOfStock
                          ? '• ${m.name}: Stok bitti!'
                          : '• ${m.name}: ${formatDose(m.effectiveRemaining)} adet kaldı',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fgColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stockChip(BuildContext context, Medication med) {
    final colorScheme = Theme.of(context).colorScheme;
    Color? bg;
    Color? fg;
    String label;
    if (med.isOutOfStock) {
      bg = colorScheme.errorContainer;
      fg = colorScheme.onErrorContainer;
      label = 'Stok bitti';
    } else if (med.isLowStock) {
      bg = const Color(0xFFFFF3CD);
      fg = const Color(0xFF7A4F01);
      label = 'Kalan: ${formatDose(med.effectiveRemaining)} adet';
    } else {
      label = 'Kalan: ${med.stockSummary}';
    }
    return Chip(
      visualDensity: VisualDensity.compact,
      backgroundColor: bg,
      label: Text(label, style: fg != null ? TextStyle(color: fg) : null),
      padding: EdgeInsets.zero,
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
                        if (med.hasStock) ...[
                          const SizedBox(height: 12),
                          _stockSection(context, med),
                        ],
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
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 4,
                            children: [
                              if (med.hasStock)
                                TextButton.icon(
                                  onPressed: () => openRefillStockDialog(
                                      context, data, onUpdate, med),
                                  icon: const Icon(
                                      Icons.add_circle_outline,
                                      size: 18),
                                  label: const Text('Stok yenile'),
                                ),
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
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _stockSection(BuildContext context, Medication med) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final Color barColor;
    final Color? badgeBg;
    final Color? badgeFg;
    final String? badgeText;

    if (med.isOutOfStock) {
      barColor = colorScheme.error;
      badgeBg = colorScheme.errorContainer;
      badgeFg = colorScheme.onErrorContainer;
      badgeText = 'Stok bitti';
    } else if (med.isLowStock) {
      barColor = const Color(0xFFD97706);
      badgeBg = const Color(0xFFFFF3CD);
      badgeFg = const Color(0xFF7A4F01);
      badgeText = 'Stok azaldı';
    } else {
      barColor = colorScheme.primary;
      badgeBg = null;
      badgeFg = null;
      badgeText = null;
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: 16, color: barColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Kalan: ${med.stockSummary}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (badgeText != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    badgeText,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: badgeFg,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: med.stockRatio,
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
            color: barColor,
            backgroundColor: barColor.withValues(alpha: 0.15),
          ),
          if (med.stockPerDose != 1 || med.lowStockThreshold != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                'Doz başı ${formatDose(med.stockPerDose)} adet',
                if (med.lowStockThreshold != null)
                  'Uyarı: ≤ ${formatDose(med.lowStockThreshold!)} adet',
              ].join(' · '),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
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
