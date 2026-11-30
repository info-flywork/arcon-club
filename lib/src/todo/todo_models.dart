/// Sunucunun avatar adresi göreli gelebilir ("/app/uploads/…"); [TodoApi] taban adresi buraya yazar.
import '../i18n/i18n.dart';
Uri? todoAvatarBase;

String? todoAvatarUrl(Object? raw) {
  final s = '${raw ?? ''}'.trim();
  if (s.isEmpty) return null;
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  return todoAvatarBase?.resolve(s).toString();
}

/// Öncelikler (web arcon_todo_priorities ile aynı sıra).
Map<String, String> get todoPriorities => <String, String>{'normal': tx('Normal'), 'priority': tx('Öncelikli'), 'urgent': tx('Acil')};

/// Kartta görünen kişi (atananlar).
class TodoAssignee {
  const TodoAssignee({required this.id, required this.name, this.initials = '', this.department = '', this.avatarUrl});

  factory TodoAssignee.fromJson(Map<String, dynamic> j) => TodoAssignee(
    id: (j['id'] as num?)?.toInt() ?? 0,
    name: '${j['display_name'] ?? ''}',
    initials: '${j['initials'] ?? ''}',
    department: '${j['department'] ?? ''}',
    avatarUrl: todoAvatarUrl(j['avatar_path']),
  );

  final int id;
  final String name;
  final String initials;
  final String department;
  final String? avatarUrl;
}

/// ARCON To-Do verileri (`arcon_todo_api` yanıtlarıyla birebir alanlar).
class TodoTask {
  TodoTask({
    required this.id,
    required this.title,
    this.description = '',
    this.status = 'todo',
    this.priority = 'normal',
    this.tag = '',
    this.scope = 'personal',
    this.assigneeId,
    this.assigneeName = '',
    List<int>? assigneeIds,
    List<TodoAssignee>? assignees,
    this.createdBy = 0,
    this.talkChannelId,
    this.talkChannelName = '',
    this.dueDate,
    this.sortOrder = 0,
    this.commentCount = 0,
    this.unreadCommentCount = 0,
    this.createdAt = '',
  }) : assigneeIds = assigneeIds ?? [?assigneeId],
       assignees = assignees ?? const [];

  factory TodoTask.fromJson(Map<String, dynamic> j) => TodoTask(
    id: (j['id'] as num).toInt(),
    title: '${j['title'] ?? ''}',
    description: '${j['description'] ?? ''}',
    status: '${j['status'] ?? 'todo'}',
    priority: todoPriorities.containsKey('${j['priority']}') ? '${j['priority']}' : 'normal',
    tag: '${j['tag'] ?? ''}',
    scope: '${j['scope'] ?? 'personal'}',
    assigneeId: (j['assignee_id'] as num?)?.toInt(),
    assigneeName: '${j['assignee_name'] ?? ''}',
    assigneeIds: j['assignee_ids'] is List
        ? [for (final x in j['assignee_ids'] as List) if (x is num) x.toInt() else if (int.tryParse('$x') != null) int.parse('$x')]
        : null,
    assignees: [
      for (final a in ((j['assignees'] as List?) ?? const []).whereType<Map>()) TodoAssignee.fromJson(a.cast<String, dynamic>()),
    ],
    createdBy: (j['created_by'] as num?)?.toInt() ?? 0,
    talkChannelId: (j['talk_channel_id'] as num?)?.toInt(),
    talkChannelName: '${j['talk_channel_name'] ?? ''}',
    dueDate: j['due_date'] == null || '${j['due_date']}'.isEmpty
        ? null
        : DateTime.tryParse('${j['due_date']}'),
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
    commentCount: (j['comment_count'] as num?)?.toInt() ?? 0,
    unreadCommentCount: (j['unread_comment_count'] as num?)?.toInt() ?? 0,
    createdAt: '${j['created_at'] ?? ''}',
  );

  final int id;
  String title;
  String description;
  String status;

  /// normal | priority | urgent
  String priority;
  String tag;
  String scope;
  int? assigneeId;
  String assigneeName;

