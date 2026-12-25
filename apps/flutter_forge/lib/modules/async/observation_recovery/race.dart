enum RaceEvidence {
  arrival('仅接收顺序', '没有源端修订。两条消息属于同一连接。'),
  ordered('同域修订', '同一来源、同一周期，状态每次改变时修订递增，取样时记录。'),
  foreign('不同来源', '网关和设备各自编号，版本大小不能跨来源比较。'),
  restart('不同周期', '周期只是标识，不保证先后；重启后编号可以复用。'),
  conflict('同版异值', '同一版本给出相反状态，违反了版本契约。');

  const RaceEvidence(this.label, this.note);
  final String label;
  final String note;
}

enum RaceDecision {
  push('推送较新'),
  reply('回复较新'),
  unverified('待核实');

  const RaceDecision(this.label);
  final String label;
}

class Stamp {
  const Stamp(this.source, this.epoch, this.revision);
  final String source;
  final int epoch;
  final int revision;
  String get label => '$source · 周期 $epoch · r$revision';
}

typedef Sample = ({bool locked, Stamp? stamp});
typedef RaceReadings = ({Sample push, Sample reply});

/// Deliberately takes only the two client-visible samples. Their arrival
/// order, local experiment revision and the hidden history cannot break ties.
RaceDecision compareSamples(RaceReadings readings) {
  final a = readings.push.stamp;
  final b = readings.reply.stamp;
  if (a == null ||
      b == null ||
      a.source != b.source ||
      a.epoch != b.epoch ||
      a.revision == b.revision) {
    return RaceDecision.unverified;
  }
  return a.revision > b.revision ? RaceDecision.push : RaceDecision.reply;
}

enum RaceHistory {
  delayedReply('先查到锁定，随后解锁。推送先到，较早的查询回复迟到。', RaceDecision.push),
  delayedSample('先解锁并推送，随后重新锁定，查询才取样。下一条锁定推送尚未送达。', RaceDecision.reply);

  const RaceHistory(this.description, this.latest);
  final String description;
  final RaceDecision latest;

  RaceReadings observe(RaceEvidence evidence) {
    const low = Stamp('设备', 1, 41);
    const high = Stamp('设备', 1, 42);
    final (push, reply) = switch (evidence) {
      RaceEvidence.arrival => (null, null),
      RaceEvidence.ordered => this == delayedReply ? (high, low) : (low, high),
      RaceEvidence.foreign => (low, const Stamp('网关', 1, 42)),
      RaceEvidence.restart => (low, const Stamp('设备', 2, 42)),
      RaceEvidence.conflict => (low, low),
    };
    return (
      push: (locked: false, stamp: push),
      reply: (locked: true, stamp: reply),
    );
  }
}
