import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mipix_app/models/models.dart';
import 'package:mipix_app/providers/transfer_provider.dart';
import 'package:mipix_app/services/smb_service.dart';
import 'package:smb_connect/src/exceptions.dart' show SmbException;

/// 构造一个冲突候选，减少测试噪音。
ConflictCandidate _cand(String localPath, String album, String remotePath, int size) {
  return ConflictCandidate(
    localPath: localPath,
    albumName: album,
    remotePath: remotePath,
    size: size,
  );
}

/// 断连恢复相关单测：识别 socket 已关闭类错误、以及单文件「重连 + 有限重试」
/// 与整批「连续失败快速收敛」的策略。
void main() {
  group('SmbService.isConnectionError', () {
    test('识别本地 socket 已关闭类错误', () {
      expect(
        SmbService.isConnectionError(StateError('Bad state: StreamSink is closed')),
        isTrue,
      );
      expect(
        SmbService.isConnectionError(StateError('Bad state: Socket is closed')),
        isTrue,
      );
      expect(
        SmbService.isConnectionError("Can't read 8024 from Socket!"),
        isTrue,
      );
      expect(
        SmbService.isConnectionError(const SocketException('Connection reset by peer')),
        isTrue,
      );
      expect(
        SmbService.isConnectionError(TimeoutException('stall')),
        isTrue,
      );
    });

    test('不把宽泛的 bad state 与程序性错误误判为连接问题', () {
      expect(
        SmbService.isConnectionError(StateError('Bad state: parser is not ready')),
        isFalse,
      );
      expect(SmbService.isConnectionError(ArgumentError('invalid argument')), isFalse);
      expect(SmbService.isConnectionError(Exception('Access is denied.')), isFalse);
    });

    test('建连失败（裸字符串）也属于连接类错误', () {
      // 回归：vendored smb_connect 建连失败抛的是裸字符串而不是 SocketException。
      // 漏判会让一次 Wi-Fi 抖动把文件直接判死（线上 7 个失败的主因）。
      expect(SmbService.isConnectionError("Can't connect to 192.168.31.184"), isTrue);
      expect(SmbService.isConnectionError("Can't connect to nas"), isTrue);
      expect(
        SmbService.isConnectionError(
            const SocketException('Connection refused')),
        isTrue,
      );
      expect(
        SmbService.isConnectionError(
            const SocketException('Network is unreachable')),
        isTrue,
      );
    });

    test('SmbException 按 message 判定：toString 只有 "Instance of ..."', () {
      // 回归：SmbException 未覆写 toString()，只看 toString 会把会话过期当成
      // 业务失败直接丢弃（现场 IMG_20260823_042756.jpg 的失败原因）。
      final sessionGone = SmbException('NT_STATUS_NETWORK_NAME_DELETED');
      expect(sessionGone.toString(), "Instance of 'SmbException'");
      expect(SmbService.isConnectionError(sessionGone), isTrue);
      expect(
        SmbService.isConnectionError(SmbException('NT_STATUS_USER_SESSION_DELETED')),
        isTrue,
      );
    });
  });

  group('UploadFailureGuard', () {
    test('连续连接类失败达到阈值即停止本批', () {
      final guard = UploadFailureGuard(maxConsecutiveConnectionFailures: 3);
      guard.record(TimeoutException('t'));
      guard.record(StateError('Bad state: StreamSink is closed'));
      expect(guard.shouldStop, isFalse);
      guard.record(const SocketException('down'));
      expect(guard.shouldStop, isTrue);
    });

    test('非连接类失败会清零连续计数', () {
      final guard = UploadFailureGuard(maxConsecutiveConnectionFailures: 3);
      guard.record(TimeoutException('t'));
      guard.record(TimeoutException('t'));
      guard.record(Exception('Access is denied.'));
      guard.record(TimeoutException('t'));
      expect(guard.shouldStop, isFalse);
      expect(guard.consecutiveFailures, 1);
    });

    test('成功会清零连续计数', () {
      final guard = UploadFailureGuard(maxConsecutiveConnectionFailures: 2);
      guard.record(TimeoutException('t'));
      guard.recordSuccess();
      guard.record(TimeoutException('t'));
      expect(guard.shouldStop, isFalse);
    });
  });

  group('uploadWithRetry', () {
    test('连接类错误：先重建连接再重试，最终成功', () async {
      final guard = UploadFailureGuard();
      final calls = <String>[];
      var attempts = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          attempts += 1;
          calls.add('upload$attempts');
          if (attempts < 3) {
            throw StateError('Bad state: StreamSink is closed');
          }
        },
        reconnect: () async => calls.add('reconnect'),
      );
      expect(error, isNull);
      // 顺序必须是「上传失败 → 重建连接 → 再重试」，不是拿旧连接硬试。
      expect(calls, ['upload1', 'reconnect', 'upload2', 'reconnect', 'upload3']);
    });

    test('重连失败不再立即收敛：退避后继续重试，直到预算耗尽', () async {
      final guard = UploadFailureGuard();
      var uploads = 0;
      var reconnects = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          uploads += 1;
          throw TimeoutException('stall');
        },
        reconnect: () async {
          reconnects += 1;
          throw const SocketException('no route to host');
        },
      );
      expect(error, isA<TimeoutException>());
      // maxRetries = 3 → 共 4 次上传尝试：前 3 次各消耗一次预算并尝试重连。
      // 关键回归点：重连失败**不再**让第 1 次就直接判死。
      expect(uploads, 4);
      expect(reconnects, 3);
    });

    test('瞬断后链路恢复：重连先失败（连不上）后成功，文件最终成功', () async {
      final guard = UploadFailureGuard();
      var uploads = 0;
      var reconnects = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          uploads += 1;
          if (uploads < 3) throw StateError('Bad state: StreamSink is closed');
        },
        reconnect: () async {
          reconnects += 1;
          // 前两次重连都撞上「连不上服务端」，第三次网络已恢复。
          if (reconnects < 3) throw "Can't connect to 192.168.31.184";
        },
      );
      expect(error, isNull);
      expect(uploads, 3);
      expect(reconnects, 2);
    });

    test('非连接类错误不重试（如权限不足）', () async {
      final guard = UploadFailureGuard();
      var uploads = 0;
      var reconnects = 0;
      final error = await uploadWithRetry(
        guard: guard,
        upload: () async {
          uploads += 1;
          throw Exception('Access is denied.');
        },
        reconnect: () async => reconnects += 1,
      );
      expect(error, isNotNull);
      expect(uploads, 1);
      expect(reconnects, 0);
    });

    test('大文件分片（无重连回调）：连接类错误直接换一批新连接重试', () async {
      final guard = UploadFailureGuard();
      var attempts = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          attempts += 1;
          if (attempts < 2) throw const SocketException('reset');
        },
      );
      expect(error, isNull);
      expect(attempts, 2);
    });

    test('重试次数耗尽即收敛为失败', () async {
      final guard = UploadFailureGuard();
      var uploads = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          uploads += 1;
          throw TimeoutException('stall');
        },
        reconnect: () async {},
        maxRetries: 2,
      );
      expect(error, isA<TimeoutException>());
      expect(uploads, 3); // 首次 + 2 次重试
    });

    test('链路被判不可用后不再继续重试，队列尽快停止', () async {
      final guard = UploadFailureGuard(maxConsecutiveConnectionFailures: 1);
      var uploads = 0;
      var reconnects = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          uploads += 1;
          throw TimeoutException('stall');
        },
        reconnect: () async => reconnects += 1,
      );
      expect(error, isNotNull);
      expect(uploads, 1);
      expect(reconnects, 0);
      expect(guard.shouldStop, isTrue);
    });

    test('P0.1 每次失败都回调 onFailure：中间失败带尝试序号与重连结果', () async {
      final guard = UploadFailureGuard();
      final events = <UploadFailureEvent>[];
      var attempts = 0;
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async {
          attempts += 1;
          if (attempts < 3) throw StateError('Bad state: StreamSink is closed');
        },
        reconnect: () async {},
        onFailure: events.add,
      );
      expect(error, isNull);
      // upload1 / upload2 各失败一次并上报，upload3 成功不再上报。
      expect(events.map((e) => e.attempt), [1, 2]);
      expect(events.every((e) => e.connectionError), isTrue);
      expect(
        events.every((e) => e.reconnectAttempted && !e.reconnectFailed),
        isTrue,
      );
      expect(events.every((e) => !e.guardStopped), isTrue);
    });

    test('P0.1 重连失败时 onFailure 标记 reconnectFailed（且不再立即收敛）', () async {
      final guard = UploadFailureGuard();
      final events = <UploadFailureEvent>[];
      final error = await uploadWithRetry(
        guard: guard,
        backoff: (_) => Duration.zero,
        upload: () async => throw TimeoutException('stall'),
        reconnect: () async => throw const SocketException('no route to host'),
        onFailure: events.add,
      );
      expect(error, isA<TimeoutException>());
      // 重连失败不再立即收敛：3 次预算耗尽后还有一次「无预算」的收尾尝试。
      expect(events.map((e) => e.attempt), [1, 2, 3, 4]);
      expect(events.take(3).every((e) => e.reconnectAttempted), isTrue);
      expect(events.take(3).every((e) => e.reconnectFailed), isTrue);
      expect(events.last.reconnectAttempted, isFalse);
      expect(events.every((e) => e.connectionError), isTrue);
    });
  });

  group('reconcileSynced', () {
    test('任一相册清单为 null 即返回 null（放弃本轮，不清空记录）', () {
      final result = reconcileSynced(
        candidates: ['/s/DCIM/Camera/a.jpg', '/s/DCIM/X/b.jpg'],
        albumOf: {'/s/DCIM/Camera/a.jpg': '相机', '/s/DCIM/X/b.jpg': 'X'},
        remoteIndex: {'相机': {'a.jpg': 10}, 'X': null},
        localSizes: {'/s/DCIM/Camera/a.jpg': 10, '/s/DCIM/X/b.jpg': 20},
      );
      expect(result, isNull);
    });

    test('清单缺失（key 不存在）同样视为不完整', () {
      final result = reconcileSynced(
        candidates: ['/s/DCIM/Camera/a.jpg'],
        albumOf: {'/s/DCIM/Camera/a.jpg': '相机'},
        remoteIndex: {},
        localSizes: {'/s/DCIM/Camera/a.jpg': 10},
      );
      expect(result, isNull);
    });

    test('相册清单为空 map：该相册全部判为未备份', () {
      final result = reconcileSynced(
        candidates: ['/s/DCIM/Camera/a.jpg'],
        albumOf: {'/s/DCIM/Camera/a.jpg': '相机'},
        remoteIndex: {'相机': <String, int>{}},
        localSizes: {'/s/DCIM/Camera/a.jpg': 10},
      );
      expect(result, isNotNull);
      expect(result, isEmpty);
    });

    test('命中「同名同大小」保留；同名不同大小不保留', () {
      final result = reconcileSynced(
        candidates: ['/s/DCIM/Camera/a.jpg', '/s/DCIM/Camera/b.jpg'],
        albumOf: {
          '/s/DCIM/Camera/a.jpg': '相机',
          '/s/DCIM/Camera/b.jpg': '相机',
        },
        remoteIndex: {
          '相机': {'a.jpg': 10, 'b.jpg': 999},
        },
        localSizes: {'/s/DCIM/Camera/a.jpg': 10, '/s/DCIM/Camera/b.jpg': 20},
      );
      expect(result, {'/s/DCIM/Camera/a.jpg'});
    });

    test('本地文件已删除/不可读：丢弃记录', () {
      final result = reconcileSynced(
        candidates: ['/s/DCIM/Camera/gone.jpg'],
        albumOf: {'/s/DCIM/Camera/gone.jpg': '相机'},
        remoteIndex: {
          '相机': {'gone.jpg': 10},
        },
        localSizes: {},
      );
      expect(result, isEmpty);
    });

    test('识别不出相册（空串）不参与对账，也不影响清单完整性判定', () {
      final result = reconcileSynced(
        candidates: ['/other/x.jpg'],
        albumOf: {'/other/x.jpg': ''},
        remoteIndex: {},
        localSizes: {'/other/x.jpg': 5},
      );
      expect(result, isEmpty);
    });

    test('根目录（空串）提供远端索引时正常核对，避免误删已同步记录', () {
      final result = reconcileSynced(
        candidates: ['/root/a.jpg', '/root/b.jpg'],
        albumOf: {'/root/a.jpg': '', '/root/b.jpg': ''},
        remoteIndex: {
          '': {'a.jpg': 10, 'b.jpg': 99},
        },
        localSizes: {'/root/a.jpg': 10, '/root/b.jpg': 20},
      );
      expect(result, {'/root/a.jpg'});
    });

    test('根目录远端索引显式读取失败（null）时放弃本轮', () {
      final result = reconcileSynced(
        candidates: ['/root/a.jpg'],
        albumOf: {'/root/a.jpg': ''},
        remoteIndex: {'': null},
        localSizes: {'/root/a.jpg': 10},
      );
      expect(result, isNull);
    });
  });

  group('transferFailureMessage / normalizeTransferErrorMessage', () {
    test('连接类异常归为统一的断网提示，其余归为上传失败提示', () {
      expect(
        transferFailureMessage(const SocketException('Connection reset by peer')),
        transferConnectionFailedMessage,
      );
      expect(
        transferFailureMessage(Exception('disk full')),
        transferUploadFailedMessage,
      );
    });

    test('历史原始异常文案不再直接展示给用户', () {
      expect(normalizeTransferErrorMessage('Interrupted'),
          transferInterruptedMessage);
      expect(normalizeTransferErrorMessage('Cancelled by user'),
          transferCancelledMessage);
      expect(normalizeTransferErrorMessage('重连失败：SocketException'),
          transferConnectionFailedMessage);
      expect(normalizeTransferErrorMessage('本批已中断：Bad state'),
          transferBatchInterruptedMessage);
      expect(normalizeTransferErrorMessage("Instance of 'SmbException'"),
          transferUploadFailedMessage);
      expect(normalizeTransferErrorMessage('Exception: denied'),
          transferUploadFailedMessage);
      expect(normalizeTransferErrorMessage('SocketException: reset'),
          transferUploadFailedMessage);
      expect(normalizeTransferErrorMessage(conflictMsgRemoteLarger),
          conflictMsgRemoteLarger);
      expect(normalizeTransferErrorMessage(null), '');
    });
  });

  group('TransferStatus 终态语义', () {
    test('skipped 可 JSON round-trip 且保留原因', () {
      final task = TransferTask(
        id: '1',
        serverId: 's',
        transferType: TransferType.upload,
        remotePath: '相机/a.jpg',
        localPath: '/s/DCIM/Camera/a.jpg',
        totalBytes: 100,
        writtenBytes: 0,
        progress: 0,
        status: TransferStatus.skipped,
        errorMessage: conflictMsgRemoteLarger,
        createdAt: DateTime.parse('2026-01-01T00:00:00.000'),
        updatedAt: DateTime.parse('2026-01-01T00:00:00.000'),
      );
      final back = TransferTask.fromJson(task.toJson());
      expect(back.status, TransferStatus.skipped);
      expect(back.errorMessage, conflictMsgRemoteLarger);
    });

    test('clearCompleted：skipped 与 done/failed 清除，活动态保留', () {
      // 与既有语义一致：done 与 failed 都可被「清除已完成」清掉，现在 skipped 一并清除。
      expect(keepAfterClearCompleted(TransferStatus.skipped), isFalse);
      expect(keepAfterClearCompleted(TransferStatus.done), isFalse);
      expect(keepAfterClearCompleted(TransferStatus.failed), isFalse);
      expect(keepAfterClearCompleted(TransferStatus.pending), isTrue);
      expect(keepAfterClearCompleted(TransferStatus.running), isTrue);
      expect(keepAfterClearCompleted(TransferStatus.paused), isTrue);
    });
  });

  group('planConflicts', () {
    test('6.1 远端清单无该文件 → 正常上传', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {'相机': <String, int>{}},
      );
      expect(plan.uploads.length, 1);
      expect(plan.uploads.single.action, PlanAction.upload);
      expect(plan.uploads.single.needsHash, isFalse);
      expect(plan.probes, isEmpty);
      expect(plan.settled, isEmpty);
    });

    test('6.2 不同相册同名 → 各自上传', () {
      final plan = planConflicts(
        candidates: [
          _cand('/s/DCIM/A/x.jpg', 'A', 'A/x.jpg', 100),
          _cand('/s/DCIM/B/x.jpg', 'B', 'B/x.jpg', 200),
        ],
        remoteIndex: {'A': <String, int>{}, 'B': <String, int>{}},
      );
      expect(
        plan.uploads.map((d) => d.candidate.remotePath).toList(),
        ['A/x.jpg', 'B/x.jpg'],
      );
    });

    test('6.3 本地更大 → 上传替换', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 200)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      expect(plan.uploads.single.action, PlanAction.upload);
      expect(plan.uploads.single.needsHash, isFalse);
      expect(plan.settled, isEmpty);
    });

    test('6.4 远端更大 → 拒绝覆盖并给出原因', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 200},
        },
      );
      expect(plan.uploads, isEmpty);
      expect(plan.probes, isEmpty);
      expect(plan.settled.single.action, PlanAction.skipKeepRemote);
      expect(plan.settled.single.message, conflictMsgRemoteLarger);
    });

    test('6.5/6.6 同名同大小 → 进入哈希探针（不直接判已备份）', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      expect(plan.uploads, isEmpty);
      expect(plan.probes.single.needsHash, isTrue);
    });

    test('6.7 同批次同远端路径 → 取大者，落选带原因，反转输入结果一致', () {
      final small = _cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100);
      final big = _cand('/s/DCIM/Camera/a copy.jpg', '相机', '相机/a.jpg', 300);
      ConflictPlan run(List<ConflictCandidate> input) => planConflicts(
            candidates: input,
            remoteIndex: {'相机': <String, int>{}},
          );
      final p1 = run([small, big]);
      final p2 = run([big, small]);
      expect(p1.uploads.single.candidate.localPath, '/s/DCIM/Camera/a copy.jpg');
      expect(p1.settled.single.action, PlanAction.skipBatchCollision);
      expect(
        p1.settled.single.message,
        conflictMsgBatchCollision(winnerLarger: true, winnerName: 'a copy.jpg'),
      );
      expect(p2.uploads.single.candidate.localPath, p1.uploads.single.candidate.localPath);
      expect(p2.settled.single.message, p1.settled.single.message);
    });

    test('6.8 清单读取失败（null）→ fail-closed，全部不写', () {
      final plan = planConflicts(
        candidates: [
          _cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100),
          _cand('/s/DCIM/Camera/b.jpg', '相机', '相机/b.jpg', 200),
        ],
        remoteIndex: {'相机': null},
      );
      expect(plan.uploads, isEmpty);
      expect(plan.probes, isEmpty);
      expect(plan.settled.length, 2);
      expect(plan.settled.every((d) => d.action == PlanAction.failUnknown), isTrue);
      expect(plan.settled.first.message, conflictMsgRemoteManifestFailed);
    });

    test('清单 key 缺失同样视为不可知（fail-closed）', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {},
      );
      expect(plan.uploads, isEmpty);
      expect(plan.settled.single.action, PlanAction.failUnknown);
    });

    test('同批次同远端路径遇到清单读取失败时整组都可重试', () {
      final plan = planConflicts(
        candidates: [
          _cand('/s/DCIM/Camera/a.jpg', '相机', '相机/x.jpg', 100),
          _cand('/s/DCIM/Camera/b.jpg', '相机', '相机/x.jpg', 200),
        ],
        remoteIndex: {'相机': null},
      );

      expect(plan.uploads, isEmpty);
      expect(plan.probes, isEmpty);
      expect(plan.settled, hasLength(2));
      expect(plan.settled.every((d) => d.action == PlanAction.failUnknown), isTrue);
      expect(
        plan.settled.every((d) => d.message == conflictMsgRemoteManifestFailed),
        isTrue,
      );
    });

    test('6.10 同批次同路径同大小 → 按固定规则择一，落选不称胜者更大', () {
      final a = _cand('/s/DCIM/Camera/a.jpg', '相机', '相机/x.jpg', 100);
      final b = _cand('/s/DCIM/Camera/b.jpg', '相机', '相机/x.jpg', 100);
      ConflictPlan run(List<ConflictCandidate> input) => planConflicts(
            candidates: input,
            remoteIndex: {'相机': <String, int>{}},
          );
      final p1 = run([a, b]);
      final p2 = run([b, a]);
      expect(p1.uploads.single.candidate.localPath, '/s/DCIM/Camera/a.jpg');
      expect(p2.uploads.single.candidate.localPath, '/s/DCIM/Camera/a.jpg');
      expect(
        p1.settled.single.message,
        conflictMsgBatchCollision(winnerLarger: false, winnerName: 'a.jpg'),
      );
      expect(p1.settled.single.message!.contains('更大'), isFalse);
    });

    test('同路径同大小合并为单个 probe（避免重复哈希同一远端文件）', () {
      final plan = planConflicts(
        candidates: [
          _cand('/s/DCIM/Camera/a.jpg', '相机', '相机/x.jpg', 100),
          _cand('/s/DCIM/Camera/b.jpg', '相机', '相机/x.jpg', 100),
        ],
        remoteIndex: {
          '相机': {'x.jpg': 100},
        },
      );
      expect(plan.probes.length, 1);
      expect(plan.settled.single.action, PlanAction.skipBatchCollision);
    });

    test('根目录候选（albumName == ""）可正确读取远端索引', () {
      final plan = planConflicts(
        candidates: [_cand('/storage/emulated/0/root.jpg', '', 'root.jpg', 100)],
        remoteIndex: {
          '': {'root.jpg': 200},
        },
      );
      expect(plan.uploads, isEmpty);
      expect(plan.settled.single.action, PlanAction.skipKeepRemote);
    });

    test('根目录索引为 null → fail-closed', () {
      final plan = planConflicts(
        candidates: [_cand('/storage/emulated/0/root.jpg', '', 'root.jpg', 100)],
        remoteIndex: {'': null},
      );
      expect(plan.uploads, isEmpty);
      expect(plan.settled.single.action, PlanAction.failUnknown);
    });
  });

  group('resolveHashProbes', () {
    test('6.5 同大同哈希相同 → skipSynced（视为已备份）', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      final res = resolveHashProbes(
        probes: plan.probes,
        remoteHashes: {'相机/a.jpg': 'abc'},
        localHashes: {'相机/a.jpg': 'abc'},
      );
      expect(res.single.action, PlanAction.skipSynced);
      expect(res.single.message, isNull);
    });

    test('6.6 同大同哈希不同 → 保留远端并提示', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      final res = resolveHashProbes(
        probes: plan.probes,
        remoteHashes: {'相机/a.jpg': 'remote'},
        localHashes: {'相机/a.jpg': 'local'},
      );
      expect(res.single.action, PlanAction.skipKeepRemote);
      expect(res.single.message, conflictMsgSameSizeDifferent);
    });

    test('6.9 远端哈希失败（null）→ failUnknown，绝不误判相同', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      final res = resolveHashProbes(
        probes: plan.probes,
        remoteHashes: {'相机/a.jpg': null},
        localHashes: {'相机/a.jpg': 'abc'},
      );
      expect(res.single.action, PlanAction.failUnknown);
      expect(res.single.message, conflictMsgRemoteHashFailed);
    });

    test('6.9 远端哈希缺失（未回填）同样 failUnknown', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      final res = resolveHashProbes(
        probes: plan.probes,
        remoteHashes: {},
        localHashes: {},
      );
      expect(res.single.action, PlanAction.failUnknown);
    });

    test('6.11 本地哈希失败 → failLocalUnreadable（本地文件错误文案）', () {
      final plan = planConflicts(
        candidates: [_cand('/s/DCIM/Camera/a.jpg', '相机', '相机/a.jpg', 100)],
        remoteIndex: {
          '相机': {'a.jpg': 100},
        },
      );
      final res = resolveHashProbes(
        probes: plan.probes,
        remoteHashes: {'相机/a.jpg': 'abc'},
        localHashes: {'相机/a.jpg': null},
      );
      expect(res.single.action, PlanAction.failLocalUnreadable);
      expect(res.single.message, conflictMsgLocalReadFailed);
    });
  });

  group('P1 队列可见性', () {
    TransferTask task({
      required String id,
      String serverId = 's1',
      String localPath = '/s/DCIM/Camera/a.jpg',
      TransferType type = TransferType.upload,
      TransferStatus status = TransferStatus.failed,
      DateTime? createdAt,
      DateTime? updatedAt,
    }) {
      final at = createdAt ?? DateTime.parse('2026-01-01T00:00:00.000');
      return TransferTask(
        id: id,
        serverId: serverId,
        transferType: type,
        remotePath: '相机/a.jpg',
        localPath: localPath,
        totalBytes: 100,
        writtenBytes: 0,
        progress: 0,
        status: status,
        errorMessage: null,
        createdAt: at,
        updatedAt: updatedAt ?? at,
      );
    }

    test('dropStaleFailedUploads 只移除「同服务器+同路径」的失败上传项', () {
      final tasks = [
        task(id: 'stale'), // 同服务器同路径失败 → 移除
        task(id: 'otherPath', localPath: '/s/DCIM/Camera/b.jpg'), // 其他路径 → 保留
        task(id: 'otherServer', serverId: 's2'), // 其他服务器 → 保留
        task(id: 'notFailed', status: TransferStatus.done), // 非失败 → 保留
        task(id: 'download', type: TransferType.download), // 非上传 → 保留
      ];
      final out = dropStaleFailedUploads(
        tasks: tasks,
        serverId: 's1',
        localPaths: {'/s/DCIM/Camera/a.jpg'},
      );
      final ids = out.map((t) => t.id).toSet();
      expect(ids.contains('stale'), isFalse);
      expect(ids, containsAll(['otherPath', 'otherServer', 'notFailed', 'download']));
    });

    test('compareTransferTasks：运行中 > 等待中 > 终态', () {
      final running = task(id: 'r', status: TransferStatus.running);
      final pending = task(id: 'p', status: TransferStatus.pending);
      final done = task(id: 'd', status: TransferStatus.done);
      final list = [done, pending, running]..sort(compareTransferTasks);
      expect(list.map((t) => t.id).toList(), ['r', 'p', 'd']);
    });

    test('compareTransferTasks：终态按最近更新优先，进行中按提交时间升序', () {
      final olderDone = task(
          id: 'oldDone',
          status: TransferStatus.done,
          updatedAt: DateTime.parse('2026-01-01T00:00:00.000'));
      final newerDone = task(
          id: 'newDone',
          status: TransferStatus.done,
          updatedAt: DateTime.parse('2026-01-02T00:00:00.000'));
      final firstPending = task(
          id: 'p1',
          status: TransferStatus.pending,
          createdAt: DateTime.parse('2026-01-01T00:00:00.000'));
      final secondPending = task(
          id: 'p2',
          status: TransferStatus.pending,
          createdAt: DateTime.parse('2026-01-02T00:00:00.000'));
      final list = [
        olderDone,
        firstPending,
        newerDone,
        secondPending,
      ]..sort(compareTransferTasks);
      expect(list.map((t) => t.id).toList(),
          ['p1', 'p2', 'newDone', 'oldDone']);
    });

    test('phase/phaseBytes 可 JSON round-trip，且旧记录缺字段时回退 preparing', () {
      final withPhase = TransferTask(
        id: '1',
        serverId: 's',
        transferType: TransferType.upload,
        remotePath: '相机/a.jpg',
        localPath: '/s/DCIM/Camera/a.jpg',
        totalBytes: 100,
        writtenBytes: 100,
        progress: 0.8,
        status: TransferStatus.running,
        phase: TransferPhase.finalizing,
        phaseBytes: 42,
        phaseStartedAt: DateTime.parse('2026-01-01T00:00:00.000'),
        createdAt: DateTime.parse('2026-01-01T00:00:00.000'),
        updatedAt: DateTime.parse('2026-01-01T00:00:00.000'),
      );
      final back = TransferTask.fromJson(withPhase.toJson());
      expect(back.phase, TransferPhase.finalizing);
      expect(back.phaseBytes, 42);
      expect(back.phaseStartedAt, isNotNull);

      // 向后兼容：旧版 JSON 没有 phase 字段时回退到 preparing，不抛异常。
      final legacy = withPhase.toJson()
        ..remove('phase')
        ..remove('phase_bytes')
        ..remove('phase_started_at');
      final legacyBack = TransferTask.fromJson(legacy);
      expect(legacyBack.phase, TransferPhase.preparing);
      expect(legacyBack.phaseBytes, 0);
      expect(legacyBack.phaseStartedAt, isNull);
    });
  });
}
