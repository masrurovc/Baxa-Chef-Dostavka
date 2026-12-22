import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brand.dart';
import 'format.dart';
import 'i18n.dart';
import 'models.dart';
import 'session.dart';
import 'widgets.dart';

/// Yozishma oynasi: mijozda ham, restoranda ham bir xil. Bot orqali kelgan xabarlar belgilanadi.
class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.session, required this.path, required this.userId, required this.staff, this.onRead});
  final Session session;
  final String path;
  final String userId;
  final bool staff;
  final VoidCallback? onRead;
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _text = TextEditingController();
  final _messages = <int, ChatMessage>{};
  bool _loading = true;
  bool _sending = false;
  bool _more = false;
  ApiException? _error;
  late final StreamSubscription<LiveEventLike> _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.session.live.events.map((e) => (type: e.type, data: e.data)).listen((e) {
      if (e.type == 'ready') unawaited(_load());
      if (e.type != 'message') return;
      final m = ChatMessage(e.data as Json);
      if (m.userId != widget.userId) return;
      setState(() => _messages[m.id] = m);
      if (m.fromStaff != widget.staff) unawaited(_load());
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    _text.dispose();
    super.dispose();
  }

  Future<void> _load({int? before}) async {
    try {
      final list = (await widget.session.api.get(widget.path, {if (before != null) 'before': '$before'}) as List).cast<Json>().map(ChatMessage.new).toList();
      if (!mounted) return;
      setState(() {
        for (final m in list) {
          _messages[m.id] = m;
        }
        if (before != null || _loading) _more = list.length == 50;
        _loading = false;
        _error = null;
      });
      widget.onRead?.call();
    } on ApiException catch (e) {
      if (mounted) setState(() { _error = e; _loading = false; });
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final ok = await guard(() async {
      final m = ChatMessage(await widget.session.api.post(widget.path, {'text': text}) as Json);
      if (mounted) setState(() => _messages[m.id] = m);
    });
    if (!mounted) return;
    if (ok) _text.clear();
    setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final list = _messages.values.toList()..sort((a, b) => b.id.compareTo(a.id));
    return Column(children: [
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : list.isEmpty
                ? Empty(icon: Icons.forum_outlined, title: _error?.text ?? tr('chat_empty'), text: _error == null && !widget.staff ? tr('chat_empty_text') : null)
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(14),
                    itemCount: list.length + (_more ? 1 : 0),
                    itemBuilder: (context, i) => i == list.length
                        ? TextButton(onPressed: () => _load(before: list.last.id), child: Text(tr('load_more')))
                        : _Bubble(list[i], mine: list[i].fromStaff == widget.staff, staff: widget.staff),
                  ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 8, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 5, maxLength: 2000, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: tr('write_message'), counterText: ''))),
            const SizedBox(width: 6),
            IconButton.filled(tooltip: tr('send'), iconSize: 24, padding: const EdgeInsets.all(12), onPressed: _sending ? null : _send, icon: const Icon(Icons.send_rounded)),
          ]),
        ),
      ),
    ]);
  }
}

typedef LiveEventLike = ({String type, dynamic data});

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, {required this.mine, required this.staff});
  final ChatMessage m;
  final bool mine;
  final bool staff;
  @override
  Widget build(BuildContext context) => Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * .78).clamp(0, 520)),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
            color: mine ? Brand.red : Colors.white,
            border: mine ? null : Border.all(color: const Color(0xFFE8DECB)),
            borderRadius: BorderRadius.circular(18).copyWith(bottomRight: mine ? const Radius.circular(4) : null, bottomLeft: mine ? null : const Radius.circular(4)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(m.text, style: TextStyle(color: mine ? Colors.white : Brand.ink, fontSize: 15, height: 1.35)),
            const SizedBox(height: 3),
            Text(
              [if (m.source == 'bot') 'Telegram', '${ddmm(m.at)} ${hhmm(m.at)}'].join(' · '),
              style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : Brand.muted),
            ),
          ]),
        ),
      );
}
