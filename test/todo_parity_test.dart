import 'package:arcon_club/src/todo/todo_board_screen.dart';
import 'package:arcon_club/src/todo/todo_card_screen.dart';
import 'package:arcon_club/src/todo/todo_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Web To-Do ile eşitlik: öncelik, çoklu üye (en çok 4 + "+N"), okunmamış yorum, tek dokunuşla tamamla, @öneri.
void main() {
  Map<String, dynamic> task({String priority = 'urgent', int people = 6, int unread = 2}) => {
    'id': 7,
    'title': 'Kampanya görselleri',
    'status': 'todo',
    'priority': priority,
    'tag': 'PAZARLAMA',
    'assignee_id': 1,
    'assignee_ids': [for (var i = 1; i <= people; i++) i],
    'assignees': [
      for (var i = 1; i <= people; i++) {'id': i, 'display_name': 'Kişi $i', 'initials': 'K$i', 'avatar_path': i == 1 ? '/app/uploads/a.jpg' : ''},
    ],
    'comment_count': 3,
    'unread_comment_count': unread,
  };

  test('model web alanlarını okur, avatar adresini tabana göre çözer', () {
    todoAvatarBase = Uri.parse('https://x.test/app/');
    final t = TodoTask.fromJson(task());
    expect(t.priority, 'urgent');
    expect(t.assigneeIds, [1, 2, 3, 4, 5, 6]);
    expect(t.assignees.first.avatarUrl, 'https://x.test/app/uploads/a.jpg');
    expect(t.unreadCommentCount, 2);
    expect(TodoTask.fromJson(task(priority: 'bilinmeyen')).priority, 'normal');
    // Eski yanıt (assignee_ids yok) → tek atanan
    expect(TodoTask.fromJson({'id': 1, 'title': 'x', 'assignee_id': 9}).assigneeIds, [9]);
  });

  test('@etiket sunucunun tanıdığı biçimde', () {
    expect(const TodoPerson(id: 1, name: 'Ayşe Kaya', username: 'ayse.k').handle, 'ayse.k');
    expect(const TodoPerson(id: 2, name: 'Cem Ak', username: 'Cem Ak').handle, 'CemAk');
  });

  testWidgets('kart: öncelik, okunmamış rozet, 4 avatar + "+2", onay kutusu', (t) async {
    todoAvatarBase = null; // ağdan görsel çekmesin
    final m = TodoTask.fromJson(task());
    var toggled = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 360, child: TodoCardTile(task: m, onTap: () {}, onToggleDone: () => toggled++)),
        ),
      ),
    );
    expect(find.text('Acil'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // okunmamış
    expect(find.text('+2'), findsOneWidget);
    await t.tap(find.byIcon(Icons.radio_button_unchecked_rounded));
    expect(toggled, 1);
  });

  testWidgets('@ yazınca kişi önerisi, seçince @kullanici eklenir', (t) async {
    final ctrl = TextEditingController();
    const people = [TodoPerson(id: 1, name: 'Ayşe Kaya', username: 'ayse.k'), TodoPerson(id: 2, name: 'Burak Demir', username: 'burak')];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(children: [TodoMentionSuggestions(controller: ctrl, people: people), TextField(controller: ctrl)]),
        ),
      ),
    );
    ctrl.value = const TextEditingValue(text: 'Bakar mısın @ay', selection: TextSelection.collapsed(offset: 15));
    await t.pump();
    expect(find.text('Ayşe Kaya'), findsOneWidget);
    expect(find.text('Burak Demir'), findsNothing);
    await t.tap(find.text('Ayşe Kaya'));
    await t.pump();
    expect(ctrl.text, 'Bakar mısın @ayse.k ');
    expect(find.text('Ayşe Kaya'), findsNothing); // öneri kapandı
  });
}
