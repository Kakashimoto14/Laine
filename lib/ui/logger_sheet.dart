import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/catalog.dart';
import '../engine/copy.dart' show Tone;
import '../engine/dates.dart';
import '../engine/models.dart' show SymptomDetail, severityLabels, timesOfDay;
import '../engine/symptoms.dart' show ConditionDiary, diariesFor;
import '../engine/rules.dart' show moodWeightLabels;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'check_in_sheet.dart';
import 'glyphs.dart';
import 'widgets.dart';

/// Opens the full-height logger for [day] (never a future day), optionally scrolled to one category.
Future<void> showLogger(BuildContext context, {required int day, LogCategory? focus}) =>
    showLaineRawSheet<void>(context, full: true, builder: (_) => LoggerSheet(day: day, focus: focus));

Tone toneOf(CatTone t) => switch (t) {
      CatTone.rose => Tone.rose,
      CatTone.mauve => Tone.mauve,
      CatTone.peach => Tone.peach,
      CatTone.sage => Tone.sage,
    };

class LoggerSheet extends ConsumerStatefulWidget {
  const LoggerSheet({super.key, required this.day, this.focus});
  final int day;
  final LogCategory? focus;

  @override
  ConsumerState<LoggerSheet> createState() => _LoggerSheetState();
}

class _LoggerSheetState extends ConsumerState<LoggerSheet> {
  late int _day = widget.day;
  late LogCategory? _cat = widget.focus;
  final Map<LogCategory?, GlobalKey> _catKeys = {};

  void _selectCat(LogCategory? id) {
    setState(() => _cat = id);
    _revealCat();
  }

