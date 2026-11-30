import 'package:PiliPlus/models_new/pgc/pgc_timeline/episode.dart';

class TimelineResult {
  String? date;
  int? dateTs;
  int? dayOfWeek;
  List<Episode>? episodes;
  int? isToday;

  TimelineResult({
    this.date,
    this.dateTs,
    this.dayOfWeek,
    this.episodes,
    this.isToday,
  });

  factory TimelineResult.fromJson(Map<String, dynamic> json) => TimelineResult(
    date: json['date'] as String?,
    dateTs: json['date_ts'] as int?,
    dayOfWeek: json['day_of_week'] as int?,
    episodes: (json['episodes'] as List<dynamic>?)
        ?.map((e) => Episode.fromJson(e as Map<String, dynamic>))
        .toList(),
    isToday: json['is_today'] as int?,
  );

  void addAll(TimelineResult other) {
    if (dateTs == other.dateTs) {
      if (other.episodes case final list?) {
        (episodes ??= <Episode>[]).addAll(list);
      }
    }
  }

  static final _timeRegExp = RegExp(r'^(\d{1,2}):(\d{2})$');

  /// 修仙模式：将当日 00:00-05:59 的剧集归入前一天深夜时段（24:xx-29:xx）
  static List<TimelineResult> applyNightMode(List<TimelineResult> days) {
    if (days.isEmpty) return days;
    final cloned = days
        .map(
          (d) => TimelineResult(
            date: d.date,
            dateTs: d.dateTs,
            dayOfWeek: d.dayOfWeek,
            isToday: d.isToday,
            episodes: d.episodes == null ? null : List<Episode>.of(d.episodes!),
          ),
        )
        .toList();

    for (var i = 1; i < cloned.length; i++) {
      final currentList = cloned[i].episodes;
      if (currentList == null || currentList.isEmpty) continue;
      final remaining = <Episode>[];
      final lateNight = <Episode>[];
      for (final ep in currentList) {
        final timeStr = ep.pubTime?.trim();
        final match = timeStr != null ? _timeRegExp.firstMatch(timeStr) : null;
        if (match != null) {
          final hour = int.tryParse(match.group(1)!);
          final minute = match.group(2)!;
          if (hour != null && hour >= 0 && hour < 6) {
            lateNight.add(ep.copyWith(pubTime: '${hour + 24}:$minute'));
            continue;
          }
        }
        remaining.add(ep);
      }
      if (lateNight.isNotEmpty) {
        cloned[i].episodes = remaining;
        (cloned[i - 1].episodes ??= <Episode>[]).addAll(lateNight);
      }
    }
    return cloned;
  }
}
