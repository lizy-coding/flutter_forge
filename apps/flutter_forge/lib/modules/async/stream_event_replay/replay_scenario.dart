enum ReplayScenario {
  search(
    title: '搜索乱序',
    description: '先搜索 A，再搜索 B。B 先返回，A 最后返回。观察两个结果分别会写入哪一侧。',
    generationLabel: '请求修订号',
    events: [
      ReplayEvent(source: '用户', generation: 1, label: '发起搜索 A'),
      ReplayEvent(source: '用户', generation: 2, label: '发起搜索 B'),
      ReplayEvent(
        source: '模拟服务',
        generation: 2,
        label: 'B 返回',
        result: '搜索结果 B',
      ),
      ReplayEvent(
        source: '模拟服务',
        generation: 1,
        label: 'A 迟到',
        result: '搜索结果 A',
      ),
    ],
  ),
  reconnect(
    title: '断线重连',
    description: '设备断线后重新连接。新连接先上报状态，旧连接随后送达已在传输中的事件。',
    generationLabel: '连接代次',
    events: [
      ReplayEvent(source: '连接管理器', generation: 1, label: '建立连接 1'),
      ReplayEvent(source: '连接管理器', generation: 2, label: '断线后建立连接 2'),
      ReplayEvent(
        source: '模拟设备',
        generation: 2,
        label: '新连接上报',
        result: '新连接状态：运行中',
      ),
      ReplayEvent(
        source: '模拟设备',
        generation: 1,
        label: '旧连接迟到',
        result: '旧连接状态：空闲',
      ),
    ],
  );

  const ReplayScenario({
    required this.title,
    required this.description,
    required this.generationLabel,
    required this.events,
  });

  final String title;
  final String description;
  final String generationLabel;
  final List<ReplayEvent> events;
}

class ReplayEvent {
  const ReplayEvent({
    required this.source,
    required this.generation,
    required this.label,
    this.result,
  });

  final String source;
  final int generation;
  final String label;
  final String? result;
}
