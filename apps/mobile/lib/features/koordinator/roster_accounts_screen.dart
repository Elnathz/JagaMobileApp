import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

String friendlyDataSource(String? raw) {
  final v = (raw ?? '').toLowerCase();
  if (v.contains('synthetic_fixture')) return 'Pendataan awal desa';
  if (v.contains('synthetic')) return 'Penilaian awal sistem';
  return raw ?? '';
}

String displayAgeBand(String? band) => switch (band) {
  'INFANT' => 'Bayi / balita (0-5 thn)',
  'CHILD' => 'Anak (6-17 thn)',
  'ADULT' => 'Dewasa (18-59 thn)',
  'ELDERLY' => 'Lansia (60+ thn)',
  '0-17' => 'Anak & remaja (0-17 thn)',
  '18-59' => 'Dewasa (18-59 thn)',
  '60+' => 'Lansia (60+ thn)',
  _ => 'Kelompok usia belum dicatat',
};

String displayCapabilityLabel(String capability) => switch (capability) {
  'verify_whereabouts' => 'Verifikasi keberadaan di posko',
  'review_conflict' => 'Tinjau konflik & tamu luar daftar',
  'manage_sites' => 'Kelola kapasitas & status posko',
  'manage_operation' => 'Kelola operasi & siklus informasi',
  'manage_roster' => 'Kelola daftar warga & rumah tangga',
  'issue_grants' => 'Delegasikan izin staf',
  'transcribe_paper' => 'Salin catatan kertas',
  'contingency_record' => 'Catat kontingensi sementara',
  'review_priority' => 'Tinjau prioritas pendampingan',
  _ => capability,
};

String displayUserRoleLabel(UserRole role) => switch (role) {
  UserRole.koordinatorDesa => 'Koordinator Desa',
  UserRole.koordinatorRt => 'Koordinator RT',
  UserRole.petugasPosko => 'Petugas Posko',
  UserRole.relawan => 'Relawan Lapangan',
  UserRole.warga => 'Warga',
  UserRole.guest => 'Akses Publik',
};

const _needOptions = <(String, String)>[
  ('mobility_support', 'Dukungan mobilitas'),
  ('sensory_support', 'Dukungan sensorik / dengar'),
  ('transport_needed', 'Butuh kendaraan jemput'),
  ('child_care_support', 'Pendampingan anak / balita'),
];

const _ageBandChoices = <(String, String)>[
  ('INFANT', 'Bayi / balita (0-5 thn)'),
  ('CHILD', 'Anak (6-17 thn)'),
  ('ADULT', 'Dewasa (18-59 thn)'),
  ('ELDERLY', 'Lansia (60+ thn)'),
];

const _allGrantCapabilities = <String>[
  'verify_whereabouts',
  'review_conflict',
  'manage_sites',
  'contingency_record',
  'review_priority',
  'transcribe_paper',
  'manage_roster',
  'manage_operation',
  'issue_grants',
];

enum _RosterSection { residents, households, areas, accounts }

/// WBS 3.03 / UI29, UI30, UI36: Coordinator roster management (areas,
/// households, residents with duplicate warning & no-account inclusion) and
/// account lifecycle / scoped staff grants.
class CoordinatorRosterAndAccountsScreen extends StatefulWidget {
  const CoordinatorRosterAndAccountsScreen({
    super.key,
    required this.controller,
    this.onEditResident,
  });

  final AppController controller;
  final Future<void> Function(ResidentView)? onEditResident;

  @override
  State<CoordinatorRosterAndAccountsScreen> createState() =>
      _CoordinatorRosterAndAccountsScreenState();
}

