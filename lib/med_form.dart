import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'notifications.dart';

enum DoseMode { weekdayWeekend, daily, custom }

const List<String> _kUnits = ['mg', 'ml', 'tablet', 'kapsül', 'damla'];

class _SlotDraft {
  final TextEditingController dose;
  String time;

  _SlotDraft({String doseText = '', this.time = '08:00'})
      : dose = TextEditingController(text: doseText);

  void dispose() => dose.dispose();
}

class _GroupDraft {
  final List<_SlotDraft> slots;

  _GroupDraft({List<_SlotDraft>? slots})
      : slots = slots ?? [_SlotDraft()];

  void dispose() {
    for (final s in slots) {
      s.dispose();
    }
  }
}

class MedicationFormPage extends StatefulWidget {
  final Medication? existing;
  final String defaultVoiceTemplate;
  final String voiceGender;

  const MedicationFormPage({
    super.key,
    this.existing,
    this.defaultVoiceTemplate = kDefaultVoiceTemplate,
    this.voiceGender = kVoiceGenderFemale,
  });

  @override
  State<MedicationFormPage> createState() => _MedicationFormPageState();
}

class _MedicationFormPageState extends State<MedicationFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _voiceTextCtrl;
  late final TextEditingController _totalStockCtrl;
  late final TextEditingController _remainingStockCtrl;
  late final TextEditingController _stockPerDoseCtrl;
  late final TextEditingController _lowStockCtrl;
  late _GroupDraft _weekday;
  late _GroupDraft _weekend;
  late _GroupDraft _daily;
  late final List<_GroupDraft> _customDays;
  late final List<bool> _customEnabled;
  String _selectedUnit = 'mg';
  late DoseMode _mode;

  @override
  void initState() {
    super.initState();
    final m = widget.existing;
    _nameCtrl = TextEditingController(text: m?.name ?? '');
    _selectedUnit = m == null || _kUnits.contains(m.unit) ? (m?.unit ?? 'mg') : 'Özel';
    _unitCtrl = TextEditingController(
      text: (_selectedUnit == 'Özel' ? m?.unit : null) ?? '',
    );
    _noteCtrl = TextEditingController(text: m?.note ?? '');
    _voiceTextCtrl = TextEditingController(text: m?.voiceText ?? '');
    _totalStockCtrl = TextEditingController(
      text: m?.totalStock != null ? formatDose(m!.totalStock!) : '',
    );
    _remainingStockCtrl = TextEditingController(
      text: m?.remainingStock != null ? formatDose(m!.remainingStock!) : '',
    );
    _stockPerDoseCtrl = TextEditingController(
      text: formatDose(m?.stockPerDose ?? 1),
    );
    _lowStockCtrl = TextEditingController(
      text: m?.lowStockThreshold != null
          ? formatDose(m!.lowStockThreshold!)
          : (m == null || !m.hasStock ? '5' : ''),
    );

    _weekday = _GroupDraft();
    _weekend = _GroupDraft();
    _daily = _GroupDraft();
    _customDays = List.generate(7, (_) => _GroupDraft());
    _customEnabled = List<bool>.filled(7, false);

    if (m == null) {
      _mode = DoseMode.weekdayWeekend;
    } else {
      final wd = List.generate(5, (i) => m.slotsForWeekday(i + 1));
      final we = List.generate(2, (i) => m.slotsForWeekday(i + 6));
      final all = List.generate(7, (i) => m.slotsForWeekday(i + 1));

      final allSame = all.first.isNotEmpty &&
          all.every((s) => listEquals(s, all.first));
      final wdSame = wd.first.isNotEmpty &&
          wd.every((s) => listEquals(s, wd.first));
      final weSame = we.first.isNotEmpty &&
          we.every((s) => listEquals(s, we.first));
      final wdAllEmpty = wd.every((s) => s.isEmpty);
      final weAllEmpty = we.every((s) => s.isEmpty);

      if (allSame) {
        _mode = DoseMode.daily;
        _daily.dispose();
        _daily = _draftsFrom(all.first);
      } else if ((wdSame || wdAllEmpty) &&
          (weSame || weAllEmpty) &&
          !(wdAllEmpty && weAllEmpty)) {
        _mode = DoseMode.weekdayWeekend;
        if (wdSame) {
          _weekday.dispose();
          _weekday = _draftsFrom(wd.first);
        }
        if (weSame) {
          _weekend.dispose();
          _weekend = _draftsFrom(we.first);
        }
      } else {
        _mode = DoseMode.custom;
        for (var i = 0; i < 7; i++) {
          final slots = m.slotsForWeekday(i + 1);
          _customEnabled[i] = slots.isNotEmpty;
          if (slots.isNotEmpty) {
            _customDays[i].dispose();
            _customDays[i] = _draftsFrom(slots);
          }
        }
      }
    }
  }

  _GroupDraft _draftsFrom(List<DoseSlot> slots) {
    return _GroupDraft(
      slots: slots
          .map((s) => _SlotDraft(doseText: formatDose(s.dose), time: s.time))
          .toList(),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _unitCtrl.dispose();
    _noteCtrl.dispose();
    _voiceTextCtrl.dispose();
    _totalStockCtrl.dispose();
    _remainingStockCtrl.dispose();
    _stockPerDoseCtrl.dispose();
    _lowStockCtrl.dispose();
    _weekday.dispose();
    _weekend.dispose();
    _daily.dispose();
    for (final g in _customDays) {
      g.dispose();
    }
    super.dispose();
  }

  String get _unit {
    if (_selectedUnit != 'Özel') return _selectedUnit;
    final t = _unitCtrl.text.trim();
    return t.isEmpty ? 'mg' : t;
  }

  List<DoseSlot> _collectGroup(_GroupDraft group) {
    final result = <DoseSlot>[];
    for (final slot in group.slots) {
      final dose = double.tryParse(slot.dose.text.trim().replaceAll(',', '.'));
      if (dose != null && dose > 0) {
        final item = DoseSlot(time: slot.time, dose: dose);
        if (!result.contains(item)) {
          result.add(item);
        }
      }
    }
    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }

  Map<int, List<DoseSlot>> _collectSchedule() {
    final schedule = <int, List<DoseSlot>>{};
    switch (_mode) {
      case DoseMode.weekdayWeekend:
        final wd = _collectGroup(_weekday);
        final we = _collectGroup(_weekend);
        if (wd.isNotEmpty) for (var d = 1; d <= 5; d++) { schedule[d] = wd; }
        if (we.isNotEmpty) for (var d = 6; d <= 7; d++) { schedule[d] = we; }
      case DoseMode.daily:
        final slots = _collectGroup(_daily);
        if (slots.isNotEmpty) {
          for (var d = 1; d <= 7; d++) { schedule[d] = slots; }
        }
      case DoseMode.custom:
        for (var i = 0; i < 7; i++) {
          if (!_customEnabled[i]) continue;
          final slots = _collectGroup(_customDays[i]);
          if (slots.isNotEmpty) schedule[i + 1] = slots;
        }
    }
    return schedule;
  }

  double? _parseOptionalNumber(String text) {
    final clean = text.trim().replaceAll(',', '.');
    if (clean.isEmpty) return null;
    return double.tryParse(clean);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final schedule = _collectSchedule();
    if (schedule.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('En az bir gün için geçerli bir doz girin.')),
      );
      return;
    }

    final parsedTotal = _parseOptionalNumber(_totalStockCtrl.text);
    final parsedRemaining = _parseOptionalNumber(_remainingStockCtrl.text);
    final hasStock = parsedTotal != null || parsedRemaining != null;
    final totalStock = hasStock ? (parsedTotal ?? parsedRemaining) : null;
    final remainingStock = hasStock ? (parsedRemaining ?? parsedTotal) : null;
    final parsedPerDose = _parseOptionalNumber(_stockPerDoseCtrl.text);
    final stockPerDose =
        (parsedPerDose != null && parsedPerDose > 0) ? parsedPerDose : 1.0;
    final lowStockThreshold =
        hasStock ? _parseOptionalNumber(_lowStockCtrl.text) : null;

    final med = Medication(
      id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: _nameCtrl.text.trim(),
      unit: _unit,
      schedule: schedule,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      voiceText:
          _voiceTextCtrl.text.trim().isEmpty ? null : _voiceTextCtrl.text.trim(),
      totalStock: totalStock,
      remainingStock: remainingStock,
      stockPerDose: stockPerDose,
      lowStockThreshold: lowStockThreshold,
    );
    Navigator.of(context).pop(med);
  }

  void _insertPlaceholder(String token) {
    final current = _voiceTextCtrl.text;
    final spacer = current.isEmpty || current.endsWith(' ') ? '' : ' ';
    final updated = '$current$spacer$token';
    _voiceTextCtrl.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: updated.length),
    );
    setState(() {});
  }

  Future<void> _testVoice() async {
    final schedule = _collectSchedule();
    final firstSlot = schedule.values.expand((e) => e).firstOrNull ??
        DoseSlot(time: '08:00', dose: 125);
    final name = _nameCtrl.text.trim().isEmpty ? 'Örnek İlaç' : _nameCtrl.text.trim();
    final template = _voiceTextCtrl.text.trim().isEmpty
        ? widget.defaultVoiceTemplate
        : _voiceTextCtrl.text.trim();
    final text = renderVoiceTemplate(
      template,
      name: name,
      dose: firstSlot.dose,
      unit: _unit,
      time: firstSlot.time,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
    );
    await ReminderService.instance.speakNow(
      text,
      voiceGender: widget.voiceGender,
    );
  }

  Future<String?> _pickTime(String initialTime) async {
    final parts = initialTime.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts.first) ?? 8,
      minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: 'İçme saati',
      cancelText: 'İptal',
      confirmText: 'Tamam',
    );
    if (picked == null) return null;
    return '${picked.hour.toString().padLeft(2, '0')}:'
        '${picked.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'İlaç Ekle' : 'İlaç Düzenle'),
        actions: [
          TextButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: const Text('Kaydet'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'İlaç adı',
                hintText: 'Örn. Levotiroksin, D vitamini...',
                prefixIcon: Icon(Icons.medication_outlined),
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'İlaç adı gerekli'
                  : null,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _selectedUnit,
                    decoration: const InputDecoration(
                      labelText: 'Birim',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      ..._kUnits.map(
                        (u) => DropdownMenuItem(value: u, child: Text(u)),
                      ),
                      const DropdownMenuItem(value: 'Özel', child: Text('Özel...')),
                    ],
                    onChanged: (v) => setState(() => _selectedUnit = v ?? 'mg'),
                  ),
                ),
                if (_selectedUnit == 'Özel') ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _unitCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Birim adı',
                        hintText: 'örn. çay kaşığı',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 24),
            Text('Dozaj Programı', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Her saat için ayrı doz belirleyebilirsin (örn. sabah/akşam).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Hafta içi / Sonu'),
                  selected: _mode == DoseMode.weekdayWeekend,
                  onSelected: (_) => setState(() => _mode = DoseMode.weekdayWeekend),
                ),
                ChoiceChip(
                  label: const Text('Her gün aynı'),
                  selected: _mode == DoseMode.daily,
                  onSelected: (_) => setState(() => _mode = DoseMode.daily),
                ),
                ChoiceChip(
                  label: const Text('Güne özel'),
                  selected: _mode == DoseMode.custom,
                  onSelected: (_) => setState(() => _mode = DoseMode.custom),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_mode == DoseMode.weekdayWeekend) ...[
              _slotEditorCard('Hafta içi (Pzt – Cum)', 'Boş bırakırsan bu günlerde içilmez', _weekday, '125'),
              const SizedBox(height: 12),
              _slotEditorCard('Hafta sonu (Cmt – Paz)', 'Boş bırakırsan bu günlerde içilmez', _weekend, '150'),
            ] else if (_mode == DoseMode.daily) ...[
              _slotEditorCard('Her gün (Pzt – Paz)', 'Tüm günlerde aynı saat ve dozlar', _daily, '125'),
            ] else ...[
              for (var i = 0; i < 7; i++) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _customEnabled[i],
                          title: Text(kWeekdayNames[i]),
                          onChanged: (v) =>
                              setState(() => _customEnabled[i] = v ?? false),
                        ),
                        if (_customEnabled[i]) ...[
                          const SizedBox(height: 4),
                          _slotEditor(null, _customDays[i], '125', showTitle: false),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Not (isteğe bağlı)',
                hintText: 'Örn. yemekten sonra, aç karnına...',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Stok Takibi (isteğe bağlı)',
                          style: theme.textTheme.titleSmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Toplam ilaç miktarını girersen her "İçtim" işaretinde kalan adet otomatik düşer.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _totalStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Toplam miktar',
                              hintText: 'Örn. 30',
                              suffixText: 'adet',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return null;
                              final n = _parseOptionalNumber(v);
                              if (n == null || n <= 0) {
                                return 'Geçerli sayı girin';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _remainingStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Kalan miktar',
                              hintText: 'Boşsa toplam',
                              suffixText: 'adet',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return null;
                              final n = _parseOptionalNumber(v);
                              if (n == null || n < 0) {
                                return 'Geçerli sayı girin';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _stockPerDoseCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Her dozda düşen',
                              hintText: '1',
                              suffixText: 'adet',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return null;
                              final n = _parseOptionalNumber(v);
                              if (n == null || n <= 0) {
                                return '0\'dan büyük olmalı';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _lowStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Uyarı eşiği',
                              hintText: '5',
                              suffixText: 'adet',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return null;
                              final n = _parseOptionalNumber(v);
                              if (n == null || n < 0) {
                                return 'Geçerli sayı girin';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Bu ilaca özel sesli metin',
                          style: theme.textTheme.titleSmall,
                        ),
                        TextButton.icon(
                          onPressed: _testVoice,
                          icon: const Icon(Icons.volume_up_outlined, size: 18),
                          label: const Text('Dinle'),
                        ),
                      ],
                    ),
                    Text(
                      'Boş bırakırsan genel sesli okuma metni kullanılır.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _voiceTextCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Okunacak metin (isteğe bağlı)',
                        hintText:
                            'Örn. Bugün {ilac} ilacından {doz} {birim} içeceksin.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: const ['{ilac}', '{doz}', '{birim}', '{saat}', '{not}']
                          .map(
                            (token) => ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text('+ $token'),
                              onPressed: () => _insertPlaceholder(token),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Kaydet'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _slotEditorCard(
    String title,
    String subtitle,
    _GroupDraft group,
    String hint,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            _slotEditor(title, group, hint, showTitle: false),
          ],
        ),
      ),
    );
  }

  Widget _slotEditor(
    String? title,
    _GroupDraft group,
    String hint, {
    required bool showTitle,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showTitle && title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title, style: theme.textTheme.titleSmall),
          ),
        for (var i = 0; i < group.slots.length; i++) ...[
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await _pickTime(group.slots[i].time);
                  if (picked != null && mounted) {
                    setState(() => group.slots[i].time = picked);
                  }
                },
                icon: const Icon(Icons.schedule, size: 16),
                label: Text(group.slots[i].time),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: group.slots[i].dose,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: InputDecoration(
                    hintText: hint,
                    suffixText: _unit,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final d = double.tryParse(v.trim().replaceAll(',', '.'));
                    return (d == null || d <= 0) ? 'Geçerli doz girin' : null;
                  },
                ),
              ),
              IconButton(
                tooltip: 'Bu saati kaldır',
                onPressed: () => setState(() {
                  if (group.slots.length > 1) {
                    group.slots[i].dispose();
                    group.slots.removeAt(i);
                  } else {
                    group.slots[i].dose.clear();
                    group.slots[i].time = '08:00';
                  }
                }),
                icon: const Icon(Icons.remove_circle_outline),
              ),
            ],
          ),
          if (i < group.slots.length - 1) const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () async {
                final picked = await _pickTime('20:00');
                if (picked != null && mounted) {
                  setState(() => group.slots.add(_SlotDraft(time: picked)));
                }
              },
              icon: const Icon(Icons.add_alarm_outlined, size: 18),
              label: const Text('Saat ekle'),
            ),
            ...['08:00', '20:00'].map(
              (preset) => ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text('+ $preset'),
                onPressed: () {
                  if (group.slots.any((s) => s.time == preset)) return;
                  setState(() => group.slots.add(_SlotDraft(time: preset)));
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
