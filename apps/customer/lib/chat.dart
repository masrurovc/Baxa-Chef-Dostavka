import 'package:baxa_core/baxa_core.dart';

import 'state.dart';

class ChatPage extends StatelessWidget {
  const ChatPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr('nav_chat')),
          actions: [
            if ((session.config?.phone ?? '').isNotEmpty) IconButton(tooltip: tr('call'), onPressed: () => callPhone(session.config!.phone), icon: const Icon(Icons.call_rounded)),
          ],
        ),
        body: ChatView(session: session, path: '/messages', userId: session.me!['id'] as String, staff: false),
      );
}
