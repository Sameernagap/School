import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

const calendarIcons = <String, IconData>{
  'holiday': Icons.beach_access_rounded,
  'exam': Icons.assignment_rounded,
  'paper': Icons.description_rounded,
  'ptm': Icons.groups_rounded,
  'meeting': Icons.work_rounded,
  'event': Icons.celebration_rounded,
  'sports': Icons.sports_soccer_rounded,
  'trip': Icons.directions_bus_rounded,
  'activity': Icons.palette_rounded,
  'other': Icons.event_rounded,
  'notice': Icons.campaign_rounded,
  'fee': Icons.currency_rupee_rounded,
};

Color hexColor(dynamic value, [Color fallback = AppColors.indigo]) {
  final text = (value ?? '').toString().replaceFirst('#', '');
  if (text.length != 6) return fallback;
  final parsed = int.tryParse('FF$text', radix: 16);
  return parsed == null ? fallback : Color(parsed);
}

String _iso(DateTime d) => isoDate(d);

DateTime _parse(String value) {
  final p = value.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String _dayLabel(DateTime d) => '${_dayNames[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

String _short(String iso) {
  final d = _parse(iso);
  return '${d.day} ${_months[d.month - 1].substring(0, 3)}';
}

String whenLabel(Map item) {
  final parts = <String>[];
  if (item['date_end'] != item['date_start']) {
    parts.add('${_short(item['date_start'])} – ${_short(item['date_end'])}');
  }
  parts.add(item['all_day'] == true ? 'All day' : (item['time_label'] ?? '').toString());
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// School calendar: a colourful month with dots per day, the day's events below, and an add button
/// for class teachers (their own class) and the office (anything).
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key, this.embedded = false});

  /// true when shown as a tab of the home screen
  final bool embedded;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _month;
  late DateTime _selected;
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = true;
  final Set<String> _hidden = {};
  int? _studentId;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _selected = DateTime(now.year, now.month, now.day);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = Provider.of<AppState>(context);
    final id = state.showTeacher ? null : state.selectedStudent?['id'] as int?;
    if (id != _studentId) {
      _studentId = id;
      if (_data != null) _load();
    }
  }

  DateTime get _gridStart => _month.subtract(Duration(days: _month.weekday - 1));

  DateTime get _gridEnd {
    final last = DateTime(_month.year, _month.month + 1, 0);
    return last.add(Duration(days: 7 - last.weekday));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = context.read<AppState>().api;
      final data = await api.get('/calendar', query: {
        'from': _iso(_gridStart),
        'to': _iso(_gridEnd),
        if (_studentId != null) 'student_id': '$_studentId',
      });
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(data as Map);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<Map> get _items =>
      ((_data?['items'] as List?) ?? const []).cast<Map>().where((i) => !_hidden.contains(i['kind'])).toList();

  List<Map> _itemsOn(DateTime day) {
    final key = _iso(day);
    return _items
        .where((i) => (i['date_start'] as String).compareTo(key) <= 0 && (i['date_end'] as String).compareTo(key) >= 0)
        .toList();
  }

  void _move(int step) {
    setState(() => _month = DateTime(_month.year, _month.month + step, 1));
    _load();
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month, 1);
      _selected = DateTime(now.year, now.month, now.day);
    });
    _load();
  }

  Future<void> _openForm({Map? item}) async {
    final data = _data;
    if (data == null) return;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => EventFormScreen(options: data, day: _selected, item: item)),
    );
    if (changed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = _data?['can_create'] == true;
    final body = RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
        children: [
          _hero(),
          const SizedBox(height: 12),
          _chips(),
          const SizedBox(height: 10),
          if (_error != null)
            ErrorView(message: _error!, onRetry: _load)
          else ...[
            _grid(),
            const SizedBox(height: 16),
            _dayList(),
          ],
        ],
      ),
    );
    return PageScaffold(
      title: 'Calendar',
      body: body,
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.sun,
              foregroundColor: AppColors.ink,
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add event', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
    );
  }

  Widget _hero() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(colors: [Color(0xFFDB2777), Color(0xFF7C3AED), Color(0xFF4338CA)]),
        boxShadow: const [BoxShadow(color: Color(0x557C3AED), blurRadius: 18, offset: Offset(0, 8))],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('SCHOOL CALENDAR',
                    style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
                const SizedBox(height: 2),
                Text('${_months[_month.month - 1]} ${_month.year}',
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                  ),
              ],
            ),
          ),
          _heroButton(Icons.chevron_left_rounded, 'Previous month', () => _move(-1)),
          TextButton(
            onPressed: _goToday,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Today', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          _heroButton(Icons.chevron_right_rounded, 'Next month', () => _move(1)),
        ],
      ),
    );
  }

  Widget _heroButton(IconData icon, String tip, VoidCallback onTap) => IconButton(
        tooltip: tip,
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white, size: 28),
      );

  Widget _chips() {
    final types = ((_data?['types'] as List?) ?? const []).cast<Map>();
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final t in types)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _TypeChip(
                label: (t['label'] ?? '').toString(),
                color: hexColor(t['color']),
                off: _hidden.contains(t['kind']),
                onTap: () => setState(() {
                  final kind = t['kind'].toString();
                  _hidden.contains(kind) ? _hidden.remove(kind) : _hidden.add(kind);
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget _grid() {
    final today = DateTime.now();
    final todayKey = _iso(DateTime(today.year, today.month, today.day));
    final days = <DateTime>[];
    for (var d = _gridStart; !d.isAfter(_gridEnd); d = d.add(const Duration(days: 1))) {
      days.add(DateTime(d.year, d.month, d.day));
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Center(
                    child: Text(_weekdays[i],
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: i == 6 ? AppColors.rose : AppColors.muted)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.86,
            children: [
              for (final day in days) _dayCell(day, todayKey),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayCell(DateTime day, String todayKey) {
    final items = _itemsOn(day);
    final inMonth = day.month == _month.month;
    final isToday = _iso(day) == todayKey;
    final isSelected = _iso(day) == _iso(_selected);
    final holiday = items.any((i) => i['kind'] == 'holiday');
    final colors = items.map((i) => hexColor(i['color'])).toList();
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => _selected = day),
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: holiday ? const Color(0xFFFFE4E6) : (isSelected ? const Color(0xFFF3E8FF) : Colors.transparent),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isSelected ? AppColors.violet : Colors.transparent, width: 1.6),
        ),
        child: Opacity(
          opacity: inMonth ? 1 : 0.35,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: isToday
                    ? const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [Color(0xFFDB2777), Color(0xFF7C3AED)]))
                    : null,
                child: Text('${day.day}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: isToday ? Colors.white : (day.weekday == 7 ? AppColors.rose : AppColors.ink),
                    )),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final c in colors.take(3))
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 1.2),
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                  if (colors.length > 3)
                    const Text('+', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dayList() {
    final items = _itemsOn(_selected);
    final now = DateTime.now();
    final isToday = _iso(_selected) == _iso(DateTime(now.year, now.month, now.day));
    final todayKey = _iso(DateTime(now.year, now.month, now.day));
    final upcoming = _items
        .where((i) => (i['date_end'] as String).compareTo(todayKey) >= 0 && !items.contains(i))
        .take(6)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isToday)
          const Text('TODAY',
              style: TextStyle(color: AppColors.pink, fontWeight: FontWeight.w900, fontSize: 11.5, letterSpacing: 1)),
        Text(_dayLabel(_selected), style: headingStyle(size: 19)),
        const SizedBox(height: 10),
        if (items.isEmpty)
          AppCard(
            child: Row(
              children: const [
                Icon(Icons.wb_sunny_outlined, color: AppColors.muted),
                SizedBox(width: 10),
                Expanded(child: Text('Nothing on this day.', style: TextStyle(color: AppColors.muted))),
              ],
            ),
          ),
        for (final item in items) _EventCard(item: item, onEdit: () => _openForm(item: item)),
        if (upcoming.isNotEmpty) ...[
          const SectionTitle('Coming up'),
          for (final item in upcoming)
            _UpcomingRow(
              item: item,
              onTap: () {
                final start = _parse(item['date_start']);
                setState(() {
                  _selected = start.isBefore(DateTime(now.year, now.month, now.day))
                      ? DateTime(now.year, now.month, now.day)
                      : start;
                });
                if (_selected.month != _month.month || _selected.year != _month.year) {
                  _month = DateTime(_selected.year, _selected.month, 1);
                  _load();
                }
              },
            ),
        ],
      ],
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.label, required this.color, required this.off, required this.onTap});

  final String label;
  final Color color;
  final bool off;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: off ? Colors.white : color.withValues(alpha: 0.12),
      shape: StadiumBorder(side: BorderSide(color: color.withValues(alpha: off ? 0.2 : 0.45))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: off ? color.withValues(alpha: 0.35) : color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                    color: off ? AppColors.muted : color,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    decoration: off ? TextDecoration.lineThrough : null,
                  )),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventCard extends StatefulWidget {
  const _EventCard({required this.item, required this.onEdit});

  final Map item;
  final VoidCallback onEdit;

  @override
  State<_EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<_EventCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final color = hexColor(item['color']);
    final subtitle = (item['subtitle'] ?? '').toString();
    final location = (item['location'] ?? '').toString();
    final description = (item['description'] ?? '').toString();
    final editable = item['can_edit'] == true && item['res_model'] == 'school.calendar.event';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.07), Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(13)),
                child: Icon(calendarIcons[item['kind']] ?? Icons.event_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((item['title'] ?? '').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                          child: Text((item['label'] ?? '').toString(),
                              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                        Text(whenLabel(item), style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                      ],
                    ),
                    if (subtitle.isNotEmpty) _line(Icons.people_alt_rounded, subtitle),
                    if (location.isNotEmpty) _line(Icons.place_rounded, location),
                    if (_open && description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(description, style: const TextStyle(color: AppColors.ink, fontSize: 13.5)),
                      ),
                    if (_open && editable)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextButton.icon(
                          onPressed: widget.onEdit,
                          icon: const Icon(Icons.edit_rounded, size: 18),
                          label: const Text('Edit or delete'),
                        ),
                      ),
                  ],
                ),
              ),
              if (description.isNotEmpty || editable)
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Icon(icon, size: 14, color: AppColors.muted),
            const SizedBox(width: 4),
            Expanded(child: Text(text, style: const TextStyle(color: AppColors.muted, fontSize: 12.5))),
          ],
        ),
      );
}

