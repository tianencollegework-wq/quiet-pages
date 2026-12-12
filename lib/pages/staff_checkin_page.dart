import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api.dart';
import '../data/app_language.dart';
import '../data/format.dart';
import '../data/models.dart';
import '../data/xiaoqing_float_state.dart';
import '../theme/app_theme.dart';
import '../widgets/app_widgets.dart';
import 'scan_invite_page.dart';

/// 签到台：后台临时授权的手机才有这个入口。
/// 扫码是加速器，找不到票时也能按姓名、票号、电话搜，还能撤销签到。
class StaffCheckinPage extends StatefulWidget {
  const StaffCheckinPage({
    super.key,
    required this.eventId,
    required this.title,
    this.allowGuests = false,
  });

  final int eventId;
  final String title;
  final bool allowGuests;

  @override
  State<StaffCheckinPage> createState() => _StaffCheckinPageState();
}

class _StaffCheckinPageState extends State<StaffCheckinPage>
    with WidgetsBindingObserver {
  /// 门口核验时票面/名单要干净，悬浮小青先收起。
  final XiaoqingFloatSuppression _float = XiaoqingFloatSuppression();
  final TextEditingController _search = TextEditingController();
  List<StaffSignup> _items = const <StaffSignup>[];
  bool _loading = true;
  String? _error;
  int? _busyId;
  Timer? _debounce;

  /// 上一次成功拉到的本场名单：断网时用它找人、签到，先记在本机。
  List<StaffSignup> _roster = const <StaffSignup>[];
  String? _rosterJson;

  /// 断网时签下的名字，联网后自动补传；key 是 signupId。
  final Map<int, DateTime> _pending = <int, DateTime>{};
  bool _offline = false;
  bool _flushing = false;
  /// 搜索/刷新请求的序号：慢请求回来时如果已经不是最新一次，就丢掉结果。
  int _lookupToken = 0;
  /// 只看还没到的人：门口追人时最常用
  bool _onlyMissing = false;
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _float.start();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restore().then((_) => _run()));
    // 几个签到员同时在场时，名单自己跟一下，不用各自手动刷新。
    _syncTimer = Timer.periodic(const Duration(seconds: 20), (Timer _) {
      if (!mounted || _loading || _busyId != null || _flushing) return;
      unawaited(_run(silent: true));
    });
  }

  @override
  void dispose() {
    _float.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading && _busyId == null) {
      unawaited(_run(silent: true));
    }
  }

  String get _rosterKey => 'staff.roster.${widget.eventId}';
  String get _pendingKey => 'staff.pending.${widget.eventId}';

  Future<SharedPreferences?> _store() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _signupJson(StaffSignup item) => <String, dynamic>{
    'signupId': item.signupId,
    'name': item.name,
    'ticketCode': item.ticketCode,
    'guests': item.guests,
    'people': item.people,
    'status': item.status,
    'checkedInAt': item.checkedInAt?.toIso8601String(),
  };

  Future<void> _restore() async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return;
    try {
      final String? rawRoster = prefs.getString(_rosterKey);
      if (rawRoster != null && rawRoster.isNotEmpty) {
        final dynamic decoded = jsonDecode(rawRoster);
        if (decoded is List) {
          _roster = decoded
              .whereType<Map<String, dynamic>>()
              .map(StaffSignup.fromJson)
              .toList(growable: false);
          _rosterJson = rawRoster;
        }
      }
    } catch (_) {}
    try {
      final String? rawPending = prefs.getString(_pendingKey);
      if (rawPending != null && rawPending.isNotEmpty) {
        final dynamic decoded = jsonDecode(rawPending);
        if (decoded is List) {
          for (final dynamic item in decoded) {
            if (item is! Map) continue;
            final int id = int.tryParse('${item['signupId']}') ?? 0;
            if (id <= 0) continue;
            _pending[id] =
                DateTime.tryParse('${item['at']}') ?? DateTime.now();
          }
        }
      }
    } catch (_) {}
    if (!mounted || _roster.isEmpty) return;
    setState(() => _items = _roster);
  }

  Future<void> _saveRoster(List<StaffSignup> items) async {
    _roster = items;
    final String encoded = jsonEncode(
      items.map(_signupJson).toList(growable: false),
    );
    // 20 秒一轮的自动刷新不该每轮都写盘；名单没变就跳过
    if (encoded == _rosterJson) return;
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return;
    try {
      await prefs.setString(_rosterKey, encoded);
      _rosterJson = encoded;
    } catch (_) {}
  }

  Future<void> _savePending() async {
    final SharedPreferences? prefs = await _store();
    if (prefs == null) return;
    try {
      if (_pending.isEmpty) {
        await prefs.remove(_pendingKey);
        return;
      }
      final List<Map<String, dynamic>> rows = _pending.entries
          .map(
            (MapEntry<int, DateTime> entry) => <String, dynamic>{
              'signupId': entry.key,
              'at': entry.value.toIso8601String(),
            },
          )
          .toList(growable: false);
      await prefs.setString(_pendingKey, jsonEncode(rows));
    } catch (_) {}
  }

  /// 断网时在缓存的名单里找；关键词为空就整份还给列表。
  List<StaffSignup> _filterCached(String keyword) {
    if (_roster.isEmpty) return const <StaffSignup>[];
    if (keyword.isEmpty) return _roster;
    final String key = keyword.toLowerCase();
    final String code = keyword
        .replaceAll(RegExp(r'[^0-9A-Za-z]'), '')
        .toUpperCase();
    return _roster.where((StaffSignup item) {
      if (item.name.toLowerCase().contains(key)) return true;
      final String ticket = item.ticketCode.replaceAll('-', '').toUpperCase();
      if (code.length >= 4 && ticket.contains(code)) return true;
      for (final String guest in item.guests) {
        if (guest.toLowerCase().contains(key)) return true;
      }
      return false;
    }).toList(growable: false);
  }

  /// 把断网时记下的签到补传上去；后端对重复签到的会返回原时间，不会双签。
  Future<void> _flushPending() async {
    if (_pending.isEmpty || _flushing) return;
    _flushing = true;
    final List<int> done = <int>[];
    final List<int> failed = <int>[];
    try {
      for (final int signupId in _pending.keys.toList(growable: false)) {
        try {
          await Api.staffCheckin(widget.eventId, signupId);
          done.add(signupId);
        } on ApiException catch (error) {
          // 断网、限流、服务器抽风都留到下一轮；只有明确的 4xx 才认定这条补不了
          final int? status = error.status;
          if (error.network || status == null || status == 429 || status >= 500) {
            break;
          }
          failed.add(signupId);
          done.add(signupId);
        } catch (_) {
          break;
        }
      }
    } finally {
      _flushing = false;
    }
    if (done.isEmpty) return;
    for (final int id in done) {
      _pending.remove(id);
    }
    await _savePending();
    if (!mounted) return;
    setState(() {});
    if (failed.isNotEmpty) {
      _snack(
        tr(
          '${failed.length} 条补传失败，可能授权已过期，重新授权后再签一次',
          '${failed.length} could not sync; the grant may have expired.',
        ),
      );
    } else if (_pending.isEmpty) {
      _snack(tr('离线时记下的签到已经同步完'));
    }
  }

  Future<void> _syncPendingThenReload() async {
    await _flushPending();
    if (!mounted || _pending.isNotEmpty) return;
    await _run(silent: true);
  }

  void _snack(String message) {
    // 请求回来时页面可能已经被返回键关掉了
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run({bool silent = false}) async {
    if (!mounted) return;
    final int token = ++_lookupToken;
    final String keyword = _search.text.trim();
    setState(() {
      _loading = true;
      if (!silent) _error = null;
    });
    try {
      final List<StaffSignup> items = await Api.staffLookup(
        widget.eventId,
        query: keyword,
      );
      // 已经有更新的一次请求了，旧结果不能盖回去
      if (!mounted || token != _lookupToken) return;
      // 整份名单才值得缓存；搜索结果是片段，存了会盖掉名单
      if (keyword.isEmpty) await _saveRoster(items);
      if (!mounted || token != _lookupToken) return;
      setState(() {
        _items = items;
        _loading = false;
        _offline = false;
        _error = null;
      });
      if (_pending.isNotEmpty) unawaited(_syncPendingThenReload());
    } on ApiException catch (error) {
      if (!mounted || token != _lookupToken) return;
      final List<StaffSignup> local = error.network
          ? _filterCached(keyword)
          : const <StaffSignup>[];
      if (local.isNotEmpty) {
        setState(() {
          _items = local;
          _loading = false;
          _offline = true;
          _error = null;
        });
        return;
      }
      setState(() {
        _loading = false;
        _offline = error.network;
        _error = silent && _items.isNotEmpty ? null : apiErrorMessage(error);
      });
    } catch (error) {
      if (!mounted || token != _lookupToken) return;
      setState(() {
        _loading = false;
        _error = silent && _items.isNotEmpty ? null : apiErrorMessage(error);
      });
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 260), _run);
  }

  /// 二维码里可能是一整句话，也可能只是票号；把 QJW-XXXX-XXXX 抽出来。
  String _ticketFrom(String raw) {
    final String upper = raw.trim().toUpperCase();
    final RegExpMatch? match = RegExp(
      r'QJW[-\s]([A-Z0-9]{4})[-\s]([A-Z0-9]{4})',
    ).firstMatch(upper);
    if (match != null) {
      return 'QJW-${match.group(1)}-${match.group(2)}';
    }
    return raw.trim();
  }

  Future<void> _scan() async {
    final String? raw = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (BuildContext _) => ScanInvitePage(
          title: tr('扫入场券', 'Scan ticket'),
          hint: tr('把入场券上的二维码放进取景框'),
        ),
      ),
    );
    if (raw == null || !mounted) return;
    _search.text = _ticketFrom(raw);
    await _run();
    if (!mounted) return;
    if (_items.isEmpty) {
      _snack(tr('没找到这张票，试试按姓名或票号搜索'));
      return;
    }
    if (_items.length == 1) {
      await _confirm(_items.first);
    }
  }

  Future<void> _confirm(StaffSignup item) async {
    final bool? action = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        final DateTime? pendingAt = _pending[item.signupId];
        final bool done = item.isCheckedIn || pendingAt != null;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        item.name,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      tr('共 ${item.people} 人', '${item.people} people'),
                      style: TextStyle(
                        fontSize: 13,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  item.ticketCode,
                  style: TextStyle(
                    fontSize: 12.5,
                    letterSpacing: 1.2,
                    color: context.colors.textSecondary,
                  ),
                ),
                if (item.guests.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    tr('同行：', 'With: ') +
                        item.guests.join(tr('、', ', ')),
                    style: const TextStyle(fontSize: 13.5, height: 1.5),
                  ),
                ],
                if (done) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    pendingAt != null
                        ? tr(
                            '已记在本机，联网后自动上传。',
                            'Saved on this phone; it will sync when online.',
                          )
                        : tr(
                            '已在 ${fullDateTimeLabel(item.checkedInAt)} 签到。',
                            'Checked in at ${fullDateTimeLabel(item.checkedInAt)}.',
                          ),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: context.colors.success,
                    ),
                  ),
                ] else if (item.isWaiting) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    tr('还在候补名单里，转正后才能签到。'),
                    style: TextStyle(
                      fontSize: 13,
                      color: context.colors.warning,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: done
                      ? OutlinedButton.icon(
                          onPressed: () => Navigator.of(sheetContext).pop(true),
                          icon: const Icon(Icons.undo, size: 18),
                          label: Text(tr('撤销签到')),
                        )
                      : FilledButton.icon(
                          onPressed: item.canCheckin
                              ? () => Navigator.of(sheetContext).pop(true)
                              : null,
                          icon: const Icon(Icons.check, size: 20),
                          label: Text(
                            tr('确认签到', 'Check in'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (action != true || !mounted) return;
    await _setCheckin(
      item,
      done: !(item.isCheckedIn || _pending.containsKey(item.signupId)),
    );
  }

  /// 名单上误触一下就会撤销，先问一句。
  Future<void> _confirmUndo(StaffSignup item) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(tr('撤销签到？', 'Undo check-in?')),
        content: Text(
          tr(
            '确定把 ${item.name} 改回未到吗？',
            'Set ${item.name} back to not arrived?',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr('撤销', 'Undo')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _setCheckin(item, done: false);
  }

  /// 签到和撤销只差一次请求，合成一条路径，两边不会慢慢长歪。
  Future<void> _setCheckin(StaffSignup item, {required bool done}) async {
    if (!mounted) return;
    // 还没上传的那条：撤销只是把它从本机队列里拿掉
    if (!done && _pending.containsKey(item.signupId)) {
      _pending.remove(item.signupId);
      await _savePending();
      if (!mounted) return;
      setState(() {});
      _snack(tr('已取消这条还没上传的签到'));
      return;
    }
    setState(() => _busyId = item.signupId);
    try {
      if (done) {
        final StaffCheckinResult result = await Api.staffCheckin(
          widget.eventId,
          item.signupId,
        );
        final DateTime? at = result.checkedInAt;
        _snack(
          result.already
              ? tr(
                  '刚有人先签过了：${item.name}'
                  '${at == null ? '' : ' · ${clockLabel(at)}'}',
                  '${item.name} was already checked in.',
                )
              : at == null
                  ? tr('${item.name} 已签到', '${item.name} checked in')
                  : tr(
                      '${item.name} 已签到，${clockLabel(at)}',
                      '${item.name} checked in at ${clockLabel(at)}',
                    ),
        );
      } else {
        await Api.staffUndo(widget.eventId, item.signupId);
        _snack(
          tr(
            '已撤销 ${item.name} 的签到',
            'Undid check-in for ${item.name}',
          ),
        );
      }
      await _run(silent: true);
    } on ApiException catch (error) {
      if (done && error.network) {
        // 现场网络断了也要先放人进去：记在本机，联网后自动补传
        _pending[item.signupId] = DateTime.now();
        await _savePending();
        if (!mounted) return;
        setState(() {});
        _snack(tr('网络断了，先记在本机，联网后自动上传'));
      } else {
        _snack(apiErrorMessage(error));
        if (done) await _run(silent: true);
      }
    } catch (error) {
      _snack(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  /// 现场加人：没报名、没手机、临时跟来的人。
  Future<void> _addWalkIn() async {
    final _WalkInInput? input = await showDialog<_WalkInInput>(
      context: context,
      builder: (BuildContext _) =>
          _WalkInDialog(allowGuests: widget.allowGuests),
    );
    if (input == null || !mounted) return;
    try {
      final String status = await Api.staffAddSignup(
        widget.eventId,
        name: input.name,
        guests: input.guests,
      );
      if (!mounted) return;
      _snack(
        status == 'waitlist'
            ? tr('名额满了，已放进候补', 'Event is full — added to waitlist')
            : tr('已加进名单，点一下签到', 'Added — tap to check in'),
      );
      // 直接搜这个名字，新加的这条就在最上面，不用再找一遍。
      _search.text = input.name;
      await _run();
    } catch (error) {
      _snack(apiErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('签到台', 'Check-in')),
        actions: <Widget>[
          IconButton(
            onPressed: _addWalkIn,
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: tr('现场加人', 'Add someone'),
          ),
          IconButton(
            onPressed: _run,
            icon: const Icon(Icons.refresh),
            tooltip: tr('刷新'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _scan,
        icon: const Icon(Icons.qr_code_scanner),
        label: Text(tr('扫码签到')),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _search,
                  onChanged: _onSearchChanged,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _run(),
                  decoration: InputDecoration(
                    hintText: tr('姓名、票号或电话'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _search.clear();
                              _run();
                            },
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: tr('清空'),
                          ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                _filters(),
                const SizedBox(height: 8),
                _summary(),
              ],
            ),
          ),
          Expanded(child: _list()),
        ],
      ),
    );
  }

  /// 候补不是「没到」——他们本来就还不能签到，不参与未到和到场率。
  List<StaffSignup> get _missingItems => _items
      .where(
        (StaffSignup item) =>
            item.canCheckin &&
            !item.isCheckedIn &&
            !_pending.containsKey(item.signupId),
      )
      .toList(growable: false);

  Widget _filters() {
    if (_loading && _items.isEmpty) return const SizedBox.shrink();
    return Row(
      children: <Widget>[
        _filterChip(
          tr('全部 ${_items.length}', 'All ${_items.length}'),
          !_onlyMissing,
          () {
            setState(() => _onlyMissing = false);
          },
        ),
        const SizedBox(width: 8),
        _filterChip(
          tr(
            '未到 ${_missingItems.length}',
            'Not arrived ${_missingItems.length}',
          ),
          _onlyMissing,
          () {
            setState(() => _onlyMissing = true);
          },
        ),
      ],
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.pill,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? context.colors.accent.withValues(alpha: 0.16)
              : context.colors.surface,
          borderRadius: AppRadius.pill,
          border: Border.all(
            color: selected
                ? context.colors.accent.withValues(alpha: 0.45)
                : context.colors.hairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? context.colors.accent
                : context.colors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _summary() {
    if (_loading && _items.isEmpty) return const SizedBox.shrink();
    final List<String> bits = <String>[];
    // 搜索时列的是「找到的人」，不能当成整场的到场数。
    if (_search.text.trim().isNotEmpty) {
      bits.add(tr('找到 ${_items.length} 条', '${_items.length} found'));
    } else {
      int checked = 0;
      int total = 0;
      for (final StaffSignup item in _items) {
        if (!item.canCheckin) continue;
        total += item.people;
        if (item.isCheckedIn || _pending.containsKey(item.signupId)) {
          checked += item.people;
        }
      }
      bits.add(tr('已到 $checked/$total 人', '$checked/$total arrived'));
    }
    if (_pending.isNotEmpty) {
      bits.add(tr('待同步 ${_pending.length} 条', '${_pending.length} to sync'));
    }
    if (_offline) bits.add(tr('离线缓存'));
    return Text(
      bits.join(' · '),
      style: TextStyle(
        fontSize: 12.5,
        color: _offline || _pending.isNotEmpty
            ? context.colors.warning
            : context.colors.textSecondary,
      ),
    );
  }

  Widget _list() {
    if (_loading && _items.isEmpty) return const ListSkeleton(count: 3);
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: () => _run());
    }
    final List<StaffSignup> items = _onlyMissing ? _missingItems : _items;
    if (items.isEmpty && _items.isNotEmpty) {
      return RefreshIndicator(
        onRefresh: () => _run(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 60),
          children: <Widget>[
            Text(
              tr('这场的人都到齐了'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.7,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      // 包一层 ListView，空列表也能下拉刷新
      return RefreshIndicator(
        onRefresh: () => _run(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 60),
          children: <Widget>[
            Text(
              _offline
                  ? tr('离线了，本机还没有这场名单的缓存。联网打开一次就能离线用。')
                  : _search.text.trim().isEmpty
                      ? tr('点右下角扫码签到，或者输入姓名、票号找人。')
                      : tr('没找到。试试只输名字里的一个字，或者票号后四位。'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.7,
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _run(),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 96),
        itemCount: items.length,
        separatorBuilder: (BuildContext _, int _) => const SizedBox(height: 8),
        itemBuilder: (BuildContext context, int index) => _row(items[index]),
      ),
    );
  }

  Widget _row(StaffSignup item) {
    final DateTime? pendingAt = _pending[item.signupId];
    final bool done = item.isCheckedIn || pendingAt != null;
    final bool busy = _busyId == item.signupId;
    final Color accent = context.colors.accent;
    return InkWell(
      onTap: busy ? null : () => _confirm(item),
      borderRadius: AppRadius.card,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: AppRadius.card,
          border: Border.all(
            color: done
                ? context.colors.success.withValues(alpha: 0.35)
                : context.colors.hairline,
          ),
        ),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 19,
              backgroundColor: accent.withValues(alpha: 0.14),
              child: Text(
                item.name.isEmpty ? '?' : item.name.characters.first,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (item.isWaiting) ...<Widget>[
                        const SizedBox(width: 6),
                        Text(
                          tr('候补'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: context.colors.warning,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${item.ticketCode.isEmpty ? '—' : item.ticketCode} · '
                    '${tr('共 ${item.people} 人', '${item.people} people')}',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                  if (item.guests.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      item.guests.join(tr('、', ', ')),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (busy)
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (done)
              Row(
                children: <Widget>[
                  Tooltip(
                    message: pendingAt != null
                        ? tr('待同步')
                        : tr('已签到'),
                    child: Icon(
                      pendingAt != null
                          ? Icons.cloud_upload_outlined
                          : Icons.check_circle,
                      size: 20,
                      color: pendingAt != null
                          ? context.colors.warning
                          : context.colors.success,
                    ),
                  ),
                  IconButton(
                    onPressed: () => _confirmUndo(item),
                    icon: const Icon(Icons.undo, size: 17),
                    tooltip: tr('撤销签到'),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              )
            else
              FilledButton(
                onPressed: item.canCheckin
                    ? () => _setCheckin(item, done: true)
                    : null,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 40),
                ),
                child: Text(tr('签到', 'Check in')),
              ),
          ],
        ),
      ),
    );
  }
}

/// 现场加人的小表单。自己管输入框，等关闭动画走完再释放。
class _WalkInDialog extends StatefulWidget {
  const _WalkInDialog({required this.allowGuests});

  final bool allowGuests;

  @override
  State<_WalkInDialog> createState() => _WalkInDialogState();
}

class _WalkInInput {
  const _WalkInInput({required this.name, required this.guests});

  final String name;
  final List<String> guests;
}

class _WalkInDialogState extends State<_WalkInDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _guests = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _guests.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      _WalkInInput(
        name: name,
        guests: _guests.text
            .split(RegExp(r'[、,，\s]+'))
            .where((String guest) => guest.isNotEmpty)
            .take(3)
            .toList(growable: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('现场加人', 'Add someone')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: tr('姓名', 'Name'),
              hintText: tr('例如：王弟兄', 'e.g. John Wang'),
            ),
          ),
          if (widget.allowGuests) ...<Widget>[
            const SizedBox(height: 12),
            TextField(
              controller: _guests,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: tr('同行人', 'Guests'),
                hintText: tr(
                  '用、或逗号分开，最多 3 位',
                  'Separate with commas, up to 3',
                ),
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('取消', 'Cancel')),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _submit,
          child: Text(tr('加进名单', 'Add')),
        ),
      ],
    );
  }
}
