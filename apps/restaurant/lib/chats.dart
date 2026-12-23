import 'dart:async';

import 'package:baxa_core/baxa_core.dart';

import 'store.dart';

class ChatsPage extends StatelessWidget {
  const ChatsPage({super.key, required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('nav_chat'))),
        body: Loader<List<Json>>(
          live: session.live,
          reloadOn: const {'message'},
          load: () async => (await api.get('/desk/chats') as List).cast<Json>(),
          builder: (context, list, reload) => list.isEmpty
              ? Empty(icon: Icons.forum_outlined, title: tr('chat_empty'))
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, i) {
                    final c = list[i];
                    final unread = c['unread'] as int;
                    return ListTile(
                      leading: CircleAvatar(backgroundColor: Brand.sand, foregroundColor: Brand.maroon, child: Text((c['name'] as String).characters.first.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800))),
                      title: Text(c['name'] as String, style: TextStyle(fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w600)),
                      subtitle: Row(children: [if (c['from_staff'] == true) const Padding(padding: EdgeInsets.only(right: 5), child: SvgIcon('check', size: 14, color: Brand.green)), Expanded(child: Text(c['text'] as String, maxLines: 1, overflow: TextOverflow.ellipsis))]),
                      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(dateTimeText(DateTime.parse(c['created_at'] as String)), style: const TextStyle(color: Brand.muted, fontSize: 12)),
                        if (unread > 0) Badge(label: Text('$unread')),
                      ]),
                      onTap: () async {
                        onOpen();
                        await push(context, ChatPage(userId: c['user_id'] as String, name: c['name'] as String));
                        unawaited(reload());
                      },
                    );
                  },
                ),
        ),
      );
}

class ChatPage extends StatelessWidget {
  const ChatPage({super.key, required this.userId, required this.name});
  final String userId;
  final String name;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: ChatView(session: session, path: '/desk/chats/$userId', userId: userId, staff: true),
      );
}
