import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// Translates internal assistance category keys to plain Indonesian labels.
String helpCategoryLabel(String category) => switch (category.toLowerCase()) {
  'mobility' => 'Bantuan mobilitas dan kendaraan',
  'transport' => 'Kendaraan evakuasi atau jemputan',
  'assistance' => 'Pendampingan lansia, disabilitas, atau anak',
  'information_access' => 'Akses informasi titik kumpul',
  'other' => 'Kebutuhan pendampingan lainnya',
  _ => 'Kebutuhan pendampingan',
};

/// Extracts a human-friendly house number from a household local code, e.g.
/// `RT01-HH03` or `RT01-003` -> `No. 03`.
String? extractHouseNumber(String localCode) {
  final match = RegExp(r'(\d+)\s*$').firstMatch(localCode.trim());
  if (match == null) return null;
  final raw = match.group(1)!;
  final parsed = int.tryParse(raw);
  if (parsed == null) return null;
  return 'Rumah No. ${parsed.toString().padLeft(2, '0')}';
}

/// Formats a household title using the first active member's name when available
/// instead of a monotonous generic code.
String householdDisplayTitle(
  HouseholdView household,
  List<ResidentView> members,
) {
  final firstNamed = members
      .map((m) => m.displayName.trim())
      .where((name) => name.isNotEmpty)
      .firstOrNull;
  if (firstNamed != null) {
    return 'Keluarga $firstNamed';
  }
  return displayHouseholdCode(household.localCode);
}

/// Resolves a subject (resident or household) into a human-friendly name using
/// the currently loaded roster instead of raw local codes.
String resolveSubjectDisplayName(
  AppController controller,
  String subjectKind,
  String subjectId,
  String fallbackLabel,
) {
  if (subjectKind.toLowerCase() == 'household') {
    final hh = controller.households
        .where((h) => h.id == subjectId)
        .firstOrNull;
    final members = controller.scopedResidents
        .where((r) => r.householdId == subjectId && r.active)
        .toList(growable: false);
    if (hh != null) {
      final title = householdDisplayTitle(hh, members);
      final houseNo = extractHouseNumber(hh.localCode);
      return houseNo != null ? '$title · $houseNo' : title;
    }
    if (members.isNotEmpty) {
      return 'Keluarga ${members.first.displayName}';
    }
    return displayHouseholdCode(fallbackLabel);
  }
  final resident = controller.scopedResidents
      .where((r) => r.id == subjectId)
      .firstOrNull;
  if (resident != null && resident.displayName.trim().isNotEmpty) {
    return '${resident.displayName} (${resident.areaLabel})';
  }
  return displaySubjectName(subjectKind, fallbackLabel);
}

/// Formats subject labels cleanly for lay users without leaking internal codes.
String displaySubjectName(String subjectKind, String subjectLabel) {
  if (subjectKind.toLowerCase() == 'household') {
    return displayHouseholdCode(subjectLabel);
  }
  return subjectLabel.trim().isEmpty ? 'Warga terdaftar' : subjectLabel.trim();
}

enum _HouseholdFilter { all, unconfirmed, pending, confirmed }

/// WBS 3.02 / UI21 & UI22: Household roster view with independent cycle ack,
/// local pending separation, household detail modal, and proactive outreach.
class CoordinatorHouseholdsSection extends StatefulWidget {
  const CoordinatorHouseholdsSection({
    super.key,
    required this.controller,
    required this.households,
    required this.onManageResident,
    required this.onFeedback,
  });

  final AppController controller;
  final List<HouseholdView> households;
  final Future<void> Function(ResidentView person) onManageResident;
  final void Function(String message) onFeedback;

  @override
  State<CoordinatorHouseholdsSection> createState() =>
      _CoordinatorHouseholdsSectionState();
}