class _CoordinatorRosterAndAccountsScreenState
    extends State<CoordinatorRosterAndAccountsScreen> {
  _RosterSection _section = _RosterSection.residents;
  String? _feedback;
  String? _error;

  void _setFeedback(String message) {
    if (!mounted) return;
    setState(() {
      _feedback = message;
      _error = null;
    });
  }

  Future<void> _openCreateResident() async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _CreateResidentSheet(controller: widget.controller),
    );
    if (res != null) {
      _setFeedback(
        'Data warga baru tersimpan dalam daftar (belum dinilai hingga asesmen dilakukan).',
      );
    }
  }

  Future<void> _openCreateHousehold() async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _CreateHouseholdSheet(controller: widget.controller),
    );
    if (res != null) {
      _setFeedback('Rumah tangga baru berhasil ditambahkan ke daftar wilayah.');
    }
  }

  Future<void> _openCreateArea() async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _CreateAreaSheet(controller: widget.controller),
    );
    if (res != null) {
      _setFeedback('Wilayah RT baru berhasil ditambahkan.');
    }
  }

  Future<void> _openDeactivateResident(ResidentView person) async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _DeactivateEntitySheet(
        title: 'Nonaktifkan Warga dari Daftar Aktif',
        subjectName: person.displayName,
        helperNote:
            'Warga tidak dihapus permanen agar riwayat dan sasaran operasi tetap utuh.',
        reasonHint: 'Mis. pindah domisili permanen atau salah pencatatan ganda',
        onSubmit: (reason) => widget.controller.deactivateResident(
          resident: person,
          reason: reason,
        ),
        fallbackError: () => widget.controller.lastError,
      ),
    );
    if (res != null) {
      _setFeedback(
        '${person.displayName} dinonaktifkan dari daftar aktif (pembaruan ke-${res.version}).',
      );
    }
  }

  Future<void> _openDeactivateHousehold(HouseholdView hh) async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _DeactivateEntitySheet(
        title: 'Nonaktifkan Rumah Tangga',
        subjectName: displayHouseholdCode(hh.localCode),
        helperNote:
            'Rumah tangga pada snapshot siklus aktif tidak dapat dihapus. Pastikan semua anggota telah dinonaktifkan.',
        reasonHint: 'Mis. keluarga telah direlokasi sebelum siklus dibuka',
        onSubmit: (reason) => widget.controller.deactivateHousehold(
          household: hh,
          reason: reason,
        ),
        fallbackError: () => widget.controller.lastError,
      ),
    );
    if (res != null) {
      _setFeedback(
        '${displayHouseholdCode(hh.localCode)} dinonaktifkan dari daftar aktif.',
      );
    }
  }

  Future<void> _openCreateAccount() async {
    final created = await showModalBottomSheet<bool?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _CreateAccountSheet(controller: widget.controller),
    );
    if (created == true) {
      _setFeedback(
        'Akun baru berhasil dibuat dengan kewajiban ganti sandi saat masuk pertama.',
      );
    }
  }

  Future<void> _openResetPassword(ManagedAccountView account) async {
    final resetDone = await showModalBottomSheet<bool?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) =>
          _ResetPasswordSheet(controller: widget.controller, account: account),
    );
    if (resetDone == true) {
      _setFeedback(
        'Kata sandi untuk ${humanizeStaffUsername(account.username)} berhasil direset dan sesi perangkat lama telah dicabut.',
      );
    }
  }

  Future<void> _openDisableAccount(ManagedAccountView account) async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _DeactivateEntitySheet(
        title: 'Nonaktifkan Akun Pengguna',
        subjectName:
            '${humanizeStaffUsername(account.username)} (${displayUserRoleLabel(account.role)})',
        helperNote:
            'Menonaktifkan akun langsung mencabut semua sesi, kunci perangkat, dan izin delegasi aktif.',
        reasonHint: 'Mis. petugas sudah selesai bertugas atau perangkat hilang',
        onSubmit: (reason) => widget.controller.disableManagedAccount(
          account: account,
          reason: reason,
        ),
        fallbackError: () => widget.controller.lastError,
      ),
    );
    if (res != null) {
      _setFeedback(
        'Akun ${humanizeStaffUsername(account.username)} berhasil dinonaktifkan.',
      );
    }
  }

  Future<void> _openIssueGrant(ManagedAccountView account) async {
    final res = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) =>
          _IssueGrantSheet(controller: widget.controller, account: account),
    );
    if (res != null) {
      _setFeedback(
        'Izin delegasi berhasil ditambahkan untuk ${humanizeStaffUsername(account.username)}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Roster & Akun')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final lockedOrGuest =
              controller.isPrivateScopeLocked || !controller.isAuthenticated;
          final areas = controller.scopedAreas;
          final households = controller.households;
          final residents = controller.scopedResidents;
          final accounts = controller.managedAccounts;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 10),
              ],
              if (controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: controller.session.leaseStatus,
                  onReverify: () => controller.refreshBootstrap(),
                ),
                const SizedBox(height: 10),
              ],
              if (!controller.supportsRosterAccountAdmin) ...[
                _RosterBanner(
                  message:
                      'Sambungkan HP ke internet untuk mengubah daftar warga atau akun.',
                  color: c.warningText,
                  background: c.warningTint,
                ),
                const SizedBox(height: 10),
              ],
              if (_error != null) ...[
                _RosterBanner(
                  message: _error!,
                  color: c.dangerText,
                  background: c.dangerTint,
                ),
                const SizedBox(height: 10),
              ],
              if (_feedback != null) ...[
                _RosterBanner(
                  key: const ValueKey('roster-accounts-feedback'),
                  message: _feedback!,
                  color: c.successText,
                  background: c.successTint,
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Pendataan warga tanpa syarat akun, verifikasi wilayah, dan pengelolaan akses petugas dilakukan secara online.',
                style: tt.bodySmall?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _sectionChip(
                      context,
                      key: const ValueKey('ra-tab-residents'),
                      label: 'Warga (${residents.length})',
                      selected: _section == _RosterSection.residents,
                      onTap: () =>
                          setState(() => _section = _RosterSection.residents),
                    ),
                    const SizedBox(width: 8),
                    _sectionChip(
                      context,
                      key: const ValueKey('ra-tab-households'),
                      label: 'Keluarga (${households.length})',
                      selected: _section == _RosterSection.households,
                      onTap: () =>
                          setState(() => _section = _RosterSection.households),
                    ),
                    const SizedBox(width: 8),
                    _sectionChip(
                      context,
                      key: const ValueKey('ra-tab-areas'),
                      label: 'Wilayah RT (${areas.length})',
                      selected: _section == _RosterSection.areas,
                      onTap: () =>
                          setState(() => _section = _RosterSection.areas),
                    ),
                    const SizedBox(width: 8),
                    _sectionChip(
                      context,
                      key: const ValueKey('ra-tab-accounts'),
                      label: 'Akun & Izin (${accounts.length})',
                      selected: _section == _RosterSection.accounts,
                      onTap: () =>
                          setState(() => _section = _RosterSection.accounts),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (lockedOrGuest)
                const Text(
                  'Data roster dan akun tidak dapat dibuka saat akses dikunci.',
                )
              else if (_section == _RosterSection.residents)
                _buildResidentsSection(context, residents, households)
              else if (_section == _RosterSection.households)
                _buildHouseholdsSection(context, households)
              else if (_section == _RosterSection.areas)
                _buildAreasSection(context, areas, households)
              else
                _buildAccountsSection(context, accounts),
            ],
          );
        },
      ),
    );
  }

  Widget _buildResidentsSection(
    BuildContext context,
    List<ResidentView> residents,
    List<HouseholdView> households,
  ) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (controller.canManageRoster)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('ra-add-resident-button'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed:
                  controller.isBusy ||
                      !controller.supportsRosterAccountAdmin ||
                      households.where((h) => h.active).isEmpty
                  ? null
                  : _openCreateResident,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tambah warga ke roster'),
            ),
          ),
        const SizedBox(height: 12),
        if (residents.isEmpty)
          JagaSectionCard(
            child: Text(
              'Belum ada data warga pada cakupan akun ini.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final person in residents)
            Padding(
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
                            label: person.active
                                ? priorityLabel(person.priorityBand)
                                : 'Dinonaktifkan',
                            color: person.active
                                ? priorityColor(context, person.priorityBand)
                                : c.neutralText,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          person.hasLinkedAccount ? 'Punya akun' : 'Tanpa akun',
                          style: tt.labelMedium?.copyWith(
                            color: person.hasLinkedAccount
                                ? c.primary
                                : c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(person.displayName, style: tt.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      '${person.areaLabel} · ${displayAgeBand(person.ageBand)}',
                      style: tt.bodySmall,
                    ),
                    if (person.assessedSource != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Sumber data: ${friendlyDataSource(person.assessedSource)}',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                    if (person.active && controller.canManageRoster) ...[
                      const SizedBox(height: 10),
                      if (widget.onEditResident != null)
                        TextButton(
                          key: ValueKey('roster-edit-${person.id}'),
                          onPressed: controller.isBusy
                              ? null
                              : () => widget.onEditResident!(person),
                          child: const Text('Perbarui profil'),
                        ),
                      OutlinedButton(
                        key: ValueKey('ra-deactivate-res-${person.id}'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed:
                            controller.isBusy ||
                                !controller.supportsRosterAccountAdmin
                            ? null
                            : () => _openDeactivateResident(person),
                        child: const Text('Nonaktifkan warga'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildHouseholdsSection(
    BuildContext context,
    List<HouseholdView> households,
  ) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (controller.canManageRoster)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('ra-add-household-button'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed:
                  controller.isBusy || !controller.supportsRosterAccountAdmin
                  ? null
                  : _openCreateHousehold,
              icon: const Icon(Icons.home_outlined),
              label: const Text('Tambah keluarga baru'),
            ),
          ),
        const SizedBox(height: 12),
        if (households.isEmpty)
          JagaSectionCard(
            child: Text(
              'Belum ada data keluarga dalam cakupan ini.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final hh in households)
            Padding(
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
                            label: hh.active ? 'Aktif di daftar' : 'Nonaktif',
                            color: hh.active ? c.successText : c.neutralText,
                          ),
                        ),
                        Text('${hh.memberCount} anggota', style: tt.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      displayHouseholdCode(hh.localCode),
                      style: tt.titleMedium,
                    ),
                    Text(hh.areaLabel, style: tt.bodySmall),
                    if (hh.rosterSource != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Sumber pencatatan: ${friendlyDataSource(hh.rosterSource)}',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                    if (hh.active && controller.canManageRoster) ...[
                      const SizedBox(height: 10),
                      OutlinedButton(
                        key: ValueKey('ra-deactivate-hh-${hh.id}'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed:
                            controller.isBusy ||
                                !controller.supportsRosterAccountAdmin
                            ? null
                            : () => _openDeactivateHousehold(hh),
                        child: const Text('Nonaktifkan keluarga'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildAreasSection(
    BuildContext context,
    List<AreaView> areas,
    List<HouseholdView> households,
  ) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final isDesaCoord =
        controller.session.role == UserRole.koordinatorDesa &&
        controller.session.areaId == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isDesaCoord)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('ra-add-area-button'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed:
                  controller.isBusy || !controller.supportsRosterAccountAdmin
                  ? null
                  : _openCreateArea,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Tambah wilayah RT'),
            ),
          )
        else
          _RosterBanner(
            message:
                'Penambahan wilayah RT baru hanya dapat dilakukan oleh Koordinator Desa.',
            color: c.textSecondary,
            background: c.neutralTint,
          ),
        const SizedBox(height: 12),
        if (areas.isEmpty)
          JagaSectionCard(
            child: Text('Belum ada data wilayah RT.', style: tt.bodyMedium),
          )
        else
          for (final area in areas)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: JagaSectionCard(
                padding: const EdgeInsets.all(16),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(area.name, style: tt.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      '${households.where((h) => h.areaId == area.id && h.active).length} keluarga aktif tercatat',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildAccountsSection(
    BuildContext context,
    List<ManagedAccountView> accounts,
  ) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final currentAccountId = controller.session.accountId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (controller.canManageRoster)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('ra-add-account-button'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed:
                  controller.isBusy || !controller.supportsRosterAccountAdmin
                  ? null
                  : _openCreateAccount,
              icon: const Icon(Icons.manage_accounts_outlined),
              label: const Text('Buat akun baru (sandi sementara)'),
            ),
          ),
        const SizedBox(height: 12),
        if (accounts.isEmpty)
          JagaSectionCard(
            child: Text(
              'Belum ada daftar akun pada cakupan ini.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final account in accounts)
            Padding(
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
                            label: account.disabled
                                ? 'Akun dinonaktifkan'
                                : account.mustChangePassword
                                ? 'Wajib ganti sandi awal'
                                : 'Akun aktif',
                            color: account.disabled
                                ? c.dangerText
                                : account.mustChangePassword
                                ? c.warningText
                                : c.successText,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          displayUserRoleLabel(account.role),
                          style: tt.labelMedium?.copyWith(color: c.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      humanizeStaffUsername(account.username),
                      style: tt.titleMedium,
                    ),
                    if (account.areaLabel != null)
                      Text(account.areaLabel!, style: tt.bodySmall),
                    if (account.householdCode != null)
                      Text(
                        'Terhubung ke ${displayHouseholdCode(account.householdCode!)}'
                        '${account.residentName != null ? ' (${account.residentName})' : ''}',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    if (account.activeGrants
                        .where((g) => g.isActive)
                        .isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text('Izin delegasi aktif:', style: tt.labelMedium),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final grant in account.activeGrants.where(
                            (g) => g.isActive,
                          ))
                            Chip(
                              key: ValueKey('ra-grant-${grant.id}'),
                              label: Text(
                                '${displayCapabilityLabel(grant.capability)} (${grant.mode == AppMode.drill ? 'Latihan' : 'Operasional'})',
                              ),
                              deleteIcon: const Icon(Icons.close, size: 16),
                              onDeleted:
                                  account.accountId == currentAccountId ||
                                      !controller.canIssueGrants ||
                                      controller.isBusy ||
                                      !controller.supportsRosterAccountAdmin
                                  ? null
                                  : () async {
                                      final res = await controller.revokeStaffGrant(
                                        account: account,
                                        grant: grant,
                                        reason:
                                            'Dicabut oleh koordinator via aplikasi',
                                      );
                                      if (res != null) {
                                        _setFeedback(
                                          'Izin ${displayCapabilityLabel(grant.capability)} untuk ${humanizeStaffUsername(account.username)} dicabut.',
                                        );
                                      }
                                    },
                            ),
                        ],
                      ),
                    ],
                    if (account.activeGrants
                        .where((g) => g.isExpired)
                        .isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Izin delegasi kedaluwarsa:',
                        style: tt.labelMedium?.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final grant in account.activeGrants.where(
                            (g) => g.isExpired,
                          ))
                            Chip(
                              key: ValueKey('ra-expired-grant-${grant.id}'),
                              backgroundColor: c.neutralTint,
                              label: Text(
                                '${displayCapabilityLabel(grant.capability)} (${grant.mode == AppMode.drill ? 'Latihan' : 'Operasional'}) · Kedaluwarsa',
                                style: tt.bodySmall?.copyWith(
                                  color: c.textSecondary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (!account.disabled &&
                        account.accountId != currentAccountId &&
                        account.role != UserRole.koordinatorDesa) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (controller.canManageRoster)
                            OutlinedButton(
                              key: ValueKey('ra-reset-pw-${account.accountId}'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed:
                                  controller.isBusy ||
                                      !controller.supportsRosterAccountAdmin
                                  ? null
                                  : () => _openResetPassword(account),
                              child: const Text('Reset sandi'),
                            ),
                          if (controller.canIssueGrants &&
                              account.role != UserRole.warga)
                            FilledButton.tonal(
                              key: ValueKey(
                                'ra-issue-grant-${account.accountId}',
                              ),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed:
                                  controller.isBusy ||
                                      !controller.supportsRosterAccountAdmin
                                  ? null
                                  : () => _openIssueGrant(account),
                              child: const Text('Beri izin staf'),
                            ),
                          if (controller.canManageRoster)
                            TextButton(
                              key: ValueKey('ra-disable-${account.accountId}'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed:
                                  controller.isBusy ||
                                      !controller.supportsRosterAccountAdmin
                                  ? null
                                  : () => _openDisableAccount(account),
                              child: Text(
                                'Nonaktifkan',
                                style: TextStyle(color: c.dangerText),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _sectionChip(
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

class _CreateResidentSheet extends StatefulWidget {
  const _CreateResidentSheet({required this.controller});
  final AppController controller;

  @override
  State<_CreateResidentSheet> createState() => _CreateResidentSheetState();
}

class _CreateResidentSheetState extends State<_CreateResidentSheet> {
  final _nameCtrl = TextEditingController();
  final _sourceCtrl = TextEditingController(text: 'Pendataan koordinator');
  late String _householdId;
  String _ageBand = 'ADULT';
  final Set<String> _needs = <String>{};
  bool _markAssessed = false;
  String? _modalError;

  @override
  void initState() {
    super.initState();
    final activeHh = widget.controller.households
        .where((h) => h.active)
        .toList();
    _householdId = activeHh.isNotEmpty ? activeHh.first.id : '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _sourceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final households = widget.controller.households
        .where((h) => h.active)
        .toList();
    final query = _nameCtrl.text.trim().toLowerCase();
    final duplicates = query.length < 2
        ? const <ResidentView>[]
        : widget.controller.scopedResidents
              .where(
                (r) =>
                    r.active &&
                    (r.displayName.toLowerCase().contains(query) ||
                        query.contains(r.displayName.toLowerCase())),
              )
              .take(4)
              .toList();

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
                Text('Tambah Warga ke Roster', style: tt.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Warga tanpa akun aplikasi tetap masuk daftar sasaran. Jangan masukkan NIK, nomor KK, atau tanggal lahir lengkap.',
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: const ValueKey('ra-res-household-dropdown'),
                  isExpanded: true,
                  initialValue: _householdId.isEmpty ? null : _householdId,
                  decoration: const InputDecoration(labelText: 'Rumah tangga'),
                  items: [
                    for (final hh in households)
                      DropdownMenuItem<String>(
                        value: hh.id,
                        child: Text(
                          '${displayHouseholdCode(hh.localCode)} (${hh.areaLabel})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _householdId = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('ra-res-name-field'),
                  controller: _nameCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Nama panggilan / operasional',
                    hintText: 'Mis. Pak Slamet',
                  ),
                ),
                if (duplicates.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('ra-duplicate-warning'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.warningTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: c.warningText.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Kemungkinan data ganda ditemukan:',
                          style: tt.labelLarge?.copyWith(color: c.warningText),
                        ),
                        const SizedBox(height: 4),
                        for (final dup in duplicates)
                          Text(
                            '• ${dup.displayName} (${dup.areaLabel})',
                            style: tt.bodySmall?.copyWith(color: c.warningText),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          'Pastikan ini individu berbeda sebelum menyimpan.',
                          style: tt.bodySmall?.copyWith(color: c.warningText),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text('Kelompok usia', style: tt.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (code, label) in _ageBandChoices)
                      ChoiceChip(
                        key: ValueKey('ra-res-age-$code'),
                        label: Text(label),
                        selected: _ageBand == code,
                        onSelected: (_) => setState(() => _ageBand = code),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Kebutuhan fungsional (opsional)', style: tt.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (code, label) in _needOptions)
                      FilterChip(
                        label: Text(label),
                        selected: _needs.contains(code),
                        onSelected: (checked) => setState(() {
                          if (checked) {
                            _needs.add(code);
                          } else {
                            _needs.remove(code);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SwitchListTile.adaptive(
                  key: const ValueKey('ra-res-assessed-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sudah dinilai saat pendataan'),
                  subtitle: const Text(
                    'Biarkan nonaktif bila profil belum dinilai agar status tetap Belum dinilai.',
                  ),
                  value: _markAssessed,
                  onChanged: (v) => setState(() => _markAssessed = v),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _sourceCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sumber pendataan',
                  ),
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _RosterBanner(
                    key: const ValueKey('ra-res-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('ra-res-submit'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy
                        ? null
                        : () async {
                            final res = await widget.controller.createResident(
                              householdId: _householdId,
                              displayName: _nameCtrl.text,
                              ageBand: _ageBand,
                              needCodes: _needs.toList(),
                              markAssessed: _markAssessed,
                              assessedSource: _sourceCtrl.text,
                            );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal menambahkan warga.';
                              });
                            }
                          },
                    child: const Text('Simpan warga baru'),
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

class _CreateHouseholdSheet extends StatefulWidget {
  const _CreateHouseholdSheet({required this.controller});
  final AppController controller;

  @override
  State<_CreateHouseholdSheet> createState() => _CreateHouseholdSheetState();
}

class _CreateHouseholdSheetState extends State<_CreateHouseholdSheet> {
  final _codeCtrl = TextEditingController();
  final _sourceCtrl = TextEditingController(text: 'Pendataan koordinator RT');
  late String _areaId;
  String? _modalError;

  @override
  void initState() {
    super.initState();
    final areas = widget.controller.scopedAreas;
    _areaId = areas.isNotEmpty ? areas.first.id : '';
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _sourceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final areas = widget.controller.scopedAreas;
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
                Text('Tambah Rumah Tangga Baru', style: tt.titleLarge),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('ra-hh-area-dropdown'),
                  isExpanded: true,
                  initialValue: _areaId.isEmpty ? null : _areaId,
                  decoration: const InputDecoration(labelText: 'Wilayah RT'),
                  items: [
                    for (final a in areas)
                      DropdownMenuItem<String>(
                        value: a.id,
                        child: Text(a.name),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _areaId = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('ra-hh-code-field'),
                  controller: _codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Kode lokal keluarga',
                    hintText: 'Mis. RT02-HH13',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _sourceCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sumber pencatatan',
                  ),
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _RosterBanner(
                    key: const ValueKey('ra-hh-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('ra-hh-submit'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy
                        ? null
                        : () async {
                            final res = await widget.controller.createHousehold(
                              areaId: _areaId,
                              localCode: _codeCtrl.text,
                              rosterSource: _sourceCtrl.text,
                            );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal menambahkan keluarga.';
                              });
                            }
                          },
                    child: const Text('Simpan keluarga baru'),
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

class _CreateAreaSheet extends StatefulWidget {
  const _CreateAreaSheet({required this.controller});
  final AppController controller;

  @override
  State<_CreateAreaSheet> createState() => _CreateAreaSheetState();
}

class _CreateAreaSheetState extends State<_CreateAreaSheet> {
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  String? _modalError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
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
                Text('Tambah Wilayah RT', style: tt.titleLarge),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('ra-area-name-field'),
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama wilayah RT',
                    hintText: 'Mis. RT 03, Desa Tanjungreka',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('ra-area-code-field'),
                  controller: _codeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Kode wilayah',
                    hintText: 'Mis. RT03',
                  ),
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _RosterBanner(
                    key: const ValueKey('ra-area-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('ra-area-submit'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy
                        ? null
                        : () async {
                            final res = await widget.controller.createArea(
                              name: _nameCtrl.text,
                              code: _codeCtrl.text,
                            );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal menambahkan wilayah RT.';
                              });
                            }
                          },
                    child: const Text('Simpan wilayah baru'),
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

class _DeactivateEntitySheet extends StatefulWidget {
  const _DeactivateEntitySheet({
    required this.title,
    required this.subjectName,
    required this.helperNote,
    required this.reasonHint,
    required this.onSubmit,
    required this.fallbackError,
  });

  final String title;
  final String subjectName;
  final String helperNote;
  final String reasonHint;
  final Future<AdminResult?> Function(String reason) onSubmit;
  final String? Function() fallbackError;

  @override
  State<_DeactivateEntitySheet> createState() => _DeactivateEntitySheetState();
}

class _DeactivateEntitySheetState extends State<_DeactivateEntitySheet> {
  final _reasonCtrl = TextEditingController();
  String? _modalError;
  bool _submitting = false;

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
                Text(widget.title, style: tt.titleLarge),
                const SizedBox(height: 6),
                Text(widget.subjectName, style: tt.titleMedium),
                const SizedBox(height: 6),
                Text(
                  widget.helperNote,
                  style: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('ra-deactivate-reason-field'),
                  controller: _reasonCtrl,
                  decoration: InputDecoration(
                    labelText: 'Alasan wajib',
                    hintText: widget.reasonHint,
                  ),
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _RosterBanner(
                    key: const ValueKey('ra-deactivate-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('ra-deactivate-submit'),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.dangerText,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: _submitting
                        ? null
                        : () async {
                            setState(() => _submitting = true);
                            final res = await widget.onSubmit(_reasonCtrl.text);
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _submitting = false;
                                _modalError =
                                    widget.fallbackError() ??
                                    'Gagal menyimpan perubahan.';
                              });
                            }
                          },
                    child: const Text('Konfirmasi nonaktifkan'),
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

class _CreateAccountSheet extends StatefulWidget {
  const _CreateAccountSheet({required this.controller});
  final AppController controller;

  @override
  State<_CreateAccountSheet> createState() => _CreateAccountSheetState();
}

class _CreateAccountSheetState extends State<_CreateAccountSheet> {
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  String _role = 'resident';
  String? _areaId;
  String? _householdId;
  String? _residentId;
  String? _modalError;
  String? _provisionedUsername;
  String? _provisionedTempPassword;

  @override
  void initState() {
    super.initState();
    final areas = widget.controller.scopedAreas;
    final households = widget.controller.households
        .where((h) => h.active)
        .toList();
    _areaId = areas.isNotEmpty ? areas.first.id : null;
    _householdId = households.isNotEmpty ? households.first.id : null;
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final isDesaCoord =
        widget.controller.session.role == UserRole.koordinatorDesa &&
        widget.controller.session.areaId == null;
    final areas = widget.controller.scopedAreas;
    final households = widget.controller.households
        .where((h) => h.active)
        .toList();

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
            child: _provisionedTempPassword != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Akun Berhasil Dibuat', style: tt.titleLarge),
                      const SizedBox(height: 8),
                      Container(
                        key: const ValueKey('ra-one-time-password-box'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.warningTint,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: c.warningText.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Catat sandi sementara satu kali ini:',
                              style: tt.labelLarge?.copyWith(
                                color: c.warningText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text('Nama pengguna: $_provisionedUsername'),
                            Text('Sandi sementara: $_provisionedTempPassword'),
                            const SizedBox(height: 6),
                            Text(
                              'Sandi ini tidak disimpan dalam sistem dan tidak dapat dilihat ulang. Pengguna wajib menggantinya saat pertama kali masuk.',
                              style: tt.bodySmall?.copyWith(
                                color: c.warningText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('ra-acc-done-button'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () {
                            _provisionedTempPassword = null;
                            Navigator.of(context).pop(true);
                          },
                          child: const Text('Selesai'),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Buat Akun Pengguna Baru', style: tt.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        'Sandi sementara hanya tampil satu kali setelah dibuat. Pengguna wajib mengubah sandi saat login pertama.',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            key: const ValueKey('ra-acc-role-resident'),
                            label: const Text('Warga'),
                            selected: _role == 'resident',
                            onSelected: (_) =>
                                setState(() => _role = 'resident'),
                          ),
                          ChoiceChip(
                            key: const ValueKey('ra-acc-role-volunteer'),
                            label: const Text('Relawan'),
                            selected: _role == 'volunteer',
                            onSelected: (_) =>
                                setState(() => _role = 'volunteer'),
                          ),
                          if (isDesaCoord)
                            ChoiceChip(
                              key: const ValueKey('ra-acc-role-coordinator'),
                              label: const Text('Koordinator RT'),
                              selected: _role == 'coordinator',
                              onSelected: (_) =>
                                  setState(() => _role = 'coordinator'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('ra-acc-username-field'),
                        controller: _usernameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nama pengguna akun',
                          hintText: 'Mis. warga_slamet01',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('ra-acc-password-field'),
                        controller: _passwordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Sandi sementara (min. 12 karakter)',
                        ),
                      ),
                      if (areas.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('ra-acc-area-dropdown'),
                          isExpanded: true,
                          initialValue: _areaId,
                          decoration: const InputDecoration(
                            labelText: 'Wilayah RT',
                          ),
                          items: [
                            for (final a in areas)
                              DropdownMenuItem<String>(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (v) => setState(() => _areaId = v),
                        ),
                      ],
                      if (_role == 'resident' && households.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('ra-acc-hh-dropdown'),
                          isExpanded: true,
                          initialValue: _householdId,
                          decoration: const InputDecoration(
                            labelText:
                                'Rumah tangga terkait (wajib untuk warga)',
                          ),
                          items: [
                            for (final hh in households)
                              DropdownMenuItem<String>(
                                value: hh.id,
                                child: Text(displayHouseholdCode(hh.localCode)),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _householdId = v;
                            _residentId = null;
                          }),
                        ),
                        const SizedBox(height: 12),
                        Builder(
                          builder: (context) {
                            final unlinkedMembers = widget
                                .controller
                                .scopedResidents
                                .where(
                                  (r) =>
                                      r.active &&
                                      r.householdId == _householdId &&
                                      !r.hasLinkedAccount,
                                )
                                .toList();
                            final linkedCount = widget
                                .controller
                                .scopedResidents
                                .where(
                                  (r) =>
                                      r.active &&
                                      r.householdId == _householdId &&
                                      r.hasLinkedAccount,
                                )
                                .length;
                            final selectedResident =
                                unlinkedMembers.any((r) => r.id == _residentId)
                                ? _residentId
                                : null;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DropdownButtonFormField<String?>(
                                  key: const ValueKey(
                                    'ra-acc-resident-dropdown',
                                  ),
                                  isExpanded: true,
                                  initialValue: selectedResident,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Anggota keluarga tertaut (opsional)',
                                  ),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text(
                                        'Semua anggota keluarga (cakupan rumah tangga)',
                                      ),
                                    ),
                                    for (final member in unlinkedMembers)
                                      DropdownMenuItem<String?>(
                                        value: member.id,
                                        child: Text(member.displayName),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _residentId = v),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  linkedCount > 0
                                      ? 'Pilih nama warga untuk akun perorangan. $linkedCount anggota lain sudah memiliki akun aktif.'
                                      : 'Pilih nama warga untuk menautkan ke satu individu, atau biarkan cakupan rumah tangga.',
                                  style: tt.bodySmall?.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                      if (_modalError != null) ...[
                        const SizedBox(height: 12),
                        _RosterBanner(
                          key: const ValueKey('ra-acc-error'),
                          message: _modalError!,
                          color: c.dangerText,
                          background: c.dangerTint,
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('ra-acc-submit'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: widget.controller.isBusy
                              ? null
                              : () async {
                                  final rawPw = _passwordCtrl.text;
                                  final rawUser = _usernameCtrl.text
                                      .trim()
                                      .toLowerCase();
                                  final res = await widget.controller
                                      .createManagedAccount(
                                        username: rawUser,
                                        initialPassword: rawPw,
                                        role: _role,
                                        areaId: _areaId,
                                        householdId: _role == 'resident'
                                            ? _householdId
                                            : null,
                                        residentId: _role == 'resident'
                                            ? _residentId
                                            : null,
                                      );
                                  if (!context.mounted) return;
                                  if (res != null) {
                                    _passwordCtrl.clear();
                                    setState(() {
                                      _provisionedUsername = rawUser;
                                      _provisionedTempPassword = rawPw;
                                      _modalError = null;
                                    });
                                  } else {
                                    setState(() {
                                      _modalError =
                                          widget.controller.lastError ??
                                          'Gagal membuat akun baru.';
                                    });
                                  }
                                },
                          child: const Text('Buat akun sekarang'),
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

class _ResetPasswordSheet extends StatefulWidget {
  const _ResetPasswordSheet({required this.controller, required this.account});

  final AppController controller;
  final ManagedAccountView account;

  @override
  State<_ResetPasswordSheet> createState() => _ResetPasswordSheetState();
}

class _ResetPasswordSheetState extends State<_ResetPasswordSheet> {
  final _pwCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  String? _modalError;
  String? _newTempPassword;

  @override
  void dispose() {
    _pwCtrl.dispose();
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
            child: _newTempPassword != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reset Sandi Berhasil', style: tt.titleLarge),
                      const SizedBox(height: 8),
                      Container(
                        key: const ValueKey('ra-reset-one-time-box'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.warningTint,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Akun: ${humanizeStaffUsername(widget.account.username)}',
                            ),
                            Text('Sandi sementara baru: $_newTempPassword'),
                            const SizedBox(height: 4),
                            Text(
                              'Semua sesi dan perangkat lama akun ini telah dicabut.',
                              style: tt.bodySmall?.copyWith(
                                color: c.warningText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('ra-reset-done-button'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () {
                            _newTempPassword = null;
                            Navigator.of(context).pop(true);
                          },
                          child: const Text('Selesai'),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reset Kata Sandi Akun', style: tt.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        '${humanizeStaffUsername(widget.account.username)} · Semua sesi dan kunci perangkat aktif akan dicabut.',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('ra-reset-pw-field'),
                        controller: _pwCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Sandi sementara baru (min. 12 karakter)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _reasonCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Alasan reset (opsional)',
                          hintText: 'Mis. pengguna lupa sandi atau ganti HP',
                        ),
                      ),
                      if (_modalError != null) ...[
                        const SizedBox(height: 12),
                        _RosterBanner(
                          key: const ValueKey('ra-reset-error'),
                          message: _modalError!,
                          color: c.dangerText,
                          background: c.dangerTint,
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          key: const ValueKey('ra-reset-submit'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: widget.controller.isBusy
                              ? null
                              : () async {
                                  final temp = _pwCtrl.text;
                                  final res = await widget.controller
                                      .resetManagedAccountPassword(
                                        account: widget.account,
                                        temporaryPassword: temp,
                                        reason: _reasonCtrl.text,
                                      );
                                  if (!context.mounted) return;
                                  if (res != null) {
                                    _pwCtrl.clear();
                                    setState(() {
                                      _newTempPassword = temp;
                                      _modalError = null;
                                    });
                                  } else {
                                    setState(() {
                                      _modalError =
                                          widget.controller.lastError ??
                                          'Gagal mereset kata sandi.';
                                    });
                                  }
                                },
                          child: const Text('Reset sandi & cabut sesi'),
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

class _IssueGrantSheet extends StatefulWidget {
  const _IssueGrantSheet({required this.controller, required this.account});

  final AppController controller;
  final ManagedAccountView account;

  @override
  State<_IssueGrantSheet> createState() => _IssueGrantSheetState();
}

class _IssueGrantSheetState extends State<_IssueGrantSheet> {
  String _capability = _allGrantCapabilities.first;
  AppMode _mode = AppMode.operational;
  int _expiryHours = 24;
  String? _modalError;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final isDesaCoord =
        widget.controller.session.role == UserRole.koordinatorDesa &&
        widget.controller.session.areaId == null;
    final choices = _allGrantCapabilities
        .where((cap) => isDesaCoord || cap != 'issue_grants')
        .toList();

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
                Text('Delegasikan Izin Staf', style: tt.titleLarge),
                const SizedBox(height: 4),
                Text(
                  '${humanizeStaffUsername(widget.account.username)} (${displayUserRoleLabel(widget.account.role)})',
                  style: tt.titleMedium,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('ra-grant-capability-dropdown'),
                  isExpanded: true,
                  initialValue: choices.contains(_capability)
                      ? _capability
                      : choices.first,
                  decoration: const InputDecoration(labelText: 'Jenis izin'),
                  items: [
                    for (final cap in choices)
                      DropdownMenuItem<String>(
                        value: cap,
                        child: Text(
                          displayCapabilityLabel(cap),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _capability = v);
                  },
                ),
                const SizedBox(height: 12),
                Text('Mode operasi izin', style: tt.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Operasional'),
                      selected: _mode == AppMode.operational,
                      onSelected: (_) =>
                          setState(() => _mode = AppMode.operational),
                    ),
                    ChoiceChip(
                      label: const Text('Latihan'),
                      selected: _mode == AppMode.drill,
                      onSelected: (_) => setState(() => _mode = AppMode.drill),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Masa berlaku izin', style: tt.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final hrs in const [12, 24, 72])
                      ChoiceChip(
                        label: Text('$hrs jam'),
                        selected: _expiryHours == hrs,
                        onSelected: (_) => setState(() => _expiryHours = hrs),
                      ),
                  ],
                ),
                if (_modalError != null) ...[
                  const SizedBox(height: 12),
                  _RosterBanner(
                    key: const ValueKey('ra-grant-error'),
                    message: _modalError!,
                    color: c.dangerText,
                    background: c.dangerTint,
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('ra-grant-submit'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: widget.controller.isBusy
                        ? null
                        : () async {
                            final res = await widget.controller.issueStaffGrant(
                              account: widget.account,
                              capability: _capability,
                              mode: _mode,
                              areaId: widget.account.areaId,
                              expiryHours: _expiryHours,
                            );
                            if (!context.mounted) return;
                            if (res != null) {
                              Navigator.of(context).pop(res);
                            } else {
                              setState(() {
                                _modalError =
                                    widget.controller.lastError ??
                                    'Gagal menerbitkan izin staf.';
                              });
                            }
                          },
                    child: const Text('Terbitkan izin terbatas'),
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

class _RosterBanner extends StatelessWidget {
  const _RosterBanner({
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
