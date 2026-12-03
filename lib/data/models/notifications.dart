import '../json.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.category,
    required this.title,
    required this.body,
    required this.read,
    this.route,
    this.studentId,
    this.joinUrl,
    this.createdAt,
  });
  final String id;
  final String type;
  final String category;
  final String title;
  final String body;
  final bool read;
  final String? route;

  /// `data.studentId`: the child a bus alert is about (opens the live bus for that child).
  final String? studentId;

  /// `data.joinUrl` of event and meeting reminders that have an online meeting (only https links are ever opened).
  final String? joinUrl;
  final DateTime? createdAt;

  factory AppNotification.fromJson(Json j) => AppNotification(
    id: jStrOr(j['id']),
    type: jStrOr(j['type']),
    category: jStrOr(j['category'], 'system'),
    title: jStrOr(j['title']),
    body: jStrOr(j['body']),
    read: jBool(j['read']),
    route: jStr(jsonMap(j['data'])['route']),
    studentId: jStr(jsonMap(j['data'])['studentId']),
    joinUrl: jStr(jsonMap(j['data'])['joinUrl']),
    createdAt: jDate(j['createdAt']),
  );

  AppNotification asRead() => AppNotification(id: id, type: type, category: category, title: title, body: body, read: true, route: route, studentId: studentId, joinUrl: joinUrl, createdAt: createdAt);
}

class NotificationPref {
  const NotificationPref({required this.category, required this.label, required this.push, required this.email, this.whatsapp = true});
  final String category;
  final String label;
  final bool push;
  final bool email;

  /// WhatsApp message to the phone number the school has saved. Defaults to on when an older server does not send it.
  final bool whatsapp;
  factory NotificationPref.fromJson(Json j) =>
      NotificationPref(category: jStrOr(j['category']), label: jStrOr(j['label']), push: jBool(j['push']), email: jBool(j['email']), whatsapp: jBool(j['whatsapp'], true));
  NotificationPref copyWith({bool? push, bool? email, bool? whatsapp}) =>
      NotificationPref(category: category, label: label, push: push ?? this.push, email: email ?? this.email, whatsapp: whatsapp ?? this.whatsapp);
}

/// Where the school messages this person on WhatsApp: the switch is offered only when [enabled] and the category is listed.
/// Servers that do not know WhatsApp send nothing, which reads as "not available".
class WhatsAppAvailability {
  const WhatsAppAvailability({this.enabled = false, this.categories = const []});
  final bool enabled;
  final List<String> categories;

  static const none = WhatsAppAvailability();

  bool offers(String category) => enabled && categories.contains(category);

  factory WhatsAppAvailability.fromJson(Object? v) {
    final j = jsonMap(v);
    return WhatsAppAvailability(enabled: jBool(j['enabled']), categories: j['categories'] is List ? [for (final c in j['categories'] as List) '$c'] : const []);
  }
}

/// `GET /notifications/preferences`: the per-category switches plus the WhatsApp availability.
class NotificationPreferences {
  const NotificationPreferences({required this.categories, this.whatsapp = WhatsAppAvailability.none});
  final List<NotificationPref> categories;
  final WhatsAppAvailability whatsapp;

  factory NotificationPreferences.fromJson(Json j) =>
      NotificationPreferences(categories: jsonList(j['categories']).map(NotificationPref.fromJson).toList(growable: false), whatsapp: WhatsAppAvailability.fromJson(j['whatsapp']));
}
