const List<String> kWeekdayNames = [
  'Pzt',
  'Sal',
  'Çar',
  'Per',
  'Cum',
  'Cmt',
  'Paz',
];

const List<String> kTurkishMonths = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];

const List<String> kTurkishWeekdays = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String formatTurkishDate(DateTime d) =>
    '${d.day} ${kTurkishMonths[d.month - 1]} ${d.year}, ${kTurkishWeekdays[d.weekday - 1]}';

String formatShortDate(DateTime d) =>
    '${d.day} ${kTurkishMonths[d.month - 1]} · ${kWeekdayNames[d.weekday - 1]}';

String formatDose(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
}

const String kDefaultVoiceTemplate =
    'İlaç zamanı. Bugün {ilac} ilacından {doz} {birim} içeceksin.';

String spokenUnit(String unit) {
  switch (unit.trim().toLowerCase()) {
    case 'mg':
      return 'miligram';
    case 'ml':
      return 'mililitre';
    case 'mcg':
      return 'mikrogram';
    case 'g':
    case 'gr':
      return 'gram';
    default:
      return unit.trim();
  }
}

String renderVoiceTemplate(
  String template, {
  required String name,
  required double dose,
  required String unit,
  required String time,
  String? note,
}) {
  final raw = template.trim().isEmpty ? kDefaultVoiceTemplate : template.trim();
  return raw
      .replaceAll('{ilac}', name.trim())
      .replaceAll('{doz}', formatDose(dose))
      .replaceAll('{birim}', spokenUnit(unit))
      .replaceAll('{saat}', time)
      .replaceAll('{not}', note?.trim() ?? '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String buildVoiceMessage(
  Medication med,
  DoseSlot slot,
  String defaultTemplate,
) {
  final template = (med.voiceText != null && med.voiceText!.trim().isNotEmpty)
      ? med.voiceText!.trim()
      : defaultTemplate;
  return renderVoiceTemplate(
    template,
    name: med.name,
    dose: slot.dose,
    unit: med.unit,
    time: slot.time,
    note: med.note,
  );
}

String doseText(double dose, String unit) => '${formatDose(dose)} $unit';

/// Bir gün içindeki tek bir içme zamanı ve dozu (örn. 08:00 → 125 mg).
class DoseSlot {
  final String time; // "HH:MM"
  final double dose;

  DoseSlot({required this.time, required this.dose});

  String label(String unit) => '$time · ${doseText(dose, unit)}';

  Map<String, dynamic> toJson() => {'time': time, 'dose': dose};

  factory DoseSlot.fromJson(Map<String, dynamic> json) {
    final dose = (json['dose'] as num?)?.toDouble() ?? 0;
    final time = json['time'] as String? ?? '08:00';
    return DoseSlot(time: time, dose: dose);
  }

  @override
  bool operator ==(Object other) =>
      other is DoseSlot && other.time == time && other.dose == dose;

  @override
  int get hashCode => Object.hash(time, dose);
}

/// schedule anahtarları 1=Pazartesi ... 7=Pazar'dır (DateTime.weekday ile aynı).
class Medication {
  final String id;
  final String name;
  final String unit;
  final Map<int, List<DoseSlot>> schedule;
  final String? note;
  final String? voiceText;
  final double? totalStock;
  final double? remainingStock;
  final double stockPerDose;
  final double? lowStockThreshold;

  Medication({
    required this.id,
    required this.name,
    required this.unit,
    required this.schedule,
    this.note,
    this.voiceText,
    this.totalStock,
    this.remainingStock,
    this.stockPerDose = 1,
    this.lowStockThreshold,
  });

  bool get hasStock => totalStock != null || remainingStock != null;

  double get effectiveRemaining => remainingStock ?? totalStock ?? 0;

  double get effectiveTotal => totalStock ?? remainingStock ?? 0;

  double get stockRatio => effectiveTotal > 0
      ? (effectiveRemaining / effectiveTotal).clamp(0.0, 1.0)
      : 0.0;

  bool get isOutOfStock => hasStock && effectiveRemaining <= 0;

  bool get isLowStock =>
      hasStock &&
      !isOutOfStock &&
      lowStockThreshold != null &&
      effectiveRemaining <= lowStockThreshold!;

  bool get needsStockWarning => isOutOfStock || isLowStock;

  String get stockSummary {
    final rem = formatDose(effectiveRemaining);
    if (totalStock != null && totalStock! > 0) {
      return '$rem / ${formatDose(totalStock!)} adet';
    }
    return '$rem adet';
  }

  Medication copyWith({
    String? id,
    String? name,
    String? unit,
    Map<int, List<DoseSlot>>? schedule,
    String? note,
    String? voiceText,
    double? totalStock,
    double? remainingStock,
    double? stockPerDose,
    double? lowStockThreshold,
    bool clearStock = false,
  }) {
    return Medication(
      id: id ?? this.id,
      name: name ?? this.name,
      unit: unit ?? this.unit,
      schedule: schedule ?? this.schedule,
      note: note ?? this.note,
      voiceText: voiceText ?? this.voiceText,
      totalStock: clearStock ? null : (totalStock ?? this.totalStock),
      remainingStock:
          clearStock ? null : (remainingStock ?? this.remainingStock),
      stockPerDose: stockPerDose ?? this.stockPerDose,
      lowStockThreshold:
          clearStock ? null : (lowStockThreshold ?? this.lowStockThreshold),
    );
  }

  List<DoseSlot> slotsForWeekday(int weekday) => schedule[weekday] ?? const [];

  List<DoseSlot> slotsForDate(DateTime date) => slotsForWeekday(date.weekday);

  double totalForWeekday(int weekday) =>
      slotsForWeekday(weekday).fold(0.0, (sum, s) => sum + s.dose);

  bool hasDoseOn(int weekday) => slotsForWeekday(weekday).isNotEmpty;

  String dayDoseLabel(int weekday) {
    final slots = slotsForWeekday(weekday);
    if (slots.isEmpty) return '—';
    if (slots.length == 1) return formatDose(slots.first.dose);
    return slots.map((s) => formatDose(s.dose)).join('+');
  }

  String timesLabel(int weekday) =>
      slotsForWeekday(weekday).map((s) => s.time).join(' + ');

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'unit': unit,
        'schedule': schedule.map(
          (day, slots) => MapEntry(day.toString(), slots.map((s) => s.toJson()).toList()),
        ),
        'note': note,
        'voiceText': voiceText,
        if (totalStock != null) 'totalStock': totalStock,
        if (remainingStock != null) 'remainingStock': remainingStock,
        if (stockPerDose != 1) 'stockPerDose': stockPerDose,
        if (lowStockThreshold != null) 'lowStockThreshold': lowStockThreshold,
      };

  factory Medication.fromJson(Map<String, dynamic> json) {
    final schedule = <int, List<DoseSlot>>{};
    (json['schedule'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      final day = int.tryParse(k);
      if (day == null || day < 1 || day > 7 || v is! List<dynamic>) return;
      final slots = <DoseSlot>[];
      for (final item in v) {
        if (item is Map<String, dynamic>) {
          final slot = DoseSlot.fromJson(item);
          if (slot.dose > 0) slots.add(slot);
        }
      }
      if (slots.isNotEmpty) schedule[day] = slots;
    });

    // v1 formatından geçiş: tek doz + tek saat
    if (schedule.isEmpty && json['doses'] is Map<String, dynamic>) {
      final legacyTime = json['time'] as String? ?? '08:00';
      (json['doses'] as Map<String, dynamic>).forEach((k, v) {
        final day = int.tryParse(k);
        final dose = (v as num?)?.toDouble();
        if (day != null && day >= 1 && day <= 7 && dose != null && dose > 0) {
          schedule[day] = [DoseSlot(time: legacyTime, dose: dose)];
        }
      });
    }

    final totalStock = (json['totalStock'] as num?)?.toDouble();
    final remainingStock = (json['remainingStock'] as num?)?.toDouble();
    final stockPerDose = (json['stockPerDose'] as num?)?.toDouble() ?? 1;
    final lowStockThreshold = (json['lowStockThreshold'] as num?)?.toDouble();

    return Medication(
      id: json['id'] as String,
      name: json['name'] as String,
      unit: json['unit'] as String? ?? 'mg',
      schedule: schedule,
      note: json['note'] as String?,
      voiceText: json['voiceText'] as String?,
      totalStock: totalStock,
      remainingStock: remainingStock,
      stockPerDose: stockPerDose > 0 ? stockPerDose : 1,
      lowStockThreshold: lowStockThreshold,
    );
  }
}