  /// Keeps the chosen category fully visible instead of half under the fade.
  void _revealCat() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _catKeys[_cat]?.currentContext;
        if (!mounted || ctx == null) return;
        Scrollable.ensureVisible(ctx, alignment: 0.4, duration: context.motion());
      });
  late LogDraft _draft;
  bool _dirty = false;
  String? _bbtError;
  double? _bbtFahrenheit;
  String _query = '';
  bool _showAll = false;
  bool _saving = false;
  final _search = TextEditingController();
  final _bbt = TextEditingController();
  final _note = TextEditingController();
  final _tag = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    if (_cat != null) _revealCat();
  }

  @override
  void dispose() {
    _search.dispose();
    _bbt.dispose();
    _note.dispose();
    _tag.dispose();
    super.dispose();
  }

  void _load() {
    final snap = ref.read(sessionProvider).snapshot;
    final log = snap?.logs[_day];
    final intim = snap?.intimacyOn(_day).lastOrNull;
    _draft = draftFrom(log, intim);
    _dirty = false;
    _bbtError = null;
    _bbtFahrenheit = null;
    _bbt.text = _draft.extras.bbt?.toStringAsFixed(2) ?? '';
    _note.text = _draft.extras.note ?? '';
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty || _saving) return true;
    final res = await showLaineSheet<bool>(
      context,
      title: 'Unsaved changes',
      scroll: false,
      builder: (ctx) => StickyActions(
        body: Text(
          'You have unsaved entries for this day. Discard them or keep editing?',
          style: TextStyle(fontSize: 15, height: 1.45, color: ctx.laine.ink),
        ),
        actions: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PillButton(
            key: const ValueKey('logger-keep-editing'),
            label: 'Keep editing',
            big: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          const SizedBox(height: 8),
          PillButton(
            key: const ValueKey('logger-discard'),
            label: 'Discard changes',
            kind: PillKind.line,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ]),
      ),
    );
    return res == true;
  }

  Future<void> _tryClose() async {
    if (await _confirmDiscard() && mounted) {
      _dirty = false;
      Navigator.of(context).pop();
    }
  }

  Future<void> _setDay(int d) async {
    final today = ref.read(todayProvider);
    if (d > today) return;
    if (!await _confirmDiscard() || !mounted) return;
    setState(() {
      _day = d;
      _load();
    });
  }

  void _toggle(LogTile t) {
    HapticFeedback.selectionClick();
    setState(() {
      _draft = _draft.toggle(t);
      _dirty = true;
    });
  }

  Future<void> _addTag() async {
    final name = _tag.text.trim();
    if (name.isEmpty) return;
    _tag.clear();
    await ref.read(sessionProvider.notifier).addTag(name);
    final clean = name.replaceAll(RegExp(r'\s+'), ' ');
    if (mounted) {
      setState(() {
        _draft = _draft.toggle(LogTile('sym:tag:$clean', clean, 'tag'));
        _dirty = true;
      });
    }
  }

  void _manageTags(List<String> tags) {
    showLaineSheet<void>(
      context,
      title: 'My tags',
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final c = ctx.laine;
        final live = ref.watch(sessionProvider.select((s) => s.snapshot?.customTags ?? const <String>[]));
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Removing a tag also removes it from past days.', style: TextStyle(fontSize: 14, color: c.mute)),
          const SizedBox(height: 12),
          for (final t in live)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.sell_outlined, color: c.ink),
              title: Text(t, style: TextStyle(color: c.ink)),
              trailing: IconButton(
                key: ValueKey('tag-delete-$t'),
                tooltip: 'Remove $t',
                icon: Icon(Icons.delete_outline, color: c.mute),
                onPressed: () {
                  setState(() {
                    _draft = LogDraft({..._draft.picked}..remove('sym:tag:$t'), _draft.extras);
                    _dirty = true;
                  });
                  ref.read(sessionProvider.notifier).deleteTag(t);
                },
              ),
            ),
        ]);
      }),
    );
  }

  void _extras(LogExtras e) => setState(() {
        _draft = _draft.withExtras(e);
        _dirty = true;
      });

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    HapticFeedback.mediumImpact();
    final snap = ref.read(sessionProvider).snapshot;
    final entry = entryFrom(_draft, _day, allowIntimacy: snap?.showIntimacy ?? true);
    final nav = Navigator.of(context);
    final shellContext = nav.context;
    await ref.read(sessionProvider.notifier).saveDay(entry);
    if (!mounted) return;
    _dirty = false;
    nav.pop();
    // The Laine Check-In, right after saving (only when something meaningful was logged).
    final m = ref.read(todayModelProvider);
    final check = m == null ? null : checkInFor(m, _day);
    if (check != null && shellContext.mounted) await showCheckInSheet(shellContext, check);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final today = ref.watch(todayProvider);
    final showSex = ref.watch(sessionProvider.select((s) => s.snapshot?.showIntimacy ?? true));
    final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
    final q = _query.trim().toLowerCase();
    List<LogTile> match(List<LogTile> list) => q.isEmpty ? list : list.where((t) => t.label.toLowerCase().contains(q)).toList();
    final cats = logCategories.where((x) => x.id != LogCategory.sex || showSex).toList();
    final customTagTiles = [
      for (final name in snap?.customTags ?? const <String>[]) LogTile('sym:tag:$name', name, 'tag'),
    ];
    final lists = <LogCategory, List<LogTile>>{
      LogCategory.flow: flowTiles,
      LogCategory.sex: sexTiles,
      LogCategory.mood: moodTiles,
      LogCategory.dis: dischargeTiles,
      LogCategory.body: bodyTiles,
    };
    final shown = cats.where((x) => _cat == null || x.id == _cat).where((x) {
      if (q.isEmpty) return true;
      if (x.id == LogCategory.sym) {
        return match(pinnedSymptomTiles).isNotEmpty || match(allSymptomTiles).isNotEmpty || match(customTagTiles).isNotEmpty;
      }
      return match(lists[x.id]!).isNotEmpty;
    }).toList();
    final title = _day == today
        ? 'Today'
        : _day == today - 1
            ? 'Yesterday'
            : '${weekdayShort(_day)}, ${fmtDay(_day)}';

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _tryClose();
      },
      child: Column(children: [
        // ---- Sticky solid header ----
        Container(
          color: c.bg,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(children: [
            Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(color: c.inputBorder.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(999))),
            const SizedBox(height: 4),
            Row(children: [
              _HeaderChevron(icon: Icons.chevron_left, label: 'Previous day', onTap: () => _setDay(_day - 1)),
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(title,
                      key: const ValueKey('logger-date'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c.ink)),
                ),
              ),
              _HeaderChevron(
                icon: Icons.chevron_right,
                label: 'Next day',
                enabled: _day < today,
                onTap: () => _setDay(_day + 1),
              ),
              const SizedBox(width: 4),
              SheetCloseButton(onPressed: _tryClose),
            ]),
            const SizedBox(height: 6),
            _SearchField(
              controller: _search,
              hint: 'Search $symptomCount symptoms...',
              hasText: _query.isNotEmpty,
              onClear: () {
                _search.clear();
                setState(() => _query = '');
              },
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            // The right edge fades so a cut-off category reads as "scroll for more".
            ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                stops: [0, 0.88, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: SingleChildScrollView(
                key: const ValueKey('logger-categories'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 48),
                child: Row(children: [
                  for (final (id, name) in <(LogCategory?, String)>[(null, 'All'), ...cats.map((x) => (x.id, x.name))]) ...[
                    LaineChip(key: _catKeys.putIfAbsent(id, GlobalKey.new), label: name, on: _cat == id, onTap: () => _selectCat(id)),
                    const SizedBox(width: 8),
                  ],
                ]),
              ),
            ),
          ]),
        ),
        Divider(height: 1, thickness: 1, color: c.line),
        // ---- Scrolling body ----
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (_cat == null && q.isEmpty) ...[
                const SizedBox(height: 16),
                Text.rich(
                  TextSpan(text: 'Quick tap ', children: [
                    TextSpan(text: '· your frequent', style: TextStyle(fontWeight: FontWeight.w500, color: c.mute)),
                  ]),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
                ),
                const SizedBox(height: 10),
                _TileGrid(tiles: frequentTiles(snap?.logs.values ?? const []), picked: _draft.picked, onToggle: _toggle),
              ],
              for (final cat in shown) ...[
                const SizedBox(height: 20),
                Text(cat.title,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.inkFor(toneOf(cat.tone)))),
                const SizedBox(height: 10),
                ..._section(cat.id, match, q.isNotEmpty),
              ],
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: Text('No symptoms match "$_query".', style: TextStyle(fontSize: 15, color: c.mute)),
                ),
            ],
          ),
        ),
        // ---- Sticky solid footer ----
        Container(
          decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewPaddingOf(context).bottom),
          child: Row(children: [
            // Takes only the width it needs, up to 40%, so Save always reaches the edge.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.4),
              child: Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: c.roseTint, borderRadius: BorderRadius.circular(999)),
                  child: Text('${_draft.count} selected',
                      key: const ValueKey('logger-count'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.roseInk)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PillButton(
                key: const ValueKey('logger-save'),
                label: _saving ? 'Saving…' : 'Save log',
                onPressed: _saving ? null : _save,
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  /// Long-press on a symptom tile: picks it if needed, then opens its details straight away
  /// (one gesture instead of tap, scroll up, tap the chip).
  void _detailFor(LogTile t) {
    if (!t.id.startsWith('sym:')) return;
    if (!_draft.picked.contains(t.id)) _toggle(t);
    _editDetail(t.id.substring(4));
  }

  /// Opens the details sheet for one picked symptom: severity, time of day and a note.
  Future<void> _editDetail(String code) async {
    final e = _draft.extras;
    final result = await showSymptomDetail(context, code, e.details[code] ?? const SymptomDetail());
    if (!mounted || result == null) return;
    if (result.$2) {
      _toggle(tileById['sym:$code'] ?? LogTile('sym:$code', code, 'tag'));
      return;
    }
    final next = {...e.details};
    if (result.$1.isEmpty) {
      next.remove(code);
    } else {
      next[code] = result.$1;
    }
    _extras(e.copyWith(details: next));
  }

  List<Widget> _section(LogCategory id, List<LogTile> Function(List<LogTile>) match, bool searching) {
    final c = context.laine;
    final e = _draft.extras;
    Widget grid(List<LogTile> tiles, Tone tone) =>
        _TileGrid(tiles: match(tiles), picked: _draft.picked, onToggle: _toggle, onDetail: _detailFor, tone: tone);
    Widget label(String text, [String? sub]) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text.rich(
            TextSpan(text: text, children: [
              if (sub != null) TextSpan(text: ' $sub', style: TextStyle(fontWeight: FontWeight.w400, color: c.mute)),
            ]),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
          ),
        );
    Widget chips(List<String> options, bool Function(String) isOn, void Function(String) tap, Tone tone, [String keyPrefix = '']) =>
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in options)
            LaineChip(key: ValueKey('$keyPrefix$o'), label: o, on: isOn(o), tone: tone, onTap: () => tap(o)),
        ]);
    List<String> toggled(List<String> list, String v) => list.contains(v) ? (list.toList()..remove(v)) : [...list, v];

    switch (id) {
      case LogCategory.flow:
        return [grid(flowTiles, Tone.rose)];
      case LogCategory.sex:
        return [
          grid(sexTiles, Tone.mauve),
          if (_draft.hasSex && !searching)
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: c.mauveTint, borderRadius: BorderRadius.circular(LaineRadius.panel)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                label('Contraception used'),
                chips(contraceptionMethods, e.methods.contains, (m) => _extras(e.copyWith(methods: toggled(e.methods, m))), Tone.mauve,
                    'method-'),
                const SizedBox(height: 12),
                label('Also felt'),
                chips(moreFeelings, e.feelings.contains, (m) => _extras(e.copyWith(feelings: toggled(e.feelings, m))), Tone.mauve),
                const SizedBox(height: 12),
                label('Satisfaction', '(optional)'),
                chips(satisfactionLevels, (m) => e.satisfaction == m,
                    (m) => _extras(e.copyWith(satisfaction: e.satisfaction == m ? null : m)), Tone.mauve),
                const SizedBox(height: 10),
                Text('Only you can see this. It stays locked on this phone.',
                    style: TextStyle(fontSize: 13, color: c.mute)),
              ]),
            ),
        ];
      case LogCategory.mood:
        return [
          grid(moodTiles, Tone.peach),
          if (!searching) ...[
            const SizedBox(height: 14),
            label('How heavy did your mood feel?', 'Helps spot mood shifts before your period'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < moodWeightLabels.length; i++)
                LaineChip(
                  key: ValueKey('mood-weight-$i'),
                  label: moodWeightLabels[i],
                  tone: Tone.peach,
                  on: e.moodWeight == i,
                  onTap: () => _extras(e.copyWith(moodWeight: e.moodWeight == i ? null : i)),
                ),
            ]),
          ],
        ];
      case LogCategory.sym:
        final tags = ref.watch(sessionProvider.select((s) => s.snapshot?.customTags ?? const <String>[]));
        final tagTiles = [for (final t in tags) LogTile('sym:tag:$t', t, 'tag')];
        final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
        final diaries = snap == null ? const <ConditionDiary>[] : diariesFor(snap.conditions, snap.mode);
        final picked = [for (final p in _draft.picked) if (p.startsWith('sym:')) p.substring(4)];
        return [
          // Details are optional: tap a picked symptom to add how bad, when, and a note.
          if (picked.isNotEmpty && !searching) ...[
            label('Add details', 'optional · tap one here, or long-press any symptom'),
            Wrap(key: const ValueKey('logger-details'), spacing: 8, runSpacing: 8, children: [
              for (final code in picked)
                LaineChip(
                  key: ValueKey('logger-detail-$code'),
                  label: [
                    code.startsWith('tag:') ? code.substring(4) : symptomLabel(code),
                    if (e.details[code]?.severity case final s?) severityLabels[s - 1],
                  ].join(' · '),
                  on: !(e.details[code]?.isEmpty ?? true),
                  tone: Tone.sage,
                  onTap: () => _editDetail(code),
                ),
            ]),
            const SizedBox(height: 16),
          ],
          for (final d in diaries)
            if (!searching) ...[
              label(d.title, 'for your condition'),
              grid([
                for (final name in d.symptoms)
                  ...allSymptomTiles.where((t) => t.id == 'sym:$name').take(1),
              ], Tone.mauve),
              const SizedBox(height: 16),
            ],
          grid(pinnedSymptomTiles, Tone.sage),
          if (!searching || match(tagTiles).isNotEmpty) ...[
            const SizedBox(height: 16),
            label('My tags', 'your own things to track'),
            if (tagTiles.isNotEmpty) grid(tagTiles, Tone.sage),
            if (!searching)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(
                    child: _InputBox(
                      child: TextField(
                        enableIMEPersonalizedLearning: false,
                        key: const ValueKey('logger-tag-input'),
                        controller: _tag,
                        maxLength: 30,
                        textCapitalization: TextCapitalization.sentences,
                        cursorOpacityAnimates: false,
                        style: TextStyle(fontSize: 16, color: c.ink),
                        decoration: bareInput(hintText: 'New tag, e.g. Coffee or Long run', hintColor: c.mute)
                            .copyWith(counterText: ''),
                        onSubmitted: (_) => _addTag(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const ValueKey('logger-tag-add'),
                    tooltip: 'Add tag',
                    onPressed: _addTag,
                    icon: Icon(Icons.add_circle_outline, color: c.roseSolid),
                  ),
                ]),
              ),
            if (tags.isNotEmpty && !searching)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: TextButton(
                  key: const ValueKey('logger-tag-manage'),
                  onPressed: () => _manageTags(tags),
                  child: Text('Manage tags', style: TextStyle(color: c.roseSolid, fontWeight: FontWeight.w600)),
                ),
              ),
          ],
          if (_showAll || searching) ...[const SizedBox(height: 8), grid(allSymptomTiles, Tone.sage)],
          if (!searching)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                width: double.infinity,
                child: PillButton(
                  key: const ValueKey('logger-show-all'),
                  label: _showAll ? 'Show fewer' : 'Show all $symptomCount',
                  kind: PillKind.line,
                  onPressed: () => setState(() => _showAll = !_showAll),
                ),
              ),
            ),
        ];
      case LogCategory.dis:
        return [grid(dischargeTiles, Tone.sage)];
      case LogCategory.body:
        return [
          grid(bodyTiles, Tone.sage),
          if (!searching) ...[
            const SizedBox(height: 16),
            label('Waking temperature (°C)'),
            _InputBox(
              child: TextField(
                enableIMEPersonalizedLearning: false,
                key: const ValueKey('logger-bbt'),
                controller: _bbt,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                cursorOpacityAnimates: false,
                style: TextStyle(fontSize: 16, color: c.ink),
                decoration: bareInput(hintText: 'e.g. 36.45', hintColor: c.mute),
                onChanged: (v) {
                  final trimmed = v.trim();
                  if (trimmed.isEmpty) {
                    setState(() {
                      _bbtError = null;
                      _bbtFahrenheit = null;
                    });
                    _extras(e.copyWith(bbt: null));
                    return;
                  }
                  final t = double.tryParse(trimmed.replaceAll(',', '.'));
                  if (t != null && t >= 34 && t <= 42) {
                    setState(() {
                      _bbtError = null;
                      _bbtFahrenheit = null;
                    });
                    _extras(e.copyWith(bbt: t));
                  } else if (t != null && t >= 93 && t <= 108) {
                    final celsius = (t - 32) * 5 / 9;
                    setState(() {
                      _bbtFahrenheit = celsius;
                      _bbtError = 'That looks like °F (${celsius.toStringAsFixed(2)} °C).';
                    });
                    _extras(e.copyWith(bbt: null));
                  } else {
                    setState(() {
                      _bbtFahrenheit = null;
                      _bbtError = 'Enter a temperature between 34.0 and 42.0 °C.';
                    });
                    _extras(e.copyWith(bbt: null));
                  }
                },
              ),
            ),
            if (_bbtError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  liveRegion: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_bbtError!, key: const ValueKey('logger-bbt-error'), style: TextStyle(fontSize: 14, color: c.roseInk)),
                    if (_bbtFahrenheit != null) ...[
                      const SizedBox(height: 6),
                      LaineChip(
                        key: const ValueKey('logger-bbt-convert'),
                        label: 'Use ${_bbtFahrenheit!.toStringAsFixed(2)} °C',
                        on: false,
                        tone: Tone.sage,
                        onTap: () {
                          final val = double.parse(_bbtFahrenheit!.toStringAsFixed(2));
                          _bbt.text = val.toStringAsFixed(2);
                          setState(() {
                            _bbtError = null;
                            _bbtFahrenheit = null;
                          });
                          _extras(e.copyWith(bbt: val));
                        },
                      ),
                    ],
                  ]),
                ),
              ),
            const SizedBox(height: 16),
            label('Sleep'),
            chips(sleepOptions, (o) => e.sleep == o, (o) => _extras(e.copyWith(sleep: e.sleep == o ? null : o)), Tone.sage),
            const SizedBox(height: 16),
            Container(
              key: const ValueKey('pain-card'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(20),
                // Neutral hairline at 0; Rosewood only once pain is logged.
                border: e.pain > 0 ? Border.all(color: c.roseSolid, width: 1.5) : null,
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(text: 'Pain: ${e.pain}', children: [
                    TextSpan(text: ' / 10', style: TextStyle(fontWeight: FontWeight.w400, color: c.mute)),
                  ]),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: c.roseSolid,
                    inactiveTrackColor: c.track,
                    thumbColor: c.roseSolid,
                    overlayColor: c.roseTint,
                    trackHeight: 6,
                  ),
                  child: Slider(
                    key: const ValueKey('logger-pain'),
                    value: e.pain.toDouble(),
                    min: 0,
                    max: 10,
                    divisions: 10,
                    label: '${e.pain}',
                    semanticFormatterCallback: (v) => 'Pain ${v.round()} of 10',
                    onChanged: (v) => _extras(e.copyWith(pain: v.round())),
                  ),
                ),
                if (e.pain >= 5)
                  LaineSwitchRow(
                    label: 'It kept me from school or work',
                    value: e.missedActivity,
                    onChanged: (v) => _extras(e.copyWith(missedActivity: v)),
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            label('Note'),
            _InputBox(
              child: TextField(
                enableIMEPersonalizedLearning: false,
                key: const ValueKey('logger-note'),
                controller: _note,
                minLines: 2,
                maxLines: 4,
                cursorOpacityAnimates: false,
                style: TextStyle(fontSize: 16, color: c.ink),
                decoration: bareInput(hintText: 'Anything else about today', hintColor: c.mute),
                onChanged: (v) => _extras(e.copyWith(note: v)),
              ),
            ),
          ],
        ];
    }
  }
}