class _CoordinatorHouseholdsSectionState
    extends State<CoordinatorHouseholdsSection> {
  _HouseholdFilter _statusFilter = _HouseholdFilter.all;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    bool matchesFilter(HouseholdView hh) => switch (_statusFilter) {
      _HouseholdFilter.all => true,
      _HouseholdFilter.unconfirmed =>
        !hh.acknowledgedCurrentCycle && !hh.hasPendingLocalAck,
      _HouseholdFilter.pending =>
        !hh.acknowledgedCurrentCycle && hh.hasPendingLocalAck,
      _HouseholdFilter.confirmed => hh.acknowledgedCurrentCycle,
    };

    final filtered = widget.households.where(matchesFilter).toList();
    final unconfirmedCount = widget.households
        .where((h) => !h.acknowledgedCurrentCycle && !h.hasPendingLocalAck)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip(
                context,
                key: const ValueKey('hh-filter-all'),
                label: 'Semua (${widget.households.length})',
                selected: _statusFilter == _HouseholdFilter.all,
                onTap: () =>
                    setState(() => _statusFilter = _HouseholdFilter.all),
              ),
              const SizedBox(width: 8),
              _filterChip(
                context,
                key: const ValueKey('hh-filter-unconfirmed'),
                label: 'Belum konfirmasi ($unconfirmedCount)',
                selected: _statusFilter == _HouseholdFilter.unconfirmed,
                onTap: () => setState(
                  () => _statusFilter = _HouseholdFilter.unconfirmed,
                ),
              ),
              const SizedBox(width: 8),
              _filterChip(
                context,
                key: const ValueKey('hh-filter-pending'),
                label: 'Menunggu terkirim',
                selected: _statusFilter == _HouseholdFilter.pending,
                onTap: () =>
                    setState(() => _statusFilter = _HouseholdFilter.pending),
              ),
              const SizedBox(width: 8),
              _filterChip(
                context,
                key: const ValueKey('hh-filter-confirmed'),
                label: 'Sudah terima',
                selected: _statusFilter == _HouseholdFilter.confirmed,
                onTap: () =>
                    setState(() => _statusFilter = _HouseholdFilter.confirmed),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          JagaSectionCard(
            child: Text(
              widget.households.isEmpty
                  ? 'Belum ada data keluarga pada cakupan akun ini.'
                  : 'Tidak ada keluarga yang cocok dengan filter saat ini.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final hh in filtered)
            Builder(
              builder: (context) {
                final members = controller.scopedResidents
                    .where((r) => r.householdId == hh.id && r.active)
                    .toList(growable: false);
                final title = householdDisplayTitle(hh, members);
                final houseNo = extractHouseNumber(hh.localCode);
                final subtitleParts = <String>[
                  hh.areaLabel,
                  ?houseNo,
                  '${hh.memberCount} anggota',
                ];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: JagaSectionCard(
                    padding: const EdgeInsets.all(16),
                    radius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: JagaStatusDot(
                                label: hh.acknowledgedCurrentCycle
                                    ? 'Sudah terima informasi'
                                    : hh.hasPendingLocalAck
                                    ? 'Menunggu terkirim'
                                    : 'Belum konfirmasi',
                                color: hh.acknowledgedCurrentCycle
                                    ? c.successText
                                    : hh.hasPendingLocalAck
                                    ? c.warningText
                                    : c.neutralText,
                              ),
                            ),
                            if (houseNo != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: c.brandTint,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  houseNo,
                                  style: tt.labelSmall?.copyWith(
                                    color: c.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(title, style: tt.titleMedium),
                        const SizedBox(height: 2),
                        Text(subtitleParts.join(' · '), style: tt.bodySmall),
                        if (members.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final member in members)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.neutralTint,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: c.borderHairline),
                                  ),
                                  child: Text(
                                    member.displayName,
                                    style: tt.labelSmall?.copyWith(
                                      color: c.textPrimary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              key: ValueKey('hh-detail-${hh.id}'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: () => showHouseholdDetailSheet(
                                context,
                                controller: controller,
                                household: hh,
                                onManageResident: widget.onManageResident,
                                onFeedback: widget.onFeedback,
                              ),
                              child: const Text('Detail keluarga'),
                            ),
                            if (controller.canManageRoster &&
                                !hh.acknowledgedCurrentCycle &&
                                !hh.hasPendingLocalAck)
                              FilledButton.tonal(
                                key: ValueKey('hh-outreach-${hh.id}'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: controller.isBusy
                                    ? null
                                    : () async {
                                        final res =
                                            await showCoordinatorAssignSheet(
                                              context,
                                              controller: controller,
                                              kind: 'OUTREACH',
                                              subjectKind: 'household',
                                              subjectId: hh.id,
                                              subjectLabel: title,
                                              purposeLabel:
                                                  'Penyampaian informasi',
                                              defaultReason:
                                                  'Belum terkonfirmasi pada siklus aktif',
                                            );
                                        if (res != null && mounted) {
                                          widget.onFeedback(
                                            'Penugasan kunjungan untuk $title tersimpan.',
                                          );
                                        }
                                      },
                                child: const Text('Tugaskan kunjungan'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }

  Widget _filterChip(
    BuildContext context, {
    Key? key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final c = context.jaga;
    return ChoiceChip(
      key: key,
      selected: selected,
      showCheckmark: true,
      checkmarkColor: c.primaryOnColor,
      backgroundColor: c.card,
      selectedColor: c.primary,
      side: BorderSide(color: selected ? c.primary : c.borderControl),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? c.primaryOnColor : c.textPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
      onSelected: (_) => onTap(),
    );
  }
}

/// WBS 3.02 / UI22: Household detail sheet showing cycle ack status, independent
/// per-person whereabouts & priority, plus outreach and profile links.
Future<void> showHouseholdDetailSheet(
  BuildContext context, {
  required AppController controller,
  required HouseholdView household,
  required Future<void> Function(ResidentView person) onManageResident,
  required void Function(String message) onFeedback,
}) {
  final c = context.jaga;
  final tt = Theme.of(context).textTheme;
  final members = controller.scopedResidents
      .where((r) => r.householdId == household.id)
      .toList();
  final familyRequests = controller.loadFamilyNameRequests(
    householdId: household.id,
  );

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                householdDisplayTitle(household, members),
                style: tt.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                [
                  household.areaLabel,
                  ?extractHouseNumber(household.localCode),
                ].join(' · '),
                style: tt.bodySmall,
              ),
              const SizedBox(height: 10),
              JagaStatusDot(
                label: household.acknowledgedCurrentCycle
                    ? 'Sudah menerima informasi terbaru'
                    : household.hasPendingLocalAck
                    ? 'Konfirmasi menunggu dikirim'
                    : 'Belum mengonfirmasi penerimaan informasi',
                color: household.acknowledgedCurrentCycle
                    ? c.successText
                    : household.hasPendingLocalAck
                    ? c.warningText
                    : c.neutralText,
              ),
              const SizedBox(height: 8),
              Text(
                'Keberadaan anggota dicatat satu per satu.',
                style: tt.bodySmall,
              ),
              if (!household.acknowledgedCurrentCycle &&
                  !household.hasPendingLocalAck)
                Text(
                  'Catat setelah keluarga menyatakan sudah menerima informasi terbaru.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
              if (controller.activeCycle case final cycle?
                  when controller.canManageRoster &&
                      !household.acknowledgedCurrentCycle &&
                      !household.hasPendingLocalAck)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: ValueKey('hh-record-confirmation-${household.id}'),
                    onPressed: () async {
                      final channel = await showDialog<String>(
                        context: sheetContext,
                        builder: (dialogContext) => SimpleDialog(
                          title: const Text(
                            'Bagaimana keluarga mengonfirmasi?',
                          ),
                          children: [
                            for (final (value, label) in const [
                              ('phone', 'Lewat telepon'),
                              ('wa_reply', 'Lewat balasan WhatsApp'),
                              ('visit', 'Saat kunjungan'),
                              ('radio_reply', 'Lewat radio'),
                            ])
                              SimpleDialogOption(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, value),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Text(label),
                                ),
                              ),
                          ],
                        ),
                      );
                      if (channel == null || !sheetContext.mounted) return;
                      final saved = await controller.confirmInformationReceipt(
                        householdId: household.id,
                        confirmationMethod: 'assisted',
                        channel: channel,
                        expectedCycleId: cycle.id,
                      );
                      if (!sheetContext.mounted) return;
                      if (saved) {
                        Navigator.pop(sheetContext);
                        onFeedback(
                          'Konfirmasi tersimpan dan menunggu dikirim.',
                        );
                      } else {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              controller.lastError ??
                                  'Konfirmasi belum tersimpan. Coba lagi.',
                            ),
                          ),
                        );
                      }
                    },
                    child: const Text('Catat konfirmasi'),
                  ),
                ),
              const SizedBox(height: 14),
              Text(
                'Anggota keluarga (${members.length})',
                style: tt.titleMedium,
              ),
              FutureBuilder<List<FamilyNameChangeRequest>?>(
                future: familyRequests,
                builder: (context, snapshot) {
                  final requests = snapshot.data ?? const [];
                  if (requests.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      Text('Pengajuan perubahan', style: tt.titleMedium),
                      for (final request in requests)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(request.proposedName),
                          subtitle: Text(
                            request.isAddNew
                                ? 'Tambah anggota keluarga'
                                : 'Koreksi nama anggota',
                          ),
                          trailing: request.status != 'PENDING'
                              ? Text(
                                  request.status == 'ACCEPTED'
                                      ? 'Disetujui'
                                      : 'Ditolak',
                                )
                              : TextButton(
                                  child: const Text('Periksa'),
                                  onPressed: () async {
                                    final decision = await showDialog<bool>(
                                      context: sheetContext,
                                      builder: (dialogContext) => AlertDialog(
                                        title: Text(
                                          'Pengajuan untuk ${request.proposedName}',
                                        ),
                                        content: Text(
                                          request.reason ??
                                              (request.isAddNew
                                                  ? 'Keluarga mengajukan penambahan anggota.'
                                                  : 'Keluarga mengajukan koreksi nama.'),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              false,
                                            ),
                                            child: const Text('Tolak'),
                                          ),
                                          FilledButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              true,
                                            ),
                                            child: const Text('Setujui'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (decision == null ||
                                        !sheetContext.mounted) {
                                      return;
                                    }
                                    final saved = await controller
                                        .reviewFamilyNameRequest(
                                          request.id,
                                          decision,
                                        );
                                    if (!sheetContext.mounted) return;
                                    if (saved) {
                                      Navigator.pop(sheetContext);
                                      onFeedback(
                                        decision
                                            ? 'Pengajuan disetujui.'
                                            : 'Pengajuan ditolak.',
                                      );
                                    } else {
                                      ScaffoldMessenger.of(
                                        sheetContext,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Keputusan belum tersimpan. Coba lagi.',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              if (members.isEmpty)
                const Text('Belum ada catatan anggota untuk keluarga ini.')
              else
                for (final person in members)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.neutralTint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  person.displayName,
                                  style: tt.titleMedium,
                                ),
                              ),
                              Text(
                                displayAgeBandLabel(person.ageBand),
                                style: tt.bodySmall,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            priorityLabel(person.priorityBand),
                            style: tt.bodySmall?.copyWith(
                              color: priorityColor(
                                context,
                                person.priorityBand,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            whereaboutsLabel(person.whereabouts),
                            style: tt.bodyMedium,
                          ),
                          if (controller.canManageRoster) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: () {
                                    Navigator.of(sheetContext).pop();
                                    onManageResident(person);
                                  },
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                  ),
                                  child: const Text('Perbarui profil'),
                                ),
                                if (person.whereabouts ==
                                    WhereaboutsStatus.unknown)
                                  TextButton(
                                    onPressed: () async {
                                      Navigator.of(sheetContext).pop();
                                      final res = await showCoordinatorAssignSheet(
                                        context,
                                        controller: controller,
                                        kind: 'OUTREACH',
                                        subjectKind: 'resident',
                                        subjectId: person.id,
                                        subjectLabel: person.displayName,
                                        purposeLabel:
                                            'Pengecekan keberadaan warga',
                                        defaultReason:
                                            'Keberadaan warga belum diverifikasi',
                                      );
                                      if (res != null) {
                                        onFeedback(
                                          'Penugasan kunjungan untuk ${person.displayName} tersimpan.',
                                        );
                                      }
                                    },
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                    child: const Text('Tugaskan kunjungan'),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
              if (controller.canManageRoster &&
                  !household.acknowledgedCurrentCycle &&
                  !household.hasPendingLocalAck) ...[
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: ValueKey('hh-detail-outreach-${household.id}'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () async {
                      Navigator.of(sheetContext).pop();
                      final res = await showCoordinatorAssignSheet(
                        context,
                        controller: controller,
                        kind: 'OUTREACH',
                        subjectKind: 'household',
                        subjectId: household.id,
                        subjectLabel: household.localCode,
                        purposeLabel: 'Penyampaian informasi',
                        defaultReason: 'Belum terkonfirmasi pada siklus aktif',
                      );
                      if (res != null) {
                        onFeedback(
                          'Penugasan kunjungan untuk ${displayHouseholdCode(household.localCode)} tersimpan.',
                        );
                      }
                    },
                    child: const Text('Tugaskan kunjungan keluarga'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// WBS 3.02 / UI23 & UI28: Online coordinator assignment / proactive outreach
/// modal sheet. Requires online admin state; never dispatches automatically.
Future<AdminResult?> showCoordinatorAssignSheet(
  BuildContext context, {
  required AppController controller,
  required String kind,
  required String subjectKind,
  required String subjectId,
  required String subjectLabel,
  String? requestId,
  TaskView? existingTask,
  String? purposeLabel,
  String? defaultReason,
  int? expectedVersion,
}) {
  final c = context.jaga;
  return showModalBottomSheet<AdminResult?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _CoordinatorAssignSheet(
      controller: controller,
      kind: kind,
      subjectKind: subjectKind,
      subjectId: subjectId,
      subjectLabel: subjectLabel,
      requestId: requestId,
      existingTask: existingTask,
      purposeLabel: purposeLabel,
      defaultReason: defaultReason,
      expectedVersion: expectedVersion,
    ),
  );
}

class _CoordinatorAssignSheet extends StatefulWidget {
  const _CoordinatorAssignSheet({
    required this.controller,
    required this.kind,
    required this.subjectKind,
    required this.subjectId,
    required this.subjectLabel,
    this.requestId,
    this.existingTask,
    this.purposeLabel,
    this.defaultReason,
    this.expectedVersion,
  });

  final AppController controller;
  final String kind;
  final String subjectKind;
  final String subjectId;
  final String subjectLabel;
  final String? requestId;
  final TaskView? existingTask;
  final String? purposeLabel;
  final String? defaultReason;
  final int? expectedVersion;

  @override
  State<_CoordinatorAssignSheet> createState() =>
      _CoordinatorAssignSheetState();
}

class _CoordinatorAssignSheetState extends State<_CoordinatorAssignSheet> {
  late String _selectedAssigneeId;
  late final TextEditingController _reasonCtrl;
  String? _modalError;

  @override
  void initState() {
    super.initState();
    final options = widget.controller.volunteerCandidates;
    _selectedAssigneeId = options.isNotEmpty ? options.first.membershipId : '';
    _reasonCtrl = TextEditingController(text: widget.defaultReason ?? '');
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final assignees = widget.controller.volunteerCandidates;
    final isReassign = widget.existingTask != null;
    final canSubmit =
        assignees.isNotEmpty &&
        widget.controller.supportsOnlineAdmin &&
        (!isReassign || widget.controller.supportsTaskReassignment);
    final title = isReassign
        ? 'Ubah Petugas Tugas'
        : widget.kind == 'OUTREACH'
        ? 'Tugaskan Kunjungan Warga'
        : 'Tugaskan Relawan';

    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(
                  '${subjectKindLabel(widget.subjectKind)}: ${displaySubjectName(widget.subjectKind, widget.subjectLabel)}',
                  style: tt.titleMedium,
                ),
                if (widget.purposeLabel != null) ...[
                  const SizedBox(height: 4),
                  Text('Tujuan: ${widget.purposeLabel}', style: tt.bodyMedium),
                ],
                const SizedBox(height: 4),
                Text(
                  isReassign
                      ? 'Pengalihan petugas langsung belum tersedia di server saat ini.'
                      : 'Penugasan dilakukan online dan tidak mengirim relawan ke zona bahaya secara otomatis.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 14),
                Text('Pilih petugas relawan', style: tt.labelLarge),
                const SizedBox(height: 8),
                if (assignees.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.warningTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Daftar kandidat relawan aktif belum tersedia dari server pada mode ini.',
                      style: tt.bodySmall?.copyWith(color: c.warningText),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final vol in assignees)
                        ChoiceChip(
                          key: ValueKey('assign-vol-${vol.membershipId}'),
                          label: Text(
                            '${vol.displayLabel}\n${vol.areaLabel}',
                            softWrap: true,
                            maxLines: 3,
                          ),
                          selected: _selectedAssigneeId == vol.membershipId,
                          onSelected: (_) => setState(
                            () => _selectedAssigneeId = vol.membershipId,
                          ),
                        ),
                    ],
                  ),
                if (isReassign) ...[
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey('assign-reason-field'),
                    controller: _reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan atau alasan pengalihan',
                      hintText: 'Mis. penyesuaian pembagian wilayah relawan',
                    ),
                  ),
                ],
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey('assign-modal-error'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.dangerTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _modalError!,
                      style: tt.bodySmall?.copyWith(color: c.dangerText),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('assign-submit-button'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy || !canSubmit
                        ? null
                        : () async {
                            final res = isReassign
                                ? await widget.controller
                                      .reassignCoordinatorTask(
                                        task: widget.existingTask!,
                                        assigneeMembershipId:
                                            _selectedAssigneeId,
                                        reason: _reasonCtrl.text,
                                      )
                                : await widget.controller.assignCoordinatorTask(
                                    kind: widget.kind,
                                    subjectKind: widget.subjectKind,
                                    subjectId: widget.subjectId,
                                    assigneeMembershipId: _selectedAssigneeId,
                                    requestId: widget.requestId,
                                    expectedVersion: widget.expectedVersion,
                                  );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal menyimpan penugasan.';
                              });
                            }
                          },
                    child: Text(
                      isReassign
                          ? 'Simpan pengalihan petugas'
                          : 'Kirim penugasan online',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// WBS 3.02 / UI23, UI25 & UI28: Coordinator screen managing open help
/// requests (assign / resolve / cancel), proactive outreach, and task reviews.
class CoordinatorHelpAndTasksScreen extends StatefulWidget {
  const CoordinatorHelpAndTasksScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<CoordinatorHelpAndTasksScreen> createState() =>
      _CoordinatorHelpAndTasksScreenState();
}

class _CoordinatorHelpAndTasksScreenState
    extends State<CoordinatorHelpAndTasksScreen> {
  String? _feedback;
  String? _error;

  Future<void> _openResolveSheet(HelpRequestView request) async {
    final c = context.jaga;
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ResolveHelpRequestSheet(
        controller: widget.controller,
        request: request,
      ),
    );
    if (!mounted || res == null) return;
    setState(() {
      _feedback =
          'Status permintaan bantuan untuk ${displaySubjectName(request.subjectKind, request.subjectLabel)} diperbarui.';
      _error = null;
    });
  }

  Future<void> _openReviewSheet(TaskView task) async {
    final c = context.jaga;
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) =>
          _ReviewTaskOutcomeSheet(controller: widget.controller, task: task),
    );
    if (!mounted || res == null) return;
    setState(() {
      _feedback =
          'Hasil tugas untuk ${displaySubjectName(task.subjectKind, task.subjectLabel)} sudah ditinjau.';
      _error = null;
    });
  }

  Future<void> _openProactiveOutreachPicker() async {
    final controller = widget.controller;
    final c = context.jaga;
    final unconfirmed = controller.households
        .where((h) => !h.acknowledgedCurrentCycle && !h.hasPendingLocalAck)
        .toList();
    if (unconfirmed.isEmpty) {
      setState(() {
        _error =
            'Semua keluarga pada cakupan saat ini sudah terkonfirmasi atau menunggu pengiriman.';
        _feedback = null;
      });
      return;
    }
    final target = await showModalBottomSheet<HouseholdView?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _PickOutreachHouseholdSheet(households: unconfirmed),
    );
    if (!mounted || target == null) return;
    final res = await showCoordinatorAssignSheet(
      context,
      controller: controller,
      kind: 'OUTREACH',
      subjectKind: 'household',
      subjectId: target.id,
      subjectLabel: target.localCode,
      purposeLabel: 'Penyampaian informasi',
      defaultReason: 'Belum terkonfirmasi pada siklus aktif',
    );
    if (!mounted || res == null) return;
    setState(() {
      _feedback =
          'Penugasan kunjungan untuk ${displayHouseholdCode(target.localCode)} berhasil dikirim.';
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Permintaan bantuan')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final rawRequests = controller.scopedHelpRequests;
          final rawTasks = controller.scopedTasks;
          final lockedOrGuest =
              controller.isPrivateScopeLocked || !controller.isAuthenticated;

          PriorityBand priorityForSubject(
            String subjectKind,
            String subjectId,
          ) {
            if (subjectKind.toLowerCase() == 'resident') {
              return controller.scopedResidents
                      .where((r) => r.id == subjectId)
                      .firstOrNull
                      ?.priorityBand ??
                  PriorityBand.unassessed;
            }
            final hhMembers = controller.scopedResidents
                .where((r) => r.householdId == subjectId && r.active)
                .toList(growable: false);
            if (hhMembers.isEmpty) return PriorityBand.unassessed;
            var best = PriorityBand.routine;
            for (final m in hhMembers) {
              if (_bandOrder(m.priorityBand) < _bandOrder(best)) {
                best = m.priorityBand;
              }
            }
            return best;
          }

          int requestSortRank(HelpRequestView r) {
            final closedOffset =
                (r.status == 'RESOLVED' || r.status == 'CANCELLED') ? 100 : 0;
            final statusOffset = switch (r.status) {
              'OPEN' => 0,
              'ASSIGNED' => 10,
              'IN_PROGRESS' => 20,
              _ => 30,
            };
            final pRank = _bandOrder(
              priorityForSubject(r.subjectKind, r.subjectId),
            );
            return closedOffset + pRank * 3 + statusOffset;
          }

          int taskSortRank(TaskView t) => switch (t.status) {
            'OUTCOME_RECORDED' => 0,
            'IN_PROGRESS' => 1,
            'ASSIGNED' => 2,
            'REVIEWED' => 3,
            _ => 4,
          };

          final requests = List<HelpRequestView>.of(rawRequests)
            ..sort((a, b) => requestSortRank(a).compareTo(requestSortRank(b)));
          final tasks = List<TaskView>.of(rawTasks)
            ..sort((a, b) => taskSortRank(a).compareTo(taskSortRank(b)));

          TaskView? linkedTaskFor(HelpRequestView request) {
            for (final t in tasks) {
              if (t.requestId == request.id) return t;
            }
            for (final t in tasks) {
              if (t.subjectId == request.subjectId &&
                  t.status != 'REVIEWED' &&
                  t.status != 'CANCELLED') {
                return t;
              }
            }
            return null;
          }

          String volunteerNameForTask(TaskView task) {
            final direct = task.assigneeLabel?.trim();
            if (direct != null && direct.isNotEmpty) return direct;
            final resolved = controller.volunteerNameForMembership(
              task.assigneeMembershipId,
            );
            if (resolved != null && resolved.isNotEmpty) return resolved;
            return task.assignedToMe
                ? 'Anda (${controller.roleDisplayName})'
                : 'Belum ada nama relawan';
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 12),
              ],
              if (controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: controller.session.leaseStatus,
                  onReverify: () => controller.refreshBootstrap(),
                ),
                const SizedBox(height: 12),
              ],
              if (_error != null) ...[
                _CoordinatorNotice(
                  message: _error!,
                  color: c.dangerText,
                  background: c.dangerTint,
                ),
                const SizedBox(height: 12),
              ],
              if (_feedback != null) ...[
                _CoordinatorNotice(
                  key: const ValueKey('help-tasks-feedback'),
                  message: _feedback!,
                  color: c.successText,
                  background: c.successTint,
                ),
                const SizedBox(height: 12),
              ],
              if (lockedOrGuest)
                const Text('Daftar bantuan belum tersedia untuk akun ini.')
              else ...[
                Text('Antrean Permintaan Bantuan', style: tt.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Diurutkan dari prioritas pendampingan tertinggi. Penugasan atau penyelesaian dilakukan online dengan catatan alasan.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 10),
                if (requests.isEmpty)
                  JagaSectionCard(
                    child: Text(
                      'Belum ada permintaan bantuan dalam cakupan ini.',
                      style: tt.bodyMedium,
                    ),
                  )
                else
                  for (var idx = 0; idx < requests.length; idx++)
                    Builder(
                      builder: (context) {
                        final request = requests[idx];
                        final priority = priorityForSubject(
                          request.subjectKind,
                          request.subjectId,
                        );
                        final isClosed =
                            request.status == 'RESOLVED' ||
                            request.status == 'CANCELLED';
                        final subjectName = resolveSubjectDisplayName(
                          controller,
                          request.subjectKind,
                          request.subjectId,
                          request.subjectLabel,
                        );
                        final linkedTask = linkedTaskFor(request);
                        final statusStyle = _helpStatusVisual(
                          context,
                          request.status,
                          isLocalPending: request.isLocalPending,
                        );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: JagaSectionCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (!isClosed)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: priorityColor(
                                            context,
                                            priority,
                                          ).withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: priorityColor(
                                              context,
                                              priority,
                                            ).withValues(alpha: 0.4),
                                          ),
                                        ),
                                        child: Text(
                                          'Urutan #${idx + 1} · ${priorityLabel(priority)}',
                                          style: tt.labelSmall?.copyWith(
                                            color: priorityColor(
                                              context,
                                              priority,
                                            ),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    _StatusPill(
                                      label: statusStyle.label,
                                      icon: statusStyle.icon,
                                      foreground: statusStyle.foreground,
                                      background: statusStyle.background,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _ActorInfoRow(
                                  icon: Icons.person_outline,
                                  roleTag: 'Warga dibantu',
                                  name: subjectName,
                                  highlight: true,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Kebutuhan: ${helpCategoryLabel(request.category)}',
                                  style: tt.bodySmall?.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                                if (linkedTask != null) ...[
                                  const SizedBox(height: 6),
                                  _ActorInfoRow(
                                    icon: Icons.volunteer_activism_outlined,
                                    roleTag: 'Relawan ditugaskan',
                                    name: volunteerNameForTask(linkedTask),
                                    highlight: false,
                                  ),
                                ],
                                if (controller.canManageRoster &&
                                    !request.isLocalPending &&
                                    !isClosed) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (request.status == 'OPEN')
                                        FilledButton.tonal(
                                          key: ValueKey(
                                            'help-assign-${request.id}',
                                          ),
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                          ),
                                          onPressed: controller.isBusy
                                              ? null
                                              : () async {
                                                  final res =
                                                      await showCoordinatorAssignSheet(
                                                        context,
                                                        controller: controller,
                                                        kind: 'ASSISTANCE',
                                                        subjectKind:
                                                            request.subjectKind,
                                                        subjectId:
                                                            request.subjectId,
                                                        subjectLabel:
                                                            subjectName,
                                                        requestId: request.id,
                                                        purposeLabel:
                                                            helpCategoryLabel(
                                                              request.category,
                                                            ),
                                                        expectedVersion:
                                                            request.version,
                                                      );
                                                  if (res != null && mounted) {
                                                    setState(() {
                                                      _feedback =
                                                          'Relawan berhasil ditugaskan untuk $subjectName.';
                                                      _error = null;
                                                    });
                                                  }
                                                },
                                          child: const Text('Tugaskan relawan'),
                                        ),
                                      OutlinedButton(
                                        key: ValueKey(
                                          'help-resolve-${request.id}',
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                        ),
                                        onPressed: controller.isBusy
                                            ? null
                                            : () => _openResolveSheet(request),
                                        child: const Text(
                                          'Selesaikan / Batalkan',
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Penugasan Relawan di Lapangan',
                        style: tt.titleLarge,
                      ),
                    ),
                    if (controller.canManageRoster)
                      TextButton.icon(
                        key: const ValueKey('tasks-proactive-outreach-button'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: controller.isBusy
                            ? null
                            : _openProactiveOutreachPicker,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Kunjungan baru'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Menyelesaikan tugas tidak otomatis menutup permintaan bantuan atau menandai warga tiba.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 10),
                if (tasks.isEmpty)
                  JagaSectionCard(
                    child: Text(
                      'Belum ada tugas lapangan untuk cakupan ini.',
                      style: tt.bodyMedium,
                    ),
                  )
                else
                  for (final task in tasks)
                    Builder(
                      builder: (context) {
                        final subjectName = resolveSubjectDisplayName(
                          controller,
                          task.subjectKind,
                          task.subjectId,
                          task.subjectLabel,
                        );
                        final volunteerName = volunteerNameForTask(task);
                        final statusStyle = _taskStatusVisual(
                          context,
                          task.status,
                          hasPendingLocal: task.hasPendingLocalUpdate,
                        );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: JagaSectionCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.neutralTint,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        taskKindLabel(task.kind),
                                        style: tt.labelSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    _StatusPill(
                                      label: statusStyle.label,
                                      icon: statusStyle.icon,
                                      foreground: statusStyle.foreground,
                                      background: statusStyle.background,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _ActorInfoRow(
                                  icon: Icons.volunteer_activism_outlined,
                                  roleTag: 'Relawan bertugas',
                                  name: volunteerName,
                                  highlight: true,
                                ),
                                const SizedBox(height: 6),
                                _ActorInfoRow(
                                  icon: Icons.home_outlined,
                                  roleTag: task.subjectKind == 'household'
                                      ? 'Keluarga dibantu'
                                      : 'Warga dibantu',
                                  name: subjectName,
                                  highlight: false,
                                ),
                                if (controller.canManageRoster) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (task.status == 'OUTCOME_RECORDED')
                                        FilledButton.tonal(
                                          key: ValueKey(
                                            'task-review-${task.id}',
                                          ),
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                          ),
                                          onPressed: controller.isBusy
                                              ? null
                                              : () => _openReviewSheet(task),
                                          child: const Text('Tinjau hasil'),
                                        ),
                                      if (controller.supportsTaskReassignment &&
                                          (task.status == 'ASSIGNED' ||
                                              task.status == 'IN_PROGRESS'))
                                        OutlinedButton(
                                          key: ValueKey(
                                            'task-reassign-${task.id}',
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(48, 48),
                                          ),
                                          onPressed: controller.isBusy
                                              ? null
                                              : () async {
                                                  final res =
                                                      await showCoordinatorAssignSheet(
                                                        context,
                                                        controller: controller,
                                                        kind: task.kind,
                                                        subjectKind:
                                                            task.subjectKind,
                                                        subjectId:
                                                            task.subjectId,
                                                        subjectLabel:
                                                            subjectName,
                                                        requestId:
                                                            task.requestId,
                                                        existingTask: task,
                                                      );
                                                  if (res != null && mounted) {
                                                    setState(() {
                                                      _feedback =
                                                          'Petugas untuk $subjectName diperbarui.';
                                                      _error = null;
                                                    });
                                                  }
                                                },
                                          child: const Text('Ubah petugas'),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ResolveHelpRequestSheet extends StatefulWidget {
  const _ResolveHelpRequestSheet({
    required this.controller,
    required this.request,
  });

  final AppController controller;
  final HelpRequestView request;

  @override
  State<_ResolveHelpRequestSheet> createState() =>
      _ResolveHelpRequestSheetState();
}

class _ResolveHelpRequestSheetState extends State<_ResolveHelpRequestSheet> {
  String _status = 'RESOLVED';
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _modalError;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tutup Permintaan Bantuan', style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(
                  displaySubjectName(
                    widget.request.subjectKind,
                    widget.request.subjectLabel,
                  ),
                  style: tt.titleMedium,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      key: const ValueKey('resolve-status-resolved'),
                      label: const Text('Selesai ditangani'),
                      selected: _status == 'RESOLVED',
                      onSelected: (_) => setState(() => _status = 'RESOLVED'),
                    ),
                    ChoiceChip(
                      key: const ValueKey('resolve-status-cancelled'),
                      label: const Text('Dibatalkan'),
                      selected: _status == 'CANCELLED',
                      onSelected: (_) => setState(() => _status = 'CANCELLED'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('resolve-reason-field'),
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Alasan penutupan wajib',
                    hintText: 'Mis. bantuan kendaraan telah diterima warga',
                  ),
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _CoordinatorNotice(
                    key: const ValueKey('resolve-modal-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('resolve-submit-button'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy
                        ? null
                        : () async {
                            final res = await widget.controller
                                .resolveHelpRequest(
                                  request: widget.request,
                                  status: _status,
                                  reason: _reasonCtrl.text,
                                );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal memperbarui permintaan bantuan.';
                              });
                            }
                          },
                    child: const Text('Simpan keputusan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReviewTaskOutcomeSheet extends StatefulWidget {
  const _ReviewTaskOutcomeSheet({required this.controller, required this.task});

  final AppController controller;
  final TaskView task;

  @override
  State<_ReviewTaskOutcomeSheet> createState() =>
      _ReviewTaskOutcomeSheetState();
}

class _ReviewTaskOutcomeSheetState extends State<_ReviewTaskOutcomeSheet> {
  bool _resolveLinkedRequest = false;
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _modalError;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tinjau Hasil Tugas', style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(
                  '${taskKindLabel(widget.task.kind)} · ${displaySubjectName(widget.task.subjectKind, widget.task.subjectLabel)}',
                  style: tt.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Meninjau hasil tugas tidak otomatis menganggap warga sudah aman atau tiba di posko.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                if (widget.task.requestId != null) ...[
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    key: const ValueKey('review-resolve-request-switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tandai permintaan bantuan selesai'),
                    subtitle: const Text(
                      'Hanya aktifkan bila kebutuhan bantuan warga memang sudah terpenuhi.',
                    ),
                    value: _resolveLinkedRequest,
                    onChanged: (v) => setState(() => _resolveLinkedRequest = v),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('review-reason-field'),
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan tinjauan (opsional)',
                    hintText: 'Mis. hasil kunjungan sudah dikonfirmasi',
                  ),
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _CoordinatorNotice(
                    key: const ValueKey('review-modal-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('review-submit-button'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy
                        ? null
                        : () async {
                            final res = await widget.controller
                                .reviewTaskOutcome(
                                  task: widget.task,
                                  resolveRequest: _resolveLinkedRequest,
                                  reason: _reasonCtrl.text,
                                );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal meninjau hasil tugas.';
                              });
                            }
                          },
                    child: const Text('Konfirmasi tinjauan hasil'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoordinatorNotice extends StatelessWidget {
  const _CoordinatorNotice({
    super.key,
    required this.message,
    required this.color,
    required this.background,
  });

  final String message;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

int _bandOrder(PriorityBand band) => switch (band) {
  PriorityBand.urgentReview => 0,
  PriorityBand.assistancePriority => 1,
  PriorityBand.unassessed => 2,
  PriorityBand.followUp => 3,
  PriorityBand.routine => 4,
};

({String label, IconData icon, Color foreground, Color background})
_helpStatusVisual(
  BuildContext context,
  String status, {
  required bool isLocalPending,
}) {
  final c = context.jaga;
  if (isLocalPending) {
    return (
      label: 'Menunggu terkirim',
      icon: Icons.schedule,
      foreground: c.warningText,
      background: c.warningTint,
    );
  }
  return switch (status.toUpperCase()) {
    'OPEN' => (
      label: 'Menunggu penugasan',
      icon: Icons.error_outline,
      foreground: c.warningText,
      background: c.warningTint,
    ),
    'ASSIGNED' => (
      label: 'Sudah ditugaskan',
      icon: Icons.assignment_ind_outlined,
      foreground: c.primary,
      background: c.brandTint,
    ),
    'IN_PROGRESS' => (
      label: 'Sedang ditangani',
      icon: Icons.directions_run,
      foreground: c.primaryOnColor,
      background: c.primary,
    ),
    'RESOLVED' => (
      label: 'Selesai ditangani',
      icon: Icons.check_circle_outline,
      foreground: c.successText,
      background: c.successTint,
    ),
    'CANCELLED' => (
      label: 'Dibatalkan',
      icon: Icons.cancel_outlined,
      foreground: c.textSecondary,
      background: c.neutralTint,
    ),
    _ => (
      label: helpRequestStatusLabel(status, isLocalPending: false),
      icon: Icons.info_outline,
      foreground: c.textSecondary,
      background: c.neutralTint,
    ),
  };
}

({String label, IconData icon, Color foreground, Color background})
_taskStatusVisual(
  BuildContext context,
  String status, {
  required bool hasPendingLocal,
}) {
  final c = context.jaga;
  if (hasPendingLocal) {
    return (
      label: 'Pembaruan menunggu terkirim',
      icon: Icons.schedule,
      foreground: c.warningText,
      background: c.warningTint,
    );
  }
  return switch (status.toUpperCase()) {
    'ASSIGNED' => (
      label: 'Menunggu relawan mulai',
      icon: Icons.assignment_turned_in_outlined,
      foreground: c.primary,
      background: c.brandTint,
    ),
    'IN_PROGRESS' => (
      label: 'Sedang dikerjakan di lapangan',
      icon: Icons.directions_walk,
      foreground: c.primaryOnColor,
      background: c.primary,
    ),
    'OUTCOME_RECORDED' => (
      label: 'Hasil masuk · Perlu ditinjau',
      icon: Icons.rate_review_outlined,
      foreground: c.warningText,
      background: c.warningTint,
    ),
    'REVIEWED' => (
      label: 'Sudah ditinjau koordinator',
      icon: Icons.verified_outlined,
      foreground: c.successText,
      background: c.successTint,
    ),
    'CANCELLED' => (
      label: 'Dibatalkan',
      icon: Icons.cancel_outlined,
      foreground: c.textSecondary,
      background: c.neutralTint,
    ),
    _ => (
      label: taskStatusLabel(status, hasPendingLocal: false),
      icon: Icons.info_outline,
      foreground: c.textSecondary,
      background: c.neutralTint,
    ),
  };
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: tt.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActorInfoRow extends StatelessWidget {
  const _ActorInfoRow({
    required this.icon,
    required this.roleTag,
    required this.name,
    required this.highlight,
  });

  final IconData icon;
  final String roleTag;
  final String name;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            icon,
            size: 16,
            color: highlight ? c.primary : c.textSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                roleTag,
                style: tt.labelSmall?.copyWith(color: c.textSecondary),
              ),
              Text(
                name,
                style: highlight
                    ? tt.titleMedium
                    : tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PickOutreachHouseholdSheet extends StatelessWidget {
  const _PickOutreachHouseholdSheet({required this.households});

  final List<HouseholdView> households;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Pilih Keluarga Tujuan Kunjungan', style: tt.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Daftar hanya menampilkan keluarga pada cakupan Anda yang belum mengonfirmasi siklus aktif.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: households.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (sheetContext, index) {
                      final hh = households[index];
                      return InkWell(
                        key: ValueKey('pick-outreach-hh-${hh.id}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.of(sheetContext).pop(hh),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.neutralTint,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: c.borderControl),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      displayHouseholdCode(hh.localCode),
                                      style: tt.titleMedium,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${hh.areaLabel} · ${hh.memberCount} anggota · ${hh.hasPendingLocalAck ? 'Menunggu terkirim' : 'Belum konfirmasi'}',
                                      style: tt.bodySmall?.copyWith(
                                        color: c.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(Icons.chevron_right, color: c.textSecondary),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