/// Bir içim kaydı (ilaç silinse/düzenlense de geçmiş korunur).
class TakenRecord {
  final String medicationId;
  /// İlaç + saat + doz kombinasyonunu benzersiz kılan anahtar.
  final String slotKey;
  final String name;
  final double dose;
  final String unit;
  final String? time;
  final double? deductedStock;

  TakenRecord({
    required this.medicationId,
    required this.slotKey,
    required this.name,
    required this.dose,
    required this.unit,
    this.time,
    this.deductedStock,
  });

  String get label => doseText(dose, unit);

  Map<String, dynamic> toJson() => {
        'medicationId': medicationId,
        'slotKey': slotKey,
        'name': name,
        'dose': dose,
        'unit': unit,
        'time': time,
        if (deductedStock != null) 'deductedStock': deductedStock,
      };

  factory TakenRecord.fromJson(Map<String, dynamic> json) => TakenRecord(
        medicationId: json['medicationId'] as String,
        slotKey: json['slotKey'] as String? ?? '',
        name: json['name'] as String,
        dose: (json['dose'] as num).toDouble(),
        unit: json['unit'] as String? ?? 'mg',
        time: json['time'] as String?,
        deductedStock: (json['deductedStock'] as num?)?.toDouble(),
      );
}

const String kVoiceGenderFemale = 'female';
const String kVoiceGenderMale = 'male';

