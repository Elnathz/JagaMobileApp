import '../models/jaga_models.dart';

/// Temporary UI fixture source for M1 presentation layer; wired to Satria's
/// canonical `lib/core/repository/jaga_repository.dart` in M2.
abstract class JagaUiFixtureSource {
  Future<AppSession> signIn({
    required String accountId,
    required String password,
  });

  VolcanoReport getPrimaryReport();
  List<VolcanoReport> getPublicReports();
  List<ShelterSite> getVerifiedSites();
  List<GuideItem> getOfflineGuides();
  List<ResidentProfile> getScopedResidents(JagaRole role);
  List<VolunteerTask> getVolunteerTasks();
  OperationSnapshot getOperationSnapshot();
  List<SyncQueueItem> getSyncQueue();

  bool get isInfoConfirmedLocally;
  Future<SyncQueueItem> confirmInformationReceipt();
  Future<SyncQueueItem> submitAssistanceRequest({
    required String memberName,
    required String category,
    required String note,
  });
  Future<List<SyncQueueItem>> recordRapidCheckIn({
    required String siteName,
    required List<String> residentIds,
  });
}

class InMemoryJagaFixtureRepository implements JagaUiFixtureSource {
  static const String officialDisclaimer =
      'JAGA bukan kanal peringatan resmi PVMBG.';

  bool _infoConfirmed = false;
  int _eventCounter = 3;

  final List<ResidentProfile> _residents = [
    const ResidentProfile(
      id: 'res-supardi',
      name: 'Mbah Supardi',
      ageBand: 'Lansia',
      dusunRt: 'Dusun Kinahrejo RT 01',
      householdName: 'Keluarga Budi Santoso',
      priorityBand: PriorityBand.urgentReview,
      priorityReason: 'Butuh bantuan mobilitas menuju Posko Balai Desa',
      whereabouts: WhereaboutsStatus.verifiedShelter,
      whereaboutsDetail: 'Terverifikasi di Posko Balai Desa Umbulharjo',
      lastObservedLabel: 'Hari ini, 09.18 WIB',
      isFamilyMember: true,
    ),
    const ResidentProfile(
      id: 'res-budi',
      name: 'Budi Santoso',
      ageBand: 'Dewasa',
      dusunRt: 'Dusun Kinahrejo RT 01',
      householdName: 'Keluarga Budi Santoso',
      priorityBand: PriorityBand.routine,
      priorityReason: 'Mandiri, mendampingi keluarga di Dusun Kinahrejo',
      whereabouts: WhereaboutsStatus.reportedTransit,
      whereaboutsDetail: 'Laporan mandiri dalam perjalanan menuju posko',
      lastObservedLabel: 'Hari ini, 09.10 WIB',
      isFamilyMember: true,
    ),
    const ResidentProfile(
      id: 'res-ani',
      name: 'Ani Wijaya',
      ageBand: 'Dewasa',
      dusunRt: 'Dusun Kinahrejo RT 01',
      householdName: 'Keluarga Budi Santoso',
      priorityBand: PriorityBand.assistance,
      priorityReason: 'Membawa balita dan perlengkapan obat rutin',
      whereabouts: WhereaboutsStatus.unknown,
      whereaboutsDetail: 'Keberadaan belum diketahui',
      lastObservedLabel: 'Belum tercatat',
      isFamilyMember: true,
    ),
    const ResidentProfile(
      id: 'res-siti',
      name: 'Ibu Siti Rahmawati',
      ageBand: 'Lansia',
      dusunRt: 'Dusun Kaliadem RT 02',
      householdName: 'Keluarga Siti Rahmawati',
      priorityBand: PriorityBand.assistance,
      priorityReason: 'Perlu kendaraan jemputan dari Dusun Kaliadem',
      whereabouts: WhereaboutsStatus.verifiedAssembly,
      whereaboutsDetail: 'Terverifikasi di Titik Kumpul Kaliadem',
      lastObservedLabel: 'Hari ini, 09.05 WIB',
    ),
    const ResidentProfile(
      id: 'res-dedi',
      name: 'Dedi Pratama',
      ageBand: 'Dewasa',
      dusunRt: 'Dusun Kaliadem RT 02',
      householdName: 'Keluarga Dedi Pratama',
      priorityBand: PriorityBand.unassessed,
      priorityReason: 'Profil belum dinilai, perlu kunjungan relawan',
      whereabouts: WhereaboutsStatus.unknown,
      whereaboutsDetail: 'Keberadaan belum diketahui',
      lastObservedLabel: 'Belum tercatat',
    ),
  ];

