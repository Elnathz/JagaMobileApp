import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

class _QueuedRecoveryAdapter implements HttpClientAdapter {
  final List<(String method, String path, Map<String, dynamic>? body)>
  requests = <(String, String, Map<String, dynamic>?)>[];
  final List<ResponseBody Function(RequestOptions options)> _handlers =
      <ResponseBody Function(RequestOptions options)>[];

  void enqueueJson(int statusCode, Map<String, dynamic> body) {
    _handlers.add((_) {
      return ResponseBody.fromString(
        jsonEncode(body),
        statusCode,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    });
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, dynamic>? parsedBody;
    if (options.data is Map<String, dynamic>) {
      parsedBody = options.data as Map<String, dynamic>;
    }
    requests.add((options.method, options.path, parsedBody));
    if (_handlers.isEmpty) {
      throw StateError(
        'No stubbed response for ${options.method} ${options.path}',
      );
    }
    return _handlers.removeAt(0)(options);
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _envelope(
  Object? data, {
  String mode = 'fixture',
  int scopeEpoch = 1,
}) {
  return <String, dynamic>{
    'data': data,
    'meta': <String, dynamic>{
      'request_id': 'req-recovery-1',
      'server_time': '2026-12-13T10:00:00Z',
      'mode': mode,
      'scope_epoch': scopeEpoch,
    },
  };
}

void main() {
  const opId = '10000000-0000-4000-8000-000000000001';
  const caseId = '10000000-0000-4000-8000-000000000002';
  const communityId = '10000000-0000-4000-8000-000000000003';
  const subjectId = '10000000-0000-4000-8000-000000000004';

  group('WBS 3.21 RecoveryApi wire & cross-mode isolation', () {
    test(
      'parses recovery cases, lifecycle phase, and evaluation while rejecting cross-mode leaks',
      () async {
        final adapter = _QueuedRecoveryAdapter();
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = adapter;
        final api = RecoveryApi(ApiClient(dio));

        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'case_id': caseId,
                'mode': 'operational',
                'source_operation_id': opId,
                'original_help_id': null,
                'subject_kind': 'household',
                'subject_ref': 'RT01-HH01',
                'category': 'shelter_support',
                'status': 'OPEN',
                'assignee_ref': null,
                'next_review_at': '2026-12-14T08:00:00Z',
                'version': 1,
                'created_at': '2026-12-13T09:00:00Z',
                'updated_at': '2026-12-13T09:00:00Z',
              },
            ],
            'next_cursor': null,
          }),
        );

        final cases = await api.fetchRecoveryCases(
          mode: AppMode.operational,
          accessToken: 'tok',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 1,
        );
        expect(cases.length, 1);
        expect(cases.first.caseId, caseId);
        expect(cases.first.status, RecoveryCaseStatus.open);
        expect(cases.first.mode, AppMode.operational);

        // Cross-mode leak: server returns drill item under operational query -> rejected fail-closed
        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'case_id': caseId,
                'mode': 'drill',
                'source_operation_id': opId,
                'original_help_id': null,
                'subject_kind': 'household',
                'subject_ref': 'RT01-HH01',
                'category': 'shelter_support',
                'status': 'OPEN',
                'assignee_ref': null,
                'next_review_at': null,
                'version': 1,
                'created_at': '2026-12-13T09:00:00Z',
                'updated_at': '2026-12-13T09:00:00Z',
              },
            ],
            'next_cursor': null,
          }),
        );
        await expectLater(
          api.fetchRecoveryCases(
            mode: AppMode.operational,
            accessToken: 'tok',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 1,
          ),
          throwsA(
            isA<AppFailure>().having(
              (f) => f.code,
              'code',
              'MODE_ISOLATION_VIOLATION',
            ),
          ),
        );

        // Evaluation parsing with nullable RT-scoped unlisted_visitors_unmatched
        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'operation_id': opId,
            'mode': 'operational',
            'operation_status': 'CLOSED',
            'snapshot_version': 2,
            'small_cell_suppressed': true,
            'external_view': true,
            'notes': 'Evaluasi pasca penutupan',
            'as_of': '2026-12-13T10:00:00Z',
            'disclaimer': 'Bukan penilaian kelayakan rumah.',
            'metrics': <String, dynamic>{
              'initial_targets_count': 16,
              'active_targets_count': 16,
              'verified_shelter': 10,
              'verified_assembly': 2,
              'verified_departed': 1,
              'verified_elsewhere': 0,
              'verified_checked_out': 1,
              'verified_returned': 1,
              'reported_unverified': 0,
              'unknown': 1,
              'conflicts': 0,
              'unlisted_visitors_unmatched': null,
              'unmet_needs_open': 2,
              'help_requests_open': 1,
              'recovery_cases_open': 1,
              'recovery_cases_resolved': 0,
              'recovery_cases_closed': 0,
              'area_breakdown': <Map<String, dynamic>>[
                <String, dynamic>{
                  'area_label': 'RT 01',
                  'total_targets': null,
                  'verified_shelter': null,
                  'verified_other': null,
                  'unknown': null,
                  'suppressed': true,
                },
              ],
            },
          }),
        );
        final eval = await api.fetchOperationEvaluation(
          operationId: opId,
          expectedMode: AppMode.operational,
          external: true,
          accessToken: 'tok',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 1,
        );
        expect(eval.smallCellSuppressed, isTrue);
        expect(eval.unlistedVisitorsUnmatched, isNull);
        expect(eval.recoveryCasesOpen, 1);
        expect(eval.areaBreakdown.single.suppressed, isTrue);

        // Lifecycle phase parsing
        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'community_id': communityId,
            'mode': 'operational',
            'phase': 'RECOVERY',
            'authority_ref': 'BPBD-02',
            'authority_source': 'BPBD',
            'authority_issued_at': '2026-12-13T09:30:00Z',
            'operation_id': opId,
            'version': 3,
            'updated_at': '2026-12-13T09:31:00Z',
            'manual_authority_only': true,
          }),
        );
        final phase = await api.fetchLifecyclePhase(
          mode: AppMode.operational,
          accessToken: 'tok',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 1,
        );
        expect(phase.phase, DisasterPhase.recovery);
        expect(phase.manualAuthorityOnly, isTrue);
        expect(phase.version, 3);
      },
    );
    test(
      'paginates recovery cases across next_cursor (>100 items) and parses WAITING_VERIFICATION & all action wires',
      () async {
        final adapter = _QueuedRecoveryAdapter();
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = adapter;
        final api = RecoveryApi(ApiClient(dio));

        Map<String, dynamic> caseJson(int idx, String status) =>
            <String, dynamic>{
              'case_id':
                  '10000000-0000-4000-8000-${idx.toString().padLeft(12, '0')}',
              'mode': 'operational',
              'source_operation_id': opId,
              'original_help_id': null,
              'subject_kind': 'household',
              'subject_ref': 'Keluarga $idx',
              'category': 'shelter_support',
              'status': status,
              'assignee_ref': null,
              'next_review_at': null,
              'version': 1,
              'created_at': '2026-12-13T09:00:00Z',
              'updated_at': '2026-12-13T09:00:00Z',
            };

        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'items': List<Map<String, dynamic>>.generate(
              100,
              (i) => caseJson(i + 1, 'OPEN'),
            ),
            'next_cursor': '100',
          }),
        );
        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              caseJson(101, 'WAITING_VERIFICATION'),
            ],
            'next_cursor': null,
          }),
        );

        final allCases = await api.fetchRecoveryCases(
          mode: AppMode.operational,
          accessToken: 'tok',
          expectedDataMode: DataMode.fixture,
          expectedScopeEpoch: 1,
        );
        expect(allCases.length, 101);
        expect(allCases.last.status, RecoveryCaseStatus.waitingVerification);
        expect(adapter.requests.length, 2);

        for (final action in RecoveryCaseAction.values) {
          adapter.enqueueJson(
            200,
            _envelope(
              caseJson(
                1,
                action == RecoveryCaseAction.submitVerification
                    ? 'WAITING_VERIFICATION'
                    : 'OPEN',
              ),
            ),
          );
          await api.actOnRecoveryCase(
            command: RecoveryCaseActionCommand(
              mode: AppMode.operational,
              caseId: caseId,
              expectedVersion: 1,
              action: action,
              assigneeMembershipId: action == RecoveryCaseAction.assign
                  ? subjectId
                  : null,
              reason: 'Uji wire ${action.wireName}',
              evidenceRef: action == RecoveryCaseAction.resolve
                  ? '10000000-0000-4000-8000-000000000099'
                  : null,
            ),
            accessToken: 'tok',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 1,
          );
          expect(adapter.requests.last.$3?['action'], action.wireName);
        }
      },
    );
    test(
      'rejects repeated next_cursor to prevent infinite pagination loop',
      () async {
        final adapter = _QueuedRecoveryAdapter();
        final dio = Dio(BaseOptions(baseUrl: 'https://jaga.example.invalid'))
          ..httpClientAdapter = adapter;
        final api = RecoveryApi(ApiClient(dio));

        Map<String, dynamic> caseJson(int idx) => <String, dynamic>{
          'case_id':
              '10000000-0000-4000-8000-${idx.toString().padLeft(12, '0')}',
          'mode': 'operational',
          'source_operation_id': opId,
          'original_help_id': null,
          'subject_kind': 'household',
          'subject_ref': 'hh:00000000000$idx',
          'category': 'shelter_support',
          'status': 'OPEN',
          'assignee_ref': null,
          'next_review_at': null,
          'version': 1,
          'created_at': '2026-12-13T09:00:00Z',
          'updated_at': '2026-12-13T09:00:00Z',
        };

        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'items': <Map<String, dynamic>>[caseJson(1)],
            'next_cursor': 'dup-cursor',
          }),
        );
        adapter.enqueueJson(
          200,
          _envelope(<String, dynamic>{
            'items': <Map<String, dynamic>>[caseJson(2)],
            'next_cursor': 'dup-cursor',
          }),
        );

        await expectLater(
          () => api.fetchRecoveryCases(
            mode: AppMode.operational,
            accessToken: 'tok',
            expectedDataMode: DataMode.fixture,
            expectedScopeEpoch: 1,
          ),
          throwsA(
            isA<AppFailure>().having(
              (e) => e.kind,
              'kind',
              AppFailureKind.malformedPayload,
            ),
          ),
        );
      },
    );
  });

  group('WBS 3.21 FakeJagaRepository recovery & CAS isolation', () {
    test(
      'isolates operational vs drill recovery, enforces CAS, role bounds, history, and all backend actions',
      () async {
        final repo = FakeJagaRepository();
        addTearDown(repo.dispose);

        final relawanPreLogin = await repo.login(
          username: 'relawan',
          password: 'password-demo-valid',
          deviceLabel: 'Test Device',
        );
        expect(relawanPreLogin, isA<AppSuccess<SessionState>>());
        final relawanAssigneeId =
            (relawanPreLogin as AppSuccess<SessionState>).data.membershipId!;

        final loginRes = await repo.login(
          username: 'koor_desa',
          password: 'password-demo-valid',
          deviceLabel: 'Test Device',
        );
        expect(loginRes, isA<AppSuccess<SessionState>>());

        final initialOpCases = await repo
            .watchRecoveryCases(AppMode.operational)
            .first;

        const otherHouseholdId = '20000000-0000-4000-8000-000000000904';
        final createdOp = await repo.createRecoveryCase(
          const CreateRecoveryCaseCommand(
            idempotencyKey: 'rec-repo-create-1',
            mode: AppMode.operational,
            sourceOperationId: opId,
            subjectKind: 'household',
            subjectId: otherHouseholdId,
            category: 'medication_continuity',
          ),
        );
        expect(createdOp, isA<AppSuccess<RecoveryCaseView>>());
        final caseView = (createdOp as AppSuccess<RecoveryCaseView>).data;
        expect(caseView.subjectRef, startsWith('hh:'));
        expect(caseView.subjectRef, isNot(otherHouseholdId));

        final opCases = await repo
            .watchRecoveryCases(AppMode.operational)
            .first;
        final drillCases = await repo.watchRecoveryCases(AppMode.drill).first;
        expect(opCases.length, initialOpCases.length + 1);
        expect(opCases.any((c) => c.caseId == caseView.caseId), isTrue);
        expect(drillCases, isEmpty);

        // Invalid assignee UUID outside community memberships is rejected
        final invalidAssign = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-bad-assignee',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: caseView.version,
            action: RecoveryCaseAction.assign,
            assigneeMembershipId: '99999999-9999-4999-8999-999999999999',
            reason: 'Uji anggota tidak dikenal',
          ),
        );
        expect(invalidAssign, isA<AppError<RecoveryCaseView>>());
        expect(
          (invalidAssign as AppError<RecoveryCaseView>).failure.kind,
          AppFailureKind.validation,
        );

        // Stale CAS expectedVersion fails with conflict
        final staleAct = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-stale',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: 99,
            action: RecoveryCaseAction.start,
            reason: 'Cek lapangan',
          ),
        );
        expect(staleAct, isA<AppError<RecoveryCaseView>>());
        expect(
          (staleAct as AppError<RecoveryCaseView>).failure.kind,
          AppFailureKind.conflict,
        );

        // ASSIGN keeps OPEN, START -> IN_PROGRESS, SUBMIT_VERIFICATION -> WAITING_VERIFICATION,
        // RESOLVE -> RESOLVED, CLOSE -> CLOSED, REOPEN -> OPEN
        final assigned = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-assign',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: caseView.version,
            action: RecoveryCaseAction.assign,
            assigneeMembershipId: relawanAssigneeId,
            reason: 'Tugaskan relawan',
          ),
        );
        expect(assigned, isA<AppSuccess<RecoveryCaseView>>());
        final v2 = (assigned as AppSuccess<RecoveryCaseView>).data;
        expect(v2.status, RecoveryCaseStatus.open);
        expect(v2.version, 2);
        expect(v2.assigneeRef, startsWith('staff:'));

        final started = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-start',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: v2.version,
            action: RecoveryCaseAction.start,
            reason: 'Mulai kunjungan',
          ),
        );
        final v3 = (started as AppSuccess<RecoveryCaseView>).data;
        expect(v3.status, RecoveryCaseStatus.inProgress);

        final submitted = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-submit',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: v3.version,
            action: RecoveryCaseAction.submitVerification,
            reason: 'Ajukan verifikasi',
          ),
        );
        final v4 = (submitted as AppSuccess<RecoveryCaseView>).data;
        expect(v4.status, RecoveryCaseStatus.waitingVerification);

        final resolved = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-resolve',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: v4.version,
            action: RecoveryCaseAction.resolve,
            evidenceRef: '10000000-0000-4000-8000-000000000099',
            reason: 'Selesai ditangani',
          ),
        );
        final v5 = (resolved as AppSuccess<RecoveryCaseView>).data;
        expect(v5.status, RecoveryCaseStatus.resolved);

        final closed = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-close',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: v5.version,
            action: RecoveryCaseAction.close,
            reason: 'Tutup kasus',
          ),
        );
        final v6 = (closed as AppSuccess<RecoveryCaseView>).data;
        expect(v6.status, RecoveryCaseStatus.closed);

        final reopened = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-act-reopen',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: v6.version,
            action: RecoveryCaseAction.reopen,
            reason: 'Buka ulang untuk tindak lanjut',
          ),
        );
        final v7 = (reopened as AppSuccess<RecoveryCaseView>).data;
        expect(v7.status, RecoveryCaseStatus.open);
        expect(v7.version, 7);

        // History records CREATE + 6 actions in chronological order
        final historyRes = await repo.fetchRecoveryCaseHistory(caseView.caseId);
        expect(historyRes, isA<AppSuccess<List<RecoveryCaseHistoryEntry>>>());
        final history =
            (historyRes as AppSuccess<List<RecoveryCaseHistoryEntry>>).data;
        expect(history.length, 7);
        expect(history.first.action, 'CREATED');
        expect(history[3].action, 'SUBMIT_VERIFICATION');
        expect(history[3].newStatus, RecoveryCaseStatus.waitingVerification);
        expect(history.last.action, 'REOPEN');

        // Lifecycle phase transition isolated to operational & enforces CAS (null & stale rejected)
        final currentPhase = await repo
            .watchLifecyclePhase(AppMode.operational)
            .first;
        final phaseRes = await repo.transitionLifecyclePhase(
          TransitionPhaseCommand(
            idempotencyKey: 'rec-repo-phase-1',
            mode: AppMode.operational,
            expectedVersion: currentPhase?.version,
            phase: DisasterPhase.recovery,
            authorityRef: 'SIMULASI-REC-01',
            authoritySource: 'Koordinator Simulasi',
            authorityIssuedAtUtc: DateTime.utc(2026, 12, 13, 10, 0),
            operationId: opId,
            reason: 'Masa pemulihan dimulai',
          ),
        );
        expect(phaseRes, isA<AppSuccess<LifecyclePhaseView>>());
        expect(
          (await repo.watchLifecyclePhase(AppMode.operational).first)?.phase,
          DisasterPhase.recovery,
        );
        expect(
          (await repo.watchLifecyclePhase(AppMode.drill).first)?.phase,
          DisasterPhase.preparedness,
        );

        // Null expectedVersion when phase already exists must fail with conflict
        final nullCasPhase = await repo.transitionLifecyclePhase(
          TransitionPhaseCommand(
            idempotencyKey: 'rec-repo-phase-null-cas',
            mode: AppMode.operational,
            expectedVersion: null,
            phase: DisasterPhase.preparedness,
            authorityRef: 'SIMULASI-PREP-02',
            authoritySource: 'Koordinator Simulasi',
            authorityIssuedAtUtc: DateTime.utc(2026, 12, 13, 11, 0),
            reason: 'Uji CAS null',
          ),
        );
        expect(nullCasPhase, isA<AppError<LifecyclePhaseView>>());
        expect(
          (nullCasPhase as AppError<LifecyclePhaseView>).failure.kind,
          AppFailureKind.conflict,
        );

        // Relawan without manage_recovery cannot create or evaluate; assigned relawan can START
        final relawanLogin = await repo.login(
          username: 'relawan',
          password: 'password-demo-valid',
          deviceLabel: 'Test Device',
        );
        expect(relawanLogin, isA<AppSuccess<SessionState>>());
        final relawanDeniedCreate = await repo.createRecoveryCase(
          const CreateRecoveryCaseCommand(
            idempotencyKey: 'rec-repo-relawan-denied',
            mode: AppMode.operational,
            sourceOperationId: opId,
            subjectKind: 'household',
            subjectId: subjectId,
            category: 'shelter_support',
          ),
        );
        expect(
          (relawanDeniedCreate as AppError<RecoveryCaseView>).failure.kind,
          AppFailureKind.forbidden,
        );
        final relawanDeniedEval = await repo.fetchOperationEvaluation(opId);
        expect(
          (relawanDeniedEval as AppError<OperationEvaluationView>).failure.kind,
          AppFailureKind.forbidden,
        );
        final relawanAssignedStart = await repo.actOnRecoveryCase(
          RecoveryCaseActionCommand(
            idempotencyKey: 'rec-repo-relawan-start',
            mode: AppMode.operational,
            caseId: caseView.caseId,
            expectedVersion: v7.version,
            action: RecoveryCaseAction.start,
            reason: 'Relawan ditugaskan mulai',
          ),
        );
        expect(relawanAssignedStart, isA<AppSuccess<RecoveryCaseView>>());

        // Warga only sees own household recovery cases (UI57), cannot read history or create recovery cases
        final wargaLogin = await repo.login(
          username: 'warga',
          password: 'password-demo-valid',
          deviceLabel: 'Test Device',
        );
        expect(wargaLogin, isA<AppSuccess<SessionState>>());
        final wargaCases = await repo
            .watchRecoveryCases(AppMode.operational)
            .first;
        expect(wargaCases.any((c) => c.caseId == caseView.caseId), isFalse);
        final wargaHistory = await repo.fetchRecoveryCaseHistory(
          caseView.caseId,
        );
        expect(
          (wargaHistory as AppError<List<RecoveryCaseHistoryEntry>>)
              .failure
              .kind,
          AppFailureKind.forbidden,
        );
        final denied = await repo.createRecoveryCase(
          const CreateRecoveryCaseCommand(
            idempotencyKey: 'rec-repo-warga-denied',
            mode: AppMode.operational,
            sourceOperationId: opId,
            subjectKind: 'household',
            subjectId: subjectId,
            category: 'shelter_support',
          ),
        );
        expect(denied, isA<AppError<RecoveryCaseView>>());
        expect(
          (denied as AppError<RecoveryCaseView>).failure.kind,
          AppFailureKind.forbidden,
        );

        // RT coordinator cannot access or act on out-of-area recovery cases
        final rtCases = await (() async {
          await repo.login(
            username: 'koor_rt',
            password: 'password-demo-valid',
            deviceLabel: 'Test Device',
          );
          return repo.watchRecoveryCases(AppMode.operational).first;
        })();
        final outOfScopeCase = opCases.firstWhere(
          (c) => !rtCases.any((r) => r.caseId == c.caseId),
        );
        final rtOutOfAreaHistory = await repo.fetchRecoveryCaseHistory(
          outOfScopeCase.caseId,
        );
        expect(
          (rtOutOfAreaHistory as AppError<List<RecoveryCaseHistoryEntry>>)
              .failure
              .kind,
          AppFailureKind.forbidden,
        );
      },
    );
  });
}