class _HeaderChevron extends StatelessWidget {
  const _HeaderChevron({required this.icon, required this.label, required this.onTap, this.enabled = true});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: LaineFocusable(
        enabled: enabled,
        onActivate: enabled ? onTap : null,
        child: PressScale(
          enabled: enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled
                ? () {
                    tapFeedback();
                    onTap();
                  }
                : null,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, size: 24, color: enabled ? c.ink : c.mute.withValues(alpha: 0.4)),
            ),
          ),
        ),
      ),
    );
  }
}

class _InputBox extends StatelessWidget {
  const _InputBox({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(LaineRadius.control), border: Border.all(color: c.inputBorder)),
      child: child,
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.hasText = false,
    this.onClear,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool hasText;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.fromLTRB(16, 4, hasText ? 4 : 16, 4),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(LaineRadius.control), border: Border.all(color: c.inputBorder)),
      child: Row(children: [
        Icon(Icons.search, size: 18, color: c.mute),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            enableIMEPersonalizedLearning: false,
            key: const ValueKey('logger-search'),
            controller: controller,
            onChanged: onChanged,
            cursorOpacityAnimates: false,
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 16, color: c.ink),
            decoration: bareInput(hintText: hint, hintColor: c.mute),
          ),
        ),
        if (hasText && onClear != null)
          RoundIconButton(
            key: const ValueKey('logger-search-clear'),
            icon: Icons.close,
            label: 'Clear search',
            color: c.mute,
            onPressed: onClear,
          ),
      ]),
    );
  }
}

