import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ilac_takip/main.dart';
import 'package:ilac_takip/med_form.dart';
import 'package:ilac_takip/models.dart';
import 'package:ilac_takip/screens.dart';

void main() {
  test('Hafta içi / hafta sonu ve çoklu saat dozları doğru seçilir', () {
    final med = Medication(
      id: '1',
      name: 'Levotiroksin',
      unit: 'mg',
      schedule: {
        for (var d = 1; d <= 5; d++)
          d: [
            DoseSlot(time: '08:00', dose: 125),
            DoseSlot(time: '20:00', dose: 25),
          ],
        6: [DoseSlot(time: '09:00', dose: 150)],
        7: [DoseSlot(time: '09:00', dose: 150)],
      },
    );

    // 2026-12-28 Pazartesi, 2026-12-26 Cumartesi
    expect(med.slotsForDate(DateTime(2026, 12, 28)).length, 2);
    expect(med.totalForWeekday(1), 150);
    expect(med.dayDoseLabel(1), '125+25');
    expect(med.timesLabel(1), '08:00 + 20:00');
    expect(med.slotsForDate(DateTime(2026, 12, 26)).single.dose, 150);
    expect(doseText(med.slotsForDate(DateTime(2026, 12, 26)).single.dose, med.unit),
        '150 mg');
  });

  test('v1 veri formatı yeni çoklu saat formatına taşınır', () {
    final legacy = {
      'id': 'm1',
      'name': 'D Vitamini',
      'unit': 'mg',
      'doses': {'1': 125, '7': 150},
      'time': '08:00',
    };
    final med = Medication.fromJson(legacy);
    expect(med.slotsForWeekday(1).single.time, '08:00');
    expect(med.slotsForWeekday(1).single.dose, 125);
    expect(med.slotsForWeekday(7).single.dose, 150);
  });

  test('Veri JSON ile kaydedilip geri yüklenir ve bozuk kayıtları atlar', () {
    final date = DateTime(2026, 12, 27);
    final slot = DoseSlot(time: '20:00', dose: 150);
    final med = Medication(
      id: 'm1',
      name: 'D Vitamini',
      unit: 'mg',
      schedule: {7: [slot]},
    );
    final data = AppData(
      medications: [med],
      taken: {
        dateKey(date): [
          TakenRecord(
            medicationId: 'm1',
            slotKey: slotKeyOf(med, date, slot),
            name: 'D Vitamini',
            dose: 150,
            unit: 'mg',
            time: '20:00',
          ),
        ],
      },
      remindersEnabled: false,
    );

    final json = data.toJson();
    (json['taken'] as Map<String, dynamic>)[dateKey(date)].add({'broken': true});

    final restored = AppData.fromJson(json);
    expect(restored.medications.single.slotsForWeekday(7).single.time, '20:00');
    expect(restored.takenOn(date).length, 1);
    expect(restored.takenOn(date).single.label, '150 mg');
    expect(restored.isTakenByKey(date, slotKeyOf(med, date, slot)), isTrue);
    expect(restored.remindersEnabled, isFalse);
  });

  test('Sesli okuma şablonu ve ilaca özel metin doğru oluşturulur', () {
    final slot = DoseSlot(time: '08:00', dose: 125);
    final medDefault = Medication(
      id: 'm1',
      name: 'Levotiroksin',
      unit: 'mg',
      schedule: {1: [slot]},
      note: 'aç karnına',
    );
    expect(
      buildVoiceMessage(medDefault, slot, kDefaultVoiceTemplate),
      'İlaç zamanı. Bugün Levotiroksin ilacından 125 miligram içeceksin.',
    );

    final medCustom = Medication(
      id: 'm2',
      name: 'D Vitamini',
      unit: 'damla',
      schedule: {1: [DoseSlot(time: '09:30', dose: 5)]},
      note: 'kahvaltıdan sonra',
      voiceText: 'Saat {saat}: {ilac} {doz} {birim}, {not}!',
    );
    expect(
      buildVoiceMessage(medCustom, DoseSlot(time: '09:30', dose: 5), kDefaultVoiceTemplate),
      'Saat 09:30: D Vitamini 5 damla, kahvaltıdan sonra!',
    );
  });

  testWidgets('İlk kurulum izin ekranı açılır, geçilince İlaç Ekle formu çökmeden açılır',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const IlacTakipApp());
    await tester.pumpAndSettle();

    expect(find.text('İlk Kurulum ve İzinler'), findsOneWidget);
    await tester.tap(find.text('Atla'));
    await tester.pumpAndSettle();

    expect(find.text('Bugün içilecekler'), findsOneWidget);
    expect(find.text('Okunacak metni düzenle'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('İlaç Ekle'), findsOneWidget);
  });

  testWidgets('Mevcut ilaç düzenleme formu günlük ve hafta içi/sonu modlarını doğru açar',
      (tester) async {
    final dailyMed = Medication.fromJson(
      Medication(
        id: 'd1',
        name: 'B12',
        unit: 'mg',
        schedule: {
          for (var d = 1; d <= 7; d++) d: [DoseSlot(time: '09:00', dose: 500)],
        },
      ).toJson(),
    );

    await tester.pumpWidget(
      MaterialApp(home: MedicationFormPage(key: ValueKey(dailyMed.id), existing: dailyMed)),
    );
    await tester.pumpAndSettle();

    final dailyChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Her gün aynı'),
    );
    expect(dailyChip.selected, isTrue);

    final wwMed = Medication.fromJson(
      Medication(
        id: 'w1',
        name: 'Levotiroksin',
        unit: 'mg',
        schedule: {
          for (var d = 1; d <= 5; d++) d: [DoseSlot(time: '08:00', dose: 125)],
          for (var d = 6; d <= 7; d++) d: [DoseSlot(time: '08:00', dose: 150)],
        },
      ).toJson(),
    );

    await tester.pumpWidget(
      MaterialApp(home: MedicationFormPage(key: ValueKey(wwMed.id), existing: wwMed)),
    );
    await tester.pumpAndSettle();

    final wwChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Hafta içi / Sonu'),
    );
    expect(wwChip.selected, isTrue);
  });

  test('Stok takibi: içildi işaretlenince düşer, geri alınınca iade edilir ve düşük stok uyarısı verir', () {
    final date = DateTime(2026, 12, 27);
    final slot = DoseSlot(time: '08:00', dose: 125);
    final med = Medication(
      id: 's1',
      name: 'Levotiroksin',
      unit: 'mg',
      schedule: {7: [slot]},
      totalStock: 30,
      remainingStock: 6,
      stockPerDose: 1,
      lowStockThreshold: 5,
    );
    var data = AppData(medications: [med], taken: const {});
    final item = ScheduledItem(med: med, slot: slot, date: date);

    expect(med.isLowStock, isFalse);
    expect(med.stockSummary, '6 / 30 adet');

    // İçildi işaretle -> kalan 5 olur ve düşük stok uyarısı aktifleşir
    toggleTaken(data, (next) => data = next, item);
    expect(data.medications.single.effectiveRemaining, 5);
    expect(data.medications.single.isLowStock, isTrue);
    expect(data.medications.single.needsStockWarning, isTrue);
    expect(data.takenOn(date).single.deductedStock, 1);

    // JSON ile kaydedilip geri yüklenince stok bilgileri korunur
    final restored = AppData.fromJson(data.toJson());
    expect(restored.medications.single.totalStock, 30);
    expect(restored.medications.single.remainingStock, 5);
    expect(restored.medications.single.lowStockThreshold, 5);

    // Geri al -> kalan tekrar 6 olur
    toggleTaken(data, (next) => data = next, item);
    expect(data.medications.single.effectiveRemaining, 6);
    expect(data.medications.single.isLowStock, isFalse);
    expect(data.takenOn(date), isEmpty);
  });

  testWidgets('Düşük stok uyarısı Bugün ekranında gösterilir', (tester) async {
    final now = DateTime.now();
    final med = Medication(
      id: 'low1',
      name: 'B12 Vitamini',
      unit: 'tablet',
      schedule: {
        now.weekday: [DoseSlot(time: '09:00', dose: 1)],
      },
      totalStock: 30,
      remainingStock: 3,
      stockPerDose: 1,
      lowStockThreshold: 5,
    );
    final data = AppData(
      medications: [med],
      taken: const {},
      onboardingCompleted: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TodayScreen(
          data: data,
          onUpdate: (_) {},
          onAdd: () {},
          onToggleReminders: () {},
          onOpenPermissions: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Düşük Stok Uyarısı'), findsOneWidget);
    expect(find.textContaining('B12 Vitamini: 3 adet kaldı'), findsOneWidget);
    expect(find.text('Kalan: 3 adet'), findsOneWidget);
  });

  test('Ses cinsiyeti (kadın/erkek) JSON ile kaydedilip geri yüklenir', () {
    final maleData = AppData(
      medications: const [],
      taken: const {},
      voiceGender: kVoiceGenderMale,
    );
    final restored = AppData.fromJson(maleData.toJson());
    expect(restored.voiceGender, kVoiceGenderMale);

    // Eski verilerde voiceGender yoksa varsayılan kadın olur
    final legacy = AppData.fromJson(<String, dynamic>{
      'medications': <dynamic>[],
      'taken': <String, dynamic>{},
    });
    expect(legacy.voiceGender, kVoiceGenderFemale);
  });

  testWidgets('Bugün ekranında Kadın sesi ve Erkek sesi seçilebilir', (tester) async {
    var data = AppData(
      medications: const [],
      taken: const {},
      remindersEnabled: true,
      voiceEnabled: true,
      voiceGender: kVoiceGenderFemale,
      onboardingCompleted: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => TodayScreen(
            data: data,
            onUpdate: (next) => setState(() => data = next),
            onAdd: () {},
            onToggleReminders: () {},
            onOpenPermissions: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kadın sesi'), findsOneWidget);
    expect(find.text('Erkek sesi'), findsOneWidget);

    await tester.tap(find.text('Erkek sesi'));
    await tester.pumpAndSettle();
    expect(data.voiceGender, kVoiceGenderMale);
  });
}
