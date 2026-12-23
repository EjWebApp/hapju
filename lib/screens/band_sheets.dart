import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/hapju_theme.dart';
import '../widgets/common.dart';

/// 밴드 만들기 / 초대 코드로 들어가기
Future<void> showBandForm(BuildContext context, {required bool join}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BandForm(join: join),
    );

void shareBandCode(Band band) => unawaited(SharePlus.instance.share(ShareParams(
    text: "Hapju에서 '${band.name}' 밴드에 들어오세요.\n초대 코드: ${band.code}")));

class _BandForm extends StatefulWidget {
  const _BandForm({required this.join});
  final bool join;

  @override
  State<_BandForm> createState() => _BandFormState();
}

class _BandFormState extends State<_BandForm> {
  final _main = TextEditingController();
  final _part = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _main.dispose();
    _part.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _main.text.trim(), part = _part.text.trim();
    if (text.isEmpty) {
      setState(
          () => _error = widget.join ? '초대 코드를 입력해 주세요' : '밴드 이름을 입력해 주세요');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = AppScope.read(context);
    final error = widget.join
        ? await s.joinBand(text, part)
        : await s.createBand(text, part);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final join = widget.join;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 12 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(join ? '밴드 들어가기' : '밴드 만들기',
                style: krStyle(18, weight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              controller: _main,
              autofocus: true,
              maxLength: join ? 8 : 30,
              textCapitalization: join
                  ? TextCapitalization.characters
                  : TextCapitalization.none,
              style: krStyle(16),
              // 만들 때는 이 칸뿐이라 키보드의 완료로 바로 만든다.
              onSubmitted: join ? null : (_) => _submit(),
              decoration: InputDecoration(
                labelText: join ? '초대 코드 8자리' : '밴드 이름',
                errorText: _error,
              ),
            ),
            // 밴드를 만들 때는 파트를 묻지 않는다. 들어갈 때만 적는다.
            if (join)
              TextField(
                controller: _part,
                maxLength: 20,
                style: krStyle(16),
                onSubmitted: (_) => _submit(),
                decoration:
                    const InputDecoration(labelText: '내 파트 (예: 베이스)'),
              ),
            const SizedBox(height: 12),
            PillButton(
              label: _busy ? '잠시만요' : (join ? '들어가기' : '만들기'),
              color: HapjuColors.ensemble,
              onPressed: _busy ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// 내 밴드 목록과 지금 밴드의 멤버·초대 코드
Future<void> showBandSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _BandSheet(),
    );

class _BandSheet extends StatelessWidget {
  const _BandSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final band = s.band;
    final owner = band?.ownerId == s.myId;
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('내 밴드', style: krStyle(18, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final b in s.bands)
              SettingRow(
                label: b.name,
                sub: '멤버 ${b.members.length}명',
                trailing: b.id == band?.id
                    ? const Icon(Icons.check, color: HapjuColors.ensemble)
                    : null,
                onTap: () => s.selectBand(b),
              ),
            if (band != null) ...[
              const SectionLabel('초대 코드'),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(band.code,
                        style: numStyle(28, letterSpacing: 0.04)),
                  ),
                  OutlinePill(
                    label: '복사',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: band.code));
                      if (context.mounted) {
                        showNotice(context, '초대 코드를 복사했어요');
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  OutlinePill(
                      label: '보내기', onPressed: () => shareBandCode(band)),
                ],
              ),
              const SectionLabel('멤버'),
              for (final m in band.members)
                SettingRow(
                  height: 48,
                  label: m.id == s.myId ? '${m.name} (나)' : m.name,
                  sub: m.part.isEmpty ? null : m.part,
                  trailing: m.id == band.ownerId
                      ? Text('만든 사람',
                          style: krStyle(13, color: HapjuColors.textMuted))
                      : null,
                ),
            ],
            const SizedBox(height: 16),
            SettingRow(
              label: '새 밴드 만들기',
              trailing: const Icon(Icons.add, color: HapjuColors.textSub),
              onTap: () => showBandForm(context, join: false),
            ),
            SettingRow(
              label: '초대 코드로 들어가기',
              trailing: const Icon(Icons.login_rounded,
                  size: 20, color: HapjuColors.textSub),
              onTap: () => showBandForm(context, join: true),
            ),
            if (band != null)
              SettingRow(
                label: owner ? '이 밴드 지우기' : '이 밴드에서 나가기',
                onTap: () => _leave(context, s, band, owner),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _leave(
      BuildContext context, AppState s, Band band, bool owner) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("'${band.name}'${owner ? ' 밴드를 지울까요?' : '에서 나갈까요?'}",
            style: krStyle(18, weight: FontWeight.w800)),
        content: Text(
            owner ? '멤버 모두에게서 밴드가 사라지고 되돌릴 수 없어요.' : '다시 들어오려면 초대 코드가 필요해요.',
            style: krStyle(14, color: HapjuColors.textSub)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(owner ? '지우기' : '나가기')),
        ],
      ),
    );
    if (ok != true) return;
    final error = await s.leaveBand(band);
    if (!context.mounted) return;
    if (error != null) {
      showNotice(context, error);
    } else {
      Navigator.pop(context);
    }
  }
}