  final List<SyncQueueItem> _queue = [
    const SyncQueueItem(
      id: 'evt-01',
      title: 'Kunjungan Dusun Kinahrejo RT 01',
      detail: 'Tersimpan di perangkat, menunggu koneksi ke server',
      statusLabel: 'Menunggu sinkron',
      timestampLabel: 'Hari ini, 09.12 WIB',
      isPending: true,
    ),
    const SyncQueueItem(
      id: 'evt-02',
      title: 'Konfirmasi Keluarga Siti Rahmawati',
      detail: 'Diterima server dan tercatat di siklus aktif',
      statusLabel: 'Diterima server',
      timestampLabel: 'Hari ini, 08.54 WIB',
      isPending: false,
    ),
  ];

  @override
  bool get isInfoConfirmedLocally => _infoConfirmed;

  @override
  Future<AppSession> signIn({
    required String accountId,
    required String password,
  }) async {
    final normalized = accountId.trim().toLowerCase();
    if (normalized.isEmpty || password.trim().isEmpty) {
      throw const JagaFailure(
        kind: FailureKind.validation,
        userMessage: 'ID akun dan kata sandi wajib diisi.',
      );
    }

    if (normalized.contains('koordinator') ||
        normalized == 'hendra.koordinator') {
      return const AppSession(
        role: JagaRole.koordinator,
        accountId: 'hendra.koordinator',
        displayName: 'Hendra Wijaya',
        areaLabel: 'Desa Umbulharjo, Cangkringan',
        scopeLabel: 'Koordinator Desa, Dusun Kinahrejo dan Kaliadem',
      );
    }

    if (normalized.contains('relawan') || normalized == 'rina.relawan') {
      return const AppSession(
        role: JagaRole.relawan,
        accountId: 'rina.relawan',
        displayName: 'Rina Kusuma',
        areaLabel: 'Desa Umbulharjo, Cangkringan',
        scopeLabel: 'Relawan Lapangan, Dusun Kinahrejo dan Posko Balai Desa',
        shelterGrant: 'Posko Balai Desa Umbulharjo',
      );
    }

    return AppSession(
      role: JagaRole.warga,
      accountId: normalized,
      displayName: 'Budi Santoso',
      areaLabel: 'Desa Umbulharjo, Cangkringan',
      scopeLabel: 'Dusun Kinahrejo RT 01, Keluarga Budi Santoso',
    );
  }

  @override
  VolcanoReport getPrimaryReport() {
    return const VolcanoReport(
      id: 'rep-merapi-v2',
      volcanoName: 'Gunung Merapi',
      distanceLabel: 'Jarak 11,4 km garis lurus',
      activityLevelText: 'Tidak tersedia pada data ini',
      issuedAtLabel: 'Tidak tersedia',
      sourceLabel: 'MAGMA Indonesia, PVMBG',
      summaryText:
          'Pemantauan visual dan kegempaan Gunung Merapi ditampilkan langsung dari sumber resmi PVMBG saat koneksi tersedia. Data pada perangkat ini digunakan untuk kesiapsiagaan lokal dan tidak menggantikan kanal peringatan resmi.',
      recommendations: [
        'Ikuti arahan resmi PVMBG, BPPTKG, dan BPBD Kabupaten Sleman sebelum mengambil keputusan evakuasi.',
        'Siapkan tas siaga keluarga berisi dokumen penting, masker debu vulkanik, air minum, dan obat rutin.',
        'Catat penerimaan informasi terbaru agar koordinator Desa Umbulharjo mengetahui warga yang belum terjangkau.',
      ],
      cycleVersionLabel: 'Siklus Informasi 02',
      asOfLabel: 'Diperbarui 10 Des, 09.20 WIB',
    );
  }

  @override
  List<VolcanoReport> getPublicReports() {
    final merapi = getPrimaryReport();
    return [
      merapi,
      const VolcanoReport(
        id: 'rep-slamet-v1',
        volcanoName: 'Gunung Slamet',
        distanceLabel: 'Jarak 142 km garis lurus',
        activityLevelText: 'Tidak tersedia pada data ini',
        issuedAtLabel: 'Tidak tersedia',
        sourceLabel: 'MAGMA Indonesia, PVMBG',
        summaryText:
            'Informasi aktivitas Gunung Slamet ditampilkan langsung dari kanal resmi PVMBG saat sinkronisasi aktif. Data tersimpan di perangkat hanya sebagai acuan kesiapsiagaan lokal.',
        recommendations: [
          'Pantau pembaruan resmi PVMBG dan BPBD setempat untuk informasi status terbaru.',
          'Gunakan panduan kesiapsiagaan offline sebagai bahan edukasi keluarga.',
        ],
        cycleVersionLabel: 'Pemantauan Publik',
        asOfLabel: 'Diperbarui 10 Des, 09.20 WIB',
      ),
      const VolcanoReport(
        id: 'rep-semeru-v1',
        volcanoName: 'Gunung Semeru',
        distanceLabel: 'Jarak 238 km garis lurus',
        activityLevelText: 'Tidak tersedia pada data ini',
        issuedAtLabel: 'Tidak tersedia',
        sourceLabel: 'MAGMA Indonesia, PVMBG',
        summaryText:
            'Informasi pembaruan terbaru Gunung Semeru diambil melalui cache server dari sumber resmi PVMBG ketika koneksi tersedia.',
        recommendations: [
          'Ikuti arahan resmi PVMBG dan pemerintah daerah setempat.',
          'Jangan mengandalkan data tersimpan lama sebagai status bahaya terkini.',
        ],
        cycleVersionLabel: 'Pemantauan Publik',
        asOfLabel: 'Diperbarui 10 Des, 09.20 WIB',
      ),
    ];
  }

