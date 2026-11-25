// S-6 seenIds 账本持久化的测试：跨进程可读、脏数据不炸、过期自清理。
import 'package:flutter_test/flutter_test.dart';
import 'package:tianqi/data/background/alert_poll_seen_store.dart';
import 'package:tianqi/data/cache/key_value_store.dart';
import 'package:tianqi/domain/notifications/alert_poll.dart';

const int kNow = 1795536000;

void main() {
  test('空存储 → 空表', () async {
    final AlertPollSeenStore store = AlertPollSeenStore(MemoryKeyValueStore());
    expect(await store.read(now: kNow), isEmpty);
  });

  test('写入后能原样读回（跨进程的基本保证）', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    await AlertPollSeenStore(kv).write(<String, int>{'A1': kNow}, now: kNow);

    // 新建一个 store 实例，模拟后台 isolate 的「全新对象」。
    final AlertPollSeenStore reopened = AlertPollSeenStore(kv);
    expect(await reopened.read(now: kNow), <String, int>{'A1': kNow});
  });

  test('写入空表 → 删掉 key（不留一堆 {}）', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    final AlertPollSeenStore store = AlertPollSeenStore(kv);
    await store.write(<String, int>{'A1': kNow}, now: kNow);
    await store.write(const <String, int>{}, now: kNow);
    expect(await kv.getString(AlertPollSeenStore.key), isNull);
  });

  test('写入时顺手清掉过期项', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    final AlertPollSeenStore store = AlertPollSeenStore(kv);
    await store.write(<String, int>{
      'old': kNow - kAlertSeenRetentionSeconds,
      'fresh': kNow - 60,
    }, now: kNow);
    expect(await store.read(now: kNow), <String, int>{'fresh': kNow - 60});
  });

  test('读取时也清掉过期项（读进来就不含过期）', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    await kv.setString(
      AlertPollSeenStore.key,
      '{"old":${kNow - kAlertSeenRetentionSeconds},"fresh":${kNow - 60}}',
    );
    expect(
      await AlertPollSeenStore(kv).read(now: kNow),
      <String, int>{'fresh': kNow - 60},
    );
  });

  test('脏 JSON → 空表，不抛异常', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    await kv.setString(AlertPollSeenStore.key, 'not json at all');
    expect(await AlertPollSeenStore(kv).read(now: kNow), isEmpty);
  });

  test('JSON 是数组而不是对象 → 空表', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    await kv.setString(AlertPollSeenStore.key, '["a","b"]');
    expect(await AlertPollSeenStore(kv).read(now: kNow), isEmpty);
  });

  test('值类型杂乱时只保留能解析成整数的条目', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    await kv.setString(
      AlertPollSeenStore.key,
      '{"num":$kNow,"str":"${kNow - 10}","bad":"abc","null":null,'
      '"bool":true,"empty":""}',
    );
    expect(
      await AlertPollSeenStore(kv).read(now: kNow),
      <String, int>{'num': kNow, 'str': kNow - 10},
    );
  });

  test('clear() 删除记录', () async {
    final MemoryKeyValueStore kv = MemoryKeyValueStore();
    final AlertPollSeenStore store = AlertPollSeenStore(kv);
    await store.write(<String, int>{'A1': kNow}, now: kNow);
    await store.clear();
    expect(await store.read(now: kNow), isEmpty);
  });

  test('key 名与 domain 契约一致（后台/前台读写同一处）', () {
    expect(AlertPollSeenStore.key, 'changeAlerts:seenAlertIds');
    expect(AlertPollSeenStore.key, kAlertPollSeenStoreKey);
  });
}