class _UpcomingRow extends StatelessWidget {
  const _UpcomingRow({required this.item, required this.onTap});

  final Map item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = hexColor(item['color']);
    final start = _parse(item['date_start']);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('${start.day}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16, height: 1)),
                  Text(_months[start.month - 1].substring(0, 3).toUpperCase(),
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text((item['title'] ?? '').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink)),
                  Text('${item['label'] ?? ''} · ${whenLabel(item)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Add or change an event. Class teachers choose among their own class(es); the office can also
/// address the whole school or the staff.
class EventFormScreen extends StatefulWidget {
  const EventFormScreen({super.key, required this.options, required this.day, this.item});

  final Map options;
  final DateTime day;
  final Map? item;

  @override
  State<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends State<EventFormScreen> {
  final _title = TextEditingController();
  final _location = TextEditingController();
  final _details = TextEditingController();
  String _type = 'event';
  late DateTime _from;
  late DateTime _to;
  bool _allDay = true;
  TimeOfDay _start = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 10, minute: 0);
  String _audience = 'sections';
  final Set<int> _sections = {};
  bool _notify = true;
  bool _busy = false;

  bool get _editing => widget.item != null;

  List<Map> get _sectionOptions => ((widget.options['sections'] as List?) ?? const []).cast<Map>();

  List<Map> get _audiences => ((widget.options['audiences'] as List?) ?? const []).cast<Map>();

  List<Map> get _types =>
      ((widget.options['types'] as List?) ?? const []).cast<Map>().where((t) => t['addable'] == true).toList();

  static TimeOfDay _tod(dynamic value, TimeOfDay fallback) {
    if (value is! num) return fallback;
    final minutes = (value * 60).round();
    return TimeOfDay(hour: (minutes ~/ 60) % 24, minute: minutes % 60);
  }

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _from = widget.day;
    _to = widget.day;
    _audience = widget.options['can_create_school'] == true ? 'school' : 'sections';
    if (item != null) {
      _title.text = (item['title'] ?? '').toString();
      _location.text = (item['location'] ?? '').toString();
      _details.text = (item['description'] ?? '').toString();
      _type = (item['kind'] ?? 'event').toString();
      _from = _parse(item['date_start']);
      _to = _parse(item['date_end']);
      _allDay = item['all_day'] == true;
      _start = _tod(item['raw_start_time'], _start);
      _end = _tod(item['raw_end_time'], _end);
      _audience = (item['audience'] ?? _audience).toString();
      _sections.addAll(((item['section_ids'] as List?) ?? const []).cast<int>());
      _notify = false;
    } else if (_audience == 'sections') {
      _sections.addAll(_sectionOptions.map((s) => s['id'] as int));
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _details.dispose();
    super.dispose();
  }

  String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickDate(bool start) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _from : _to,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _from = picked;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = picked.isBefore(_from) ? _from : picked;
      }
    });
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      showMessage(context, 'Give the event a title.', error: true);
      return;
    }
    if (_audience == 'sections' && _sections.isEmpty) {
      showMessage(context, 'Choose at least one class.', error: true);
      return;
    }
    setState(() => _busy = true);
    final api = context.read<AppState>().api;
    final body = {
      'title': _title.text.trim(),
      'type': _type,
      'date_start': isoDate(_from),
      'date_end': isoDate(_to),
      'all_day': _allDay,
      if (!_allDay) 'start_time': _hhmm(_start),
      if (!_allDay) 'end_time': _hhmm(_end),
      'location': _location.text.trim(),
      'description': _details.text.trim(),
      'audience': _audience,
      'section_ids': _audience == 'sections' ? _sections.toList() : <int>[],
      if (!_editing) 'notify': _notify,
    };
    final ok = await runAction(context, () async {
      if (_editing) {
        await api.post('/calendar/events/${widget.item!['res_id']}', body);
      } else {
        await api.post('/calendar/events', body);
      }
    }, success: _editing ? 'Event saved' : 'Event added');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final sure = await confirmDialog(context, 'Delete event', 'Delete “${_title.text}” from the calendar?', ok: 'Delete');
    if (!sure || !mounted) return;
    final api = context.read<AppState>().api;
    final ok = await runAction(context, () async {
      await api.post('/calendar/events/${widget.item!['res_id']}/delete');
    }, success: 'Event deleted');
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: _editing ? 'Edit event' : 'New event',
      actions: [
        if (_editing)
          IconButton(
            tooltip: 'Delete',
            onPressed: _busy ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.rose),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Title', hintText: 'e.g. Annual Day, Drawing competition'),
          ),
          const SectionTitle('Type'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in _types)
                ChoiceChip(
                  avatar: Icon(calendarIcons[t['kind']] ?? Icons.event_rounded,
                      size: 18, color: _type == t['kind'] ? Colors.white : hexColor(t['color'])),
                  label: Text((t['label'] ?? '').toString()),
                  selected: _type == t['kind'],
                  selectedColor: hexColor(t['color']),
                  labelStyle: TextStyle(
                      color: _type == t['kind'] ? Colors.white : AppColors.ink, fontWeight: FontWeight.w700),
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _type = t['kind'].toString()),
                ),
            ],
          ),
          const SectionTitle('When'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.event_rounded),
                  title: const Text('From'),
                  trailing: Text(fmtDate(isoDate(_from)), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => _pickDate(true),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.event_available_rounded),
                  title: const Text('To'),
                  trailing: Text(fmtDate(isoDate(_to)), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => _pickDate(false),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.wb_sunny_rounded),
                  title: const Text('All day'),
                  value: _allDay,
                  onChanged: (v) => setState(() => _allDay = v),
                ),
                if (!_allDay) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.schedule_rounded),
                    title: const Text('Starts'),
                    trailing: Text(_start.format(context), style: const TextStyle(fontWeight: FontWeight.w700)),
                    onTap: () => _pickTime(true),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.schedule_outlined),
                    title: const Text('Ends'),
                    trailing: Text(_end.format(context), style: const TextStyle(fontWeight: FontWeight.w700)),
                    onTap: () => _pickTime(false),
                  ),
                ],
              ],
            ),
          ),
          const SectionTitle('For'),
          if (_audiences.length > 1)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in _audiences)
                  ChoiceChip(
                    label: Text((a['label'] ?? '').toString()),
                    selected: _audience == a['key'],
                    onSelected: (_) => setState(() => _audience = a['key'].toString()),
                  ),
              ],
            ),
          if (_audience == 'sections') ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in _sectionOptions)
                  FilterChip(
                    label: Text((s['name'] ?? '').toString()),
                    selected: _sections.contains(s['id']),
                    onSelected: (v) => setState(() => v ? _sections.add(s['id'] as int) : _sections.remove(s['id'])),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _location,
            decoration: const InputDecoration(labelText: 'Where (optional)', prefixIcon: Icon(Icons.place_outlined)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _details,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Details (optional)', hintText: 'What to bring, timings...'),
          ),
          if (!_editing) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tell them in the app'),
              subtitle: const Text('Parents and teachers get a notification'),
              value: _notify,
              onChanged: (v) => setState(() => _notify = v),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: AppColors.violet),
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.check_rounded),
            label: Text(_busy ? 'Saving…' : (_editing ? 'Save' : 'Add to calendar')),
          ),
        ],
      ),
    );
  }
}