/// Responsive grid of soft-cornered, color-coded tiles (4 cols normally; 3/2 cols at large text scale).
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles, required this.picked, required this.onToggle, this.onDetail, this.tone});
  final List<LogTile> tiles;
  final Set<String> picked;
  final ValueChanged<LogTile> onToggle;
  final ValueChanged<LogTile>? onDetail;
  final Tone? tone;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final cols = scale >= 1.75 ? 2 : (scale >= 1.35 ? 3 : 4);
        final w = box.maxWidth / cols;
        return Wrap(runSpacing: 8, children: [
          for (final t in tiles)
            SizedBox(
              width: w,
              child: _Tile(
                tile: t,
                tone: tone ?? toneOf(toneOfTile(t.id)),
                on: picked.contains(t.id),
                onTap: () => onToggle(t),
                onLongPress: onDetail == null || !t.id.startsWith('sym:') ? null : () => onDetail!(t),
              ),
            ),
        ]);
      });
}

class _Tile extends StatefulWidget {
  const _Tile({required this.tile, required this.tone, required this.on, required this.onTap, this.onLongPress});
  final LogTile tile;
  final Tone tone;
  final bool on;
  final VoidCallback onTap;

  /// Symptom tiles: open severity, time and note directly.
  final VoidCallback? onLongPress;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final t = widget.tone;
    final fill = switch (t) {
      Tone.rose => c.roseSolid,
      Tone.sage => c.sageSolid,
      // Warm, luminous Honey Apricot for active mood tiles (AA with Espresso Plum icons).
      Tone.peach => c.isDusk ? honeyApricotDusk : honeyApricotDawn,
      Tone.mauve => c.mauveInk,
    };
    final onColor = switch (t) {
      Tone.rose => c.onRose,
      Tone.sage => c.onSage,
      Tone.peach => espressoPlum,
      _ => c.bg,
    };
    return Semantics(
      button: true,
      toggled: widget.on,
      label: widget.tile.hint == null ? widget.tile.label : '${widget.tile.label}. ${widget.tile.hint}',
      onLongPressHint: widget.onLongPress == null ? null : 'add details',
      excludeSemantics: true,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(16),
        onActivate: widget.onTap,
        child: GestureDetector(
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  setState(() => _down = false);
                  tapFeedback();
                  widget.onLongPress!();
                },
          key: ValueKey('tile-${widget.tile.id}'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 92),
            child: Column(children: [
              AnimatedScale(
                scale: _down ? 0.92 : 1,
                duration: context.motion(220),
                curve: Curves.easeOut,
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: Stack(clipBehavior: Clip.none, children: [
                    AnimatedContainer(
                      duration: context.motion(200),
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(LaineRadius.tile), color: widget.on ? fill : c.tintFor(t)),
                      child: Center(
                        child: CatalogIcon(widget.tile.icon, key: ValueKey('icon-${widget.tile.id}'), size: 24, color: widget.on ? onColor : c.inkFor(t)),
                      ),
                    ),
                    if (widget.on)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: c.ink,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.bg, width: 2),
                          ),
                          child: Icon(Icons.check, size: 12, color: c.bg),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(widget.tile.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, height: 1.2, color: c.ink)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}


/// The symptom details sheet. Returns the new details and whether to remove the symptom,
/// or null if dismissed.
Future<(SymptomDetail, bool)?> showSymptomDetail(BuildContext context, String code, SymptomDetail initial) {
  final name = code.startsWith('tag:') ? code.substring(4) : symptomLabel(code);
  return showLaineSheet<(SymptomDetail, bool)>(
    context,
    title: name,
    scroll: false,
    builder: (_) => _SymptomDetailForm(code: code, initial: initial),
  );
}

class _SymptomDetailForm extends StatefulWidget {
  const _SymptomDetailForm({required this.code, required this.initial});
  final String code;
  final SymptomDetail initial;

  @override
  State<_SymptomDetailForm> createState() => _SymptomDetailFormState();
}

class _SymptomDetailFormState extends State<_SymptomDetailForm> {
  late int? _sev = widget.initial.severity;
  late String? _time = widget.initial.timeOfDay;
  late final _note = TextEditingController(text: widget.initial.note ?? '');

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  SymptomDetail get _value {
    final n = _note.text.trim();
    return SymptomDetail(severity: _sev, timeOfDay: _time, note: n.isEmpty ? null : n);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final desc = symptomDescriptions[widget.code];
    Widget head(String t) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
        );
    return StickyActions(
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (desc != null) Text(desc, style: TextStyle(fontSize: 14, height: 1.4, color: c.mute)),
        head('How strong?'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (i, l) in severityLabels.indexed)
            LaineChip(
              key: ValueKey('detail-sev-${i + 1}'),
              label: l,
              on: _sev == i + 1,
              tone: Tone.sage,
              onTap: () => setState(() => _sev = _sev == i + 1 ? null : i + 1),
            ),
        ]),
        head('When?'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in timesOfDay)
            LaineChip(
              key: ValueKey('detail-time-$t'),
              label: '${t[0].toUpperCase()}${t.substring(1)}',
              on: _time == t,
              tone: Tone.sage,
              onTap: () => setState(() => _time = _time == t ? null : t),
            ),
        ]),
        head('Note'),
        _InputBox(
          child: TextField(
            enableIMEPersonalizedLearning: false,
            key: const ValueKey('detail-note'),
            controller: _note,
            maxLength: 140,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            cursorOpacityAnimates: false,
            style: TextStyle(fontSize: 16, color: c.ink),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: EdgeInsets.zero,
              hintText: 'Optional, private to this phone',
              hintStyle: TextStyle(color: c.mute),
            ),
          ),
        ),
      ]),
      actions: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PillButton(key: const ValueKey('detail-done'), label: 'Done', onPressed: () => Navigator.of(context).pop((_value, false))),
        const SizedBox(height: 8),
        PillButton(
          key: const ValueKey('detail-remove'),
          label: 'Remove this symptom',
          kind: PillKind.line,
          onPressed: () => Navigator.of(context).pop((const SymptomDetail(), true)),
        ),
      ]),
    );
  }
}