class AppData {
  final List<Medication> medications;
  /// "yyyy-MM-dd" -> içilen ilaç kayıtları
  final Map<String, List<TakenRecord>> taken;
  final bool remindersEnabled;
  final bool voiceEnabled;
  final String voiceTemplate;
  final String voiceGender;
  final bool onboardingCompleted;

  AppData({
    required this.medications,
    required this.taken,
    this.remindersEnabled = true,
    this.voiceEnabled = true,
    this.voiceTemplate = kDefaultVoiceTemplate,
    this.voiceGender = kVoiceGenderFemale,
    this.onboardingCompleted = false,
  });

  List<TakenRecord> takenOn(DateTime date) => taken[dateKey(date)] ?? const [];

  bool isTakenByKey(DateTime date, String slotKey) =>
      takenOn(date).any((r) => r.slotKey == slotKey);

  AppData copyWith({
    List<Medication>? medications,
    Map<String, List<TakenRecord>>? taken,
    bool? remindersEnabled,
    bool? voiceEnabled,
    String? voiceTemplate,
    String? voiceGender,
    bool? onboardingCompleted,
  }) {
    return AppData(
      medications: medications ?? this.medications,
      taken: taken ?? this.taken,
      remindersEnabled: remindersEnabled ?? this.remindersEnabled,
      voiceEnabled: voiceEnabled ?? this.voiceEnabled,
      voiceTemplate: voiceTemplate ?? this.voiceTemplate,
      voiceGender: voiceGender ?? this.voiceGender,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
    );
  }

  Map<String, dynamic> toJson() => {
        'medications': medications.map((m) => m.toJson()).toList(),
        'taken': taken.map((k, v) =>
            MapEntry(k, v.map((r) => r.toJson()).toList())),
        'remindersEnabled': remindersEnabled,
        'voiceEnabled': voiceEnabled,
        'voiceTemplate': voiceTemplate,
        'voiceGender': voiceGender,
        'onboardingCompleted': onboardingCompleted,
      };

  factory AppData.fromJson(Map<String, dynamic> json) {
    final meds = <Medication>[];
    for (final item in (json['medications'] as List<dynamic>? ?? [])) {
      if (item is Map<String, dynamic>) {
        try {
          meds.add(Medication.fromJson(item));
        } catch (_) {
          // Bozuk kayıtları atla
        }
      }
    }
    final taken = <String, List<TakenRecord>>{};
    (json['taken'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      if (v is List<dynamic>) {
        final records = <TakenRecord>[];
        for (final item in v) {
          if (item is Map<String, dynamic>) {
            try {
              records.add(TakenRecord.fromJson(item));
            } catch (_) {
              // Bozuk içim kaydını atla
            }
          }
        }
        if (records.isNotEmpty) taken[k] = records;
      }
    });
    final rawGender = json['voiceGender'] as String?;
    final voiceGender =
        rawGender == kVoiceGenderMale ? kVoiceGenderMale : kVoiceGenderFemale;
    return AppData(
      medications: meds,
      taken: taken,
      remindersEnabled: json['remindersEnabled'] as bool? ?? true,
      voiceEnabled: json['voiceEnabled'] as bool? ?? true,
      voiceTemplate: json['voiceTemplate'] as String? ?? kDefaultVoiceTemplate,
      voiceGender: voiceGender,
      onboardingCompleted:
          json['onboardingCompleted'] as bool? ?? meds.isNotEmpty,
    );
  }
}

/// Bir ilacın belirli bir gündeki tek bir dozunu benzersiz tanımlar.
String slotKeyOf(Medication med, DateTime date, DoseSlot slot) =>
    '${med.id}|${dateKey(date)}|${slot.time}|${formatDose(slot.dose)}';