  /// Çoklu üye (web: en az bir üye). İlki [assigneeId].
  List<int> assigneeIds;
  List<TodoAssignee> assignees;
  final int createdBy;
  int? talkChannelId;
  String talkChannelName;
  DateTime? dueDate;
  int sortOrder;
  int commentCount;

  /// Bu kişinin okumadığı yorumlar (webdeki zil rozeti). Kart açılınca sunucu sıfırlar.
  int unreadCommentCount;
  final String createdAt;

  bool get isDone => status == 'done';

  bool get isOverdue {
    final d = dueDate;
    if (d == null || isDone) return false;
    final today = DateTime.now();
    return d.isBefore(DateTime(today.year, today.month, today.day));
  }

  bool get isDueSoon {
    final d = dueDate;
    if (d == null || isDone || isOverdue) return false;
    final today = DateTime.now();
    return d.difference(DateTime(today.year, today.month, today.day)).inDays <=
        1;
  }
}

class TodoPerson {
  const TodoPerson({
    required this.id,
    required this.name,
    this.department = '',
    this.username = '',
    this.initials = '',
    this.avatarUrl,
  });

  factory TodoPerson.fromJson(Map<String, dynamic> j) => TodoPerson(
    id: (j['id'] as num).toInt(),
    name: '${j['display_name'] ?? j['username'] ?? ''}',
    department: '${j['department'] ?? ''}',
    username: '${j['username'] ?? ''}',
    initials: '${j['initials'] ?? ''}',
    avatarUrl: todoAvatarUrl(j['avatar_path']),
  );

  final int id;
  final String name;
  final String department;
  final String username;
  final String initials;
  final String? avatarUrl;

  /// Sunucunun @etiket olarak tanıdığı ad: kullanıcı adı (boşluksuzsa) ya da boşluksuz görünen ad.
  String get handle {
    final u = username.trim();
    if (u.isNotEmpty && RegExp(r'^[A-Za-z0-9._\-]+$').hasMatch(u)) return u;
    final d = name.replaceAll(RegExp(r'\s+'), '');
    return RegExp(r'^[A-Za-z0-9._\-]+$').hasMatch(d) ? d : u.replaceAll(RegExp(r'\s+'), '');
  }
}

class TodoComment {
  const TodoComment({
    required this.id,
    required this.userId,
    required this.name,
    required this.body,
    required this.createdAt,
    this.avatarUrl,
  });

  factory TodoComment.fromJson(Map<String, dynamic> j) => TodoComment(
    id: (j['id'] as num).toInt(),
    userId: (j['user_id'] as num?)?.toInt() ?? 0,
    name: '${j['display_name'] ?? ''}',
    body: '${j['body'] ?? ''}',
    createdAt: '${j['created_at'] ?? ''}',
    avatarUrl: todoAvatarUrl(j['avatar_path']),
  );

  final int id;
  final int userId;
  final String name;
  final String body;
  final String createdAt;
  final String? avatarUrl;
}

class TodoChannel {
  const TodoChannel({required this.id, required this.name});
  factory TodoChannel.fromJson(Map<String, dynamic> j) =>
      TodoChannel(id: (j['id'] as num).toInt(), name: '${j['name'] ?? ''}');
  final int id;
  final String name;
}

class TodoBootstrap {
  const TodoBootstrap({
    required this.meId,
    required this.meName,
    this.meDepartment = '',
    this.isAdmin = false,
    required this.statuses,
    required this.departments,
    required this.tasks,
    required this.people,
    required this.channels,
  });

  final int meId;
  final String meName;

  /// Yeni kartta varsayılan departman (web meDept).
  final String meDepartment;

  /// Admin: başlık "Tüm Görevler", diğerleri "Görevlerim" (web).
  final bool isAdmin;

  /// Sıralı: todo, doing, review, done → başlık
  final List<MapEntry<String, String>> statuses;
  final List<String> departments;
  final List<TodoTask> tasks;
  final List<TodoPerson> people;
  final List<TodoChannel> channels;
}