  @override
  List<ShelterSite> getVerifiedSites() {
    return const [
      ShelterSite(
        id: 'site-posko-balai',
        name: 'Posko Balai Desa Umbulharjo',
        typeLabel: 'Posko Pengungsian',
        statusLabel: 'Terbuka',
        verifiedOccupancy: 10,
        capacityText: 'Kapasitas belum diketahui',
        sourceLabel: 'Diverifikasi koordinator desa',
        asOfLabel: 'Hari ini, 09.20 WIB',
        areaLabel: 'Desa Umbulharjo, Cangkringan',
        mapX: 0.34,
        mapY: 0.56,
      ),
      ShelterSite(
        id: 'site-kumpul-kaliadem',
        name: 'Titik Kumpul Kaliadem',
        typeLabel: 'Titik Kumpul',
        statusLabel: 'Terbuka',
        verifiedOccupancy: 2,
        capacityText: 'Kapasitas belum diketahui',
        sourceLabel: 'Diverifikasi petugas wilayah',
        asOfLabel: 'Hari ini, 09.15 WIB',
        areaLabel: 'Dusun Kaliadem RT 02',
        mapX: 0.68,
        mapY: 0.48,
      ),
      ShelterSite(
        id: 'site-puskesmas',
        name: 'Puskesmas Cangkringan',
        typeLabel: 'Fasilitas Kesehatan',
        statusLabel: 'Beroperasi',
        verifiedOccupancy: 0,
        capacityText: 'Layanan rujukan dasar',
        sourceLabel: 'Data fasilitas wilayah',
        asOfLabel: 'Hari ini, 08.45 WIB',
        areaLabel: 'Kecamatan Cangkringan, Sleman',
        mapX: 0.50,
        mapY: 0.78,
      ),
    ];
  }

  @override
  List<GuideItem> getOfflineGuides() {
    return const [
      GuideItem(
        id: 'guide-abu',
        title: 'Langkah Saat Hujan Abu Vulkanik',
        subtitle: 'Perlindungan pernapasan, air bersih, dan jarak pandang',
        sourceLabel: 'Materi kesiapsiagaan lokal tersimpan offline',
        reviewedDate: 'Ditinjau Des 2026',
        steps: [
          'Gunakan masker yang menutup hidung dan mulut serta kacamata pelindung saat berada di luar ruangan.',
          'Tutup rapat pintu, jendela, dan penampungan air bersih di rumah.',
          'Hindari berkendara saat jarak pandang terbatas dan pantau arahan resmi BPPTKG atau BPBD Sleman.',
        ],
      ),
      GuideItem(
        id: 'guide-tas-siaga',
        title: 'Daftar Tas Siaga Keluarga',
        subtitle:
            'Dokumen penting, obat rutin, senter, dan perlengkapan lansia',
        sourceLabel: 'Materi kesiapsiagaan lokal tersimpan offline',
        reviewedDate: 'Ditinjau Des 2026',
        steps: [
          'Simpan salinan dokumen keluarga dalam kantong kedap air.',
          'Siapkan obat rutin untuk minimal tiga hari, terutama bagi lansia dan balita.',
          'Bawa senter, baterai cadangan, air minum, dan pakaian hangat secukupnya.',
        ],
      ),
      GuideItem(
        id: 'guide-kontak',
        title: 'Kontak Koordinasi Wilayah',
        subtitle:
            'Posko Desa Umbulharjo, Puskesmas Cangkringan, dan BPBD Sleman',
        sourceLabel: 'Daftar kontak lokal tersimpan offline',
        reviewedDate: 'Ditinjau Des 2026',
        steps: [
          'Posko Balai Desa Umbulharjo terbuka untuk pencatatan kehadiran dan koordinasi warga.',
          'Untuk kondisi medis gawat darurat, hubungi langsung fasilitas kesehatan atau layanan darurat 112.',
          'Aplikasi JAGA tidak menggantikan layanan panggilan darurat 112 maupun peringatan resmi PVMBG.',
        ],
      ),
    ];
  }

