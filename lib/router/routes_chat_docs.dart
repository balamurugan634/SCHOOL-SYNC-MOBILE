import 'package:go_router/go_router.dart';

import '../features/chat/chat_inbox_screen.dart';
import '../features/chat/chat_new_screen.dart';
import '../features/chat/chat_thread_screen.dart';
import '../features/documents/document_request_screen.dart';
import '../features/documents/documents_screen.dart';
import '../features/learning/material_detail_screen.dart';
import '../features/schedule/route_screens.dart';

/// Messages between families and teachers. `/chat/threads/<id>` is what the server puts in a `chat.message` notification.
abstract final class ChatRoutes {
  static const inbox = '/chat';
  static const newMessage = '/chat/new';
  static String thread(String id) => '/chat/threads/$id';
}

/// "My documents" (families). `/documents` and `/documents/requests` are the routes in `document.*` notifications.
abstract final class DocumentRoutes {
  static const list = '/documents';
  static const requests = '/documents/requests';
  static const request = '/documents/request';
}

/// Pushed screens for chat, documents and the notification targets added with them. Registered once by `routes_shared_list.dart`.
final List<RouteBase> chatAndDocumentRoutes = <RouteBase>[
  GoRoute(path: ChatRoutes.inbox, builder: (c, s) => const ChatInboxScreen()),
  GoRoute(path: ChatRoutes.newMessage, builder: (c, s) => const ChatNewScreen()),
  GoRoute(path: '/chat/threads/:id', builder: (c, s) => ChatThreadScreen(threadId: s.pathParameters['id']!)),
  GoRoute(path: DocumentRoutes.list, builder: (c, s) => const DocumentsScreen()),
  GoRoute(path: DocumentRoutes.requests, builder: (c, s) => const DocumentsScreen(initialRequests: true)),
  GoRoute(path: DocumentRoutes.request, builder: (c, s) => const DocumentRequestScreen()),
  GoRoute(path: '/materials/:id', builder: (c, s) => MaterialDetailScreen(materialId: s.pathParameters['id']!)),
  // `/meetings/new` is registered before this one in `sharedRoutes`.
  GoRoute(path: '/meetings/:id', builder: (c, s) => MeetingRouteScreen(id: s.pathParameters['id']!)),
];
