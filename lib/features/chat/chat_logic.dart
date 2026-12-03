import 'dart:math';

import '../../core/util/format.dart';
import '../../data/models/chat.dart';

final _rand = Random.secure();

/// A random UUID v4 for the idempotency key (`clientId`): a retried request with the same key cannot post twice.
String newClientId() {
  final b = List<int>.generate(16, (_) => _rand.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int from, int to) => b.sublist(from, to).map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
}

sealed class ChatRow {
  const ChatRow();
}

/// "Today", "Yesterday", "Wed, 21 Oct".
class ChatDateRow extends ChatRow {
  const ChatDateRow(this.day);
  final DateTime day;
}

/// "New messages": everything below it arrived while the person was away.
class ChatNewMarkerRow extends ChatRow {
  const ChatNewMarkerRow();
}

class ChatMessageRow extends ChatRow {
  const ChatMessageRow(this.message, {required this.showSender});
  final ChatMessage message;

  /// Show the sender's name above the bubble (first message of a run from someone else).
  final bool showSender;
}

/// Oldest first. [markerSeq] puts the "New messages" marker before the first message of someone else with a higher `seq`.
List<ChatRow> buildChatRows(List<ChatMessage> messages, {int? markerSeq}) {
  final rows = <ChatRow>[];
  DateTime? day;
  String? lastSender;
  var markerPlaced = markerSeq == null;
  for (final m in messages) {
    final at = m.createdAt;
    if (at != null && (day == null || !sameDay(day, at))) {
      day = at;
      rows.add(ChatDateRow(DateTime(at.year, at.month, at.day)));
      lastSender = null;
    }
    if (!markerPlaced && !m.mine && m.seq > markerSeq!) {
      markerPlaced = true;
      rows.add(const ChatNewMarkerRow());
      lastSender = null;
    }
    final who = m.mine ? 'me' : (m.senderUserId ?? m.senderName);
    rows.add(ChatMessageRow(m, showSender: !m.mine && who != lastSender));
    lastSender = who;
  }
  return rows;
}

/// "Sunita Verma", or "Priya Sharma (mother)" for a guardian.
String chatSenderLabel(ChatMessage m) {
  final rel = m.relationship;
  if (m.senderRole == 'guardian' && rel != null && rel.isNotEmpty) return '${m.senderName} ($rel)';
  return m.senderName;
}

/// A piece of message text: plain, or a link that may be opened (https only).
class ChatTextPart {
  const ChatTextPart(this.text, {this.link});
  final String text;
  final Uri? link;
}

final _urlPattern = RegExp(r'https?://[^\s<>"]+', caseSensitive: false);

/// Splits plain text into text and **https** links. `http`, `javascript:` and everything else stay plain text
/// (a message is never rendered as HTML or markdown). Trailing punctuation is not part of the link.
List<ChatTextPart> splitChatText(String text) {
  final parts = <ChatTextPart>[];
  var pos = 0;
  for (final m in _urlPattern.allMatches(text)) {
    var raw = m.group(0)!;
    while (raw.isNotEmpty && '.,;:!?)]}\'"'.contains(raw[raw.length - 1])) {
      raw = raw.substring(0, raw.length - 1);
    }
    final uri = Uri.tryParse(raw);
    final ok = uri != null && uri.scheme.toLowerCase() == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty;
    if (!ok) continue;
    if (m.start > pos) parts.add(ChatTextPart(text.substring(pos, m.start)));
    parts.add(ChatTextPart(raw, link: uri));
    pos = m.start + raw.length;
  }
  if (pos < text.length) parts.add(ChatTextPart(text.substring(pos)));
  return parts;
}

/// One line for the inbox row.
String chatPreview(ChatThreadItem t) {
  final m = t.lastMessage;
  if (m == null) return t.canSend ? 'No messages yet' : 'No messages';
  if (m.removed) return 'Message removed';
  final text = (m.preview ?? '').trim();
  final body = text.isNotEmpty ? text : (m.hasAttachments ? 'Attachment' : '');
  if (body.isEmpty) return '';
  return m.mine ? 'You: $body' : body;
}
