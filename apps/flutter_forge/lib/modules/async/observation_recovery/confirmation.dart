/// Task identity survives transport changes. Each query object belongs to the
/// local request that issued it, even when reconnect resets the wire counter.
typedef TaskKey = ({String id, int attempt});

enum Confirmation {
  idle('未提交'),
  unknown('未知'),
  running('运行中'),
  completed('已确认完成');

  const Confirmation(this.label);
  final String label;
}

class StatusQuery {
  const StatusQuery._(this.connection, this.sequence);
  final int connection;
  final int sequence;
}

class TaskConfirmation {
  TaskConfirmation(this.task);
  final TaskKey task;
  int _connection = 1;
  int _sequence = 0;
  bool _connected = true;
  StatusQuery? _pending;
  int _submissions = 0;
  int get submissions => _submissions;
  Confirmation _status = Confirmation.idle;
  Confirmation get status => _status;

  bool submitOnce() {
    if (!_connected || _submissions != 0) return false;
    _submissions++;
    _status = Confirmation.unknown;
    return true;
  }

  void disconnect() {
    _connected = false;
    _pending = null;
    if (_status == Confirmation.running) _status = Confirmation.unknown;
  }

  void reconnect() {
    if (_connected) return;
    _connection++;
    _sequence = 0;
    _connected = true;
  }

  StatusQuery query() {
    if (!_connected ||
        _status == Confirmation.idle ||
        _status == Confirmation.completed) {
      throw StateError('当前没有可核对的任务');
    }
    return _pending = StatusQuery._(_connection, ++_sequence);
  }

  bool receive(
    StatusQuery request,
    TaskKey reported, {
    required bool? finished,
  }) {
    if (!_connected || !identical(_pending, request) || reported != task) {
      return false;
    }
    _pending = null;
    _status = switch (finished) {
      null => Confirmation.unknown,
      false => Confirmation.running,
      true => Confirmation.completed,
    };
    return true;
  }
}

/// Local replay only. The sole write is the user's first step.
class ConfirmationReplay {
  static const task = (id: 'T7', attempt: 2);
  final client = TaskConfirmation(task);
  late StatusQuery _old, _first, _second, _finalRead;
  int _step = 0;
  int get step => _step;
  static const total = 8;
  String message = '准备提交任务 T7 的第 2 次尝试。仅模拟本地消息。';

  void next() {
    if (_step == total) return;
    switch (++_step) {
      case 1:
        client.submitOnce();
        _old = client.query();
        message = '已发出一次，回执未到。发起只读查询。';
      case 2:
        client.disconnect();
        message = '观察中断。没收到回执，无法确定任务是否完成。';
      case 3:
        client.reconnect();
        _first = client.query();
        _reply('断线前的查询迟到', _old, task, true);
      case 4:
        _second = client.query();
        _reply('已发出查询 2，查询 1 才返回', _first, task, true);
      case 5:
        _reply('任务名相同，但属于第 1 次尝试', _second, (id: 'T7', attempt: 1), true);
      case 6:
        _reply('本次查询未找到完成凭据', _second, task, null);
      case 7:
        _finalRead = client.query();
        _reply('重新查询，收到本次任务完成凭据', _finalRead, task, true);
      case 8:
        _reply('重复的完成消息', _finalRead, task, true);
    }
  }

  void _reply(
    String label,
    StatusQuery request,
    TaskKey reported,
    bool? finished,
  ) {
    final accepted = client.receive(request, reported, finished: finished);
    message =
        '$label\n连接 ${request.connection} · 查询 ${request.sequence} · ${reported.id} #${reported.attempt} · ${accepted ? "采纳" : "忽略"}';
  }
}