  @override
  List<ResidentProfile> getScopedResidents(JagaRole role) {
    if (role == JagaRole.guest) {
      return const [];
    }
    if (role == JagaRole.warga) {
      return _residents.where((r) => r.isFamilyMember).toList(growable: false);
    }
    return List.unmodifiable(_residents);
  }

  @override
  List<VolunteerTask> getVolunteerTasks() {
    return const [
      VolunteerTask(
        id: 'task-1',
        subjectName: 'Mbah Supardi',
        dusunRt: 'Dusun Kinahrejo RT 01',
        category: 'Pendampingan mobilitas',
        priorityBand: PriorityBand.urgentReview,
        reason: 'Lansia butuh pendampingan menuju Posko Balai Desa',
        statusLabel: 'Perlu tindak lanjut',
      ),
      VolunteerTask(
        id: 'task-2',
        subjectName: 'Keluarga Budi Santoso',
        dusunRt: 'Dusun Kinahrejo RT 01',
        category: 'Penyampaian informasi',
        priorityBand: PriorityBand.followUp,
        reason: 'Belum mencatat konfirmasi informasi Siklus 02',
        statusLabel: 'Ditugaskan',
      ),
      VolunteerTask(
        id: 'task-3',
        subjectName: 'Ibu Siti Rahmawati',
        dusunRt: 'Dusun Kaliadem RT 02',
        category: 'Koordinasi penjemputan',
        priorityBand: PriorityBand.assistance,
        reason: 'Menunggu kendaraan dari Titik Kumpul Kaliadem',
        statusLabel: 'Sedang berjalan',
      ),
    ];
  }

  @override
  OperationSnapshot getOperationSnapshot() {
    return const OperationSnapshot(
      name: 'Operasi Evakuasi Umbulharjo 01',
      authorityRef: 'Referensi arahan BPBD Sleman No. 01',
      totalTargets: 16,
      cycleConfirmedHouseholds: 7,
      cycleTotalHouseholds: 12,
      verifiedShelter: 10,
      verifiedAssembly: 2,
      departed: 1,
      reportedTransit: 1,
      unknown: 2,
      openHelpRequests: 2,
      activeTasks: 3,
      openConflicts: 1,
      asOfLabel: 'Diperbarui 10 Des, 09.20 WIB',
    );
  }

  @override
  List<SyncQueueItem> getSyncQueue() => List.unmodifiable(_queue);

  @override
  Future<SyncQueueItem> confirmInformationReceipt() async {
    _infoConfirmed = true;
    final item = SyncQueueItem(
      id: 'evt-0${++_eventCounter}',
      title: 'Konfirmasi Informasi Siklus 02',
      detail: 'Tersimpan di perangkat, belum diterima server',
      statusLabel: 'Menunggu sinkron',
      timestampLabel: 'Baru saja',
      isPending: true,
    );
    _queue.insert(0, item);
    return item;
  }

  @override
  Future<SyncQueueItem> submitAssistanceRequest({
    required String memberName,
    required String category,
    required String note,
  }) async {
    final item = SyncQueueItem(
      id: 'evt-0${++_eventCounter}',
      title: 'Permintaan Pendampingan ($memberName)',
      detail: '$category. Tersimpan di perangkat, belum diterima server',
      statusLabel: 'Menunggu sinkron',
      timestampLabel: 'Baru saja',
      isPending: true,
    );
    _queue.insert(0, item);
    return item;
  }

  @override
  Future<List<SyncQueueItem>> recordRapidCheckIn({
    required String siteName,
    required List<String> residentIds,
  }) async {
    final created = <SyncQueueItem>[];
    for (final rid in residentIds) {
      final index = _residents.indexWhere((r) => r.id == rid);
      if (index != -1) {
        final person = _residents[index];
        _residents[index] = person.copyWith(
          whereabouts: WhereaboutsStatus.verifiedShelter,
          whereaboutsDetail: 'Terverifikasi di $siteName',
          lastObservedLabel: 'Baru saja (lokal)',
        );
        final item = SyncQueueItem(
          id: 'evt-0${++_eventCounter}',
          title: 'Kedatangan ${person.name}',
          detail: 'Tercatat fisik di $siteName, belum diterima server',
          statusLabel: 'Menunggu sinkron',
          timestampLabel: 'Baru saja',
          isPending: true,
        );
        _queue.insert(0, item);
        created.add(item);
      }
    }
    return created;
  }
}
