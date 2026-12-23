import 'package:baxa_core/baxa_core.dart';

import 'state.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  /// Yozishma ochiq turganda yangi xabar o'qilmagan deb sanalmaydi.
  static bool open = false;
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  @override
  void initState() {
    super.initState();
    ChatPage.open = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => unread.value = 0);
  }

  @override
  void dispose() {
    ChatPage.open = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Row(children: [const Logo(size: 34), const SizedBox(width: 10), Text(session.config?.name ?? tr('nav_chat'))]),
          actions: [if ((session.config?.phone ?? '').isNotEmpty) IconButton(tooltip: tr('call'), onPressed: () => callPhone(session.config!.phone), icon: const Icon(Icons.call_rounded))],
        ),
        body: ChatView(session: session, path: '/messages', userId: session.me!['id'] as String, staff: false),
      );
}
