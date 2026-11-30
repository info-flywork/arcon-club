import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../auth/session_controller.dart';
import '../config.dart';
import '../push/push_service.dart';
import '../talk/talk_api.dart';
import '../ui/club/club_common.dart';
import '../ui/mono.dart';
import '../ui/motion.dart';
import '../ui/native_fallback.dart';
import '../ui/skeleton.dart';
import '../i18n/i18n.dart';

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Dizindeki bir kişi (`/api/v1/people`).
class Person {
  Person.fromJson(Map<String, dynamic> j)
    : id = _i(j['id']),
      rosterId = _i(j['roster_id']),
      name = '${j['name'] ?? ''}',
      initials = '${j['initials'] ?? ''}',
      department = '${j['department'] ?? ''}',
      departmentLabel = '${j['department_label'] ?? j['department'] ?? ''}',
      title = '${j['title'] ?? ''}',
      brand = '${j['brand'] ?? ''}',
      brandLabel = '${j['brand_label'] ?? ''}',
      email = '${j['email'] ?? ''}',
      phone = '${j['phone'] ?? ''}',
      phones = [
        for (final x in ((j['phones'] as List?) ?? const [])) '$x',
      ].where((e) => e.isNotEmpty).toList(),
      about = '${j['about'] ?? ''}',
      status = '${j['status'] ?? 'offline'}',
      avatarUrl = j['avatar_url'] as String?,
      isMe = j['is_me'] == true;

  final int id;
  final int rosterId;
  final String name;
  final String initials;

  /// Ham departman (süzgeç); ekranda [departmentLabel].
  final String department;
  final String departmentLabel;
  final String title;
  final String brand;

  /// Tek markaya bağlanabiliyorsa marka adı ("Sensai"); genel / birleşikse boş.
  final String brandLabel;
  final String email;
  final String phone;
  final List<String> phones;
  final String about;
  final String status;
  final String? avatarUrl;
  final bool isMe;

  bool get online => status == 'online';

  /// Web kartındaki satır: "Pazarlama · Sensai"
  String get deptLine => [if (departmentLabel.isNotEmpty) departmentLabel, if (brandLabel.isNotEmpty) brandLabel].join(' · ');

  String get subtitle => [if (title.isNotEmpty) title, if (deptLine.isNotEmpty) deptLine].join(' · ');

  List<String> get allPhones => phones.isNotEmpty ? phones : [if (phone.isNotEmpty) phone];

  bool matches(String q) {
    if (q.isEmpty) return true;
    final hay = '$name $title $department $departmentLabel $brand $brandLabel $email'.toLowerCase();
    return hay.contains(q.toLowerCase());
  }
}

/// ARCON PEOPLE — webdeki arcon-people.php: arama, departman + marka süzgeci, A–Z / Z–A, kişi profili.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({
    super.key,
    required this.session,
    required this.config,
    this.openUserId,
    this.openRosterId,
    this.initialDept,
    this.initialBrand,
  });

  final SessionController session;
  final ArconAppConfig config;

  /// Doluysa liste yüklenince bu kişinin profili açılır (arama sonucu / profil bağlantısı).
  final int? openUserId;

  /// Hesabı olmayan (yalnızca listede) kişi: arcon-people_profil?rid=
  final int? openRosterId;

  /// Web bağlantıları: arcon-people?dept=… / ?marka=…
  final String? initialDept;
  final String? initialBrand;

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  List<Person>? _people;
  List<String> _departments = const [];
  Map<String, String> _deptLabels = const {};
  List<String> _brands = const [];
  bool _canTalk = false;
  late String? _dept = (widget.initialDept ?? '').isEmpty ? null : widget.initialDept;
  late String? _brand = (widget.initialBrand ?? '').isEmpty ? null : widget.initialBrand;
  bool _desc = false;
  String _q = '';
  String? _error;
  bool _openedTarget = false;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final cached = await widget.session.api.cachedPeopleJson();
    if (cached != null && mounted) _apply(cached);
    await _load();
  }

  void _apply(Map<String, dynamic> j) {
    setState(() {
      _people = [for (final p in ((j['people'] as List?) ?? const []).whereType<Map>()) Person.fromJson(p.cast<String, dynamic>())];
      _departments = ((j['departments'] as List?) ?? const []).map((e) => '$e').toList();
      _deptLabels = ((j['department_labels'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', '$v'));
      _brands = ((j['brands'] as List?) ?? const []).map((e) => '$e').toList();
      _canTalk = j['can_talk'] == true;
    });
    if (_openedTarget) return;
    final p = _people!.where((x) {
      if (widget.openUserId != null && widget.openUserId! > 0) return x.id == widget.openUserId;
      if (widget.openRosterId != null && widget.openRosterId! > 0) return x.rosterId == widget.openRosterId;
      return false;
    }).firstOrNull;
    if (p != null) {
      _openedTarget = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPerson(p));
    }
  }

  Future<void> _load({bool force = false}) async {
    try {
      final j = await widget.session.api.peopleJson(force: force);
      if (mounted) _apply(j);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (!mounted) return;
      if (_people == null && serverLacksApi(e)) {
        openWebFallback(context, session: widget.session, config: widget.config, title: tx('ARCON PEOPLE'), path: 'arcon-people');
        return;
      }
      setState(() => _error = e.message);
    }
  }

  List<Person> get _visible {
    final list = [
      for (final p in _people ?? const <Person>[])
        if ((_dept == null || p.department == _dept) && (_brand == null || p.brandLabel == _brand) && p.matches(_q)) p,
    ];
    return _desc ? list.reversed.toList() : list;
  }

  String _deptLabel(String d) => _deptLabels[d] ?? d;

  Future<void> _openPerson(Person p) async {
    final dept = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PersonProfileScreen(
          session: widget.session,
          config: widget.config,
          person: p,
          canTalk: _canTalk,
          team: [for (final x in _people ?? const <Person>[]) if (x.department == p.department && x != p) x],
          onOpenPerson: (x) => _openPerson(x),
        ),
      ),
    );
    // "Departmanı gör" → listede o departman
    if (dept != null && mounted) {
      setState(() {
        _dept = dept;
        _brand = null;
        _q = '';
        _search.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final people = _people;
    final visible = _visible;
    final pad = MediaQuery.paddingOf(context);
    final grouped = _q.isEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _topBar(c),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _q = v.trim()),
                  textInputAction: TextInputAction.search,
                  style: c.text(15, weight: FontWeight.w500),
                  cursorColor: c.ink,
                  keyboardAppearance: c.dark ? Brightness.dark : Brightness.light,
                  decoration: c.input(
                    tx('İsim, unvan, departman veya marka ara…'),
                    Icons.search_rounded,
                    suffix: _q.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
                            onPressed: () {
                              _search.clear();
                              setState(() => _q = '');
                            },
                          ),
                  ),
                ),
              ),
              if (_departments.isNotEmpty || _brands.isNotEmpty) _filters(c),
              Expanded(
                child: RefreshIndicator(
                  color: c.ink,
                  backgroundColor: c.bg,
                  onRefresh: () => _load(force: true),
                  child: people == null
                      ? (_error == null
                            ? const SkeletonList(count: 9)
                            : ListView(
                                children: [
                                  const SizedBox(height: 120),
                                  Center(child: Text(_error!, style: c.text(14, color: c.muted))),
                                ],
                              ))
                      : visible.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 90),
                            Icon(Icons.person_search_outlined, size: 36, color: c.faint),
                            const SizedBox(height: 8),
                            Text(tx('Sonuç yok'), textAlign: TextAlign.center, style: c.text(15, weight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              tx('Farklı bir arama, departman ya da marka dene.'),
                              textAlign: TextAlign.center,
                              style: c.text(13, color: c.muted),
                            ),
                          ],
                        )
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.only(bottom: 24 + pad.bottom),
                          itemCount: visible.length + 1,
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
                                child: Text(
                                  _dept == null && _brand == null && _q.isEmpty
                                      ? tx('Dior’dan Sensai’ye 20 global premium markayı Türkiye’de yaşatan ekiple tanış.')
                                      : tx('{0} kişi', [visible.length]),
                                  style: c.text(12.5, color: c.muted, height: 1.4),
                                ),
                              );
                            }
                            final p = visible[i - 1];
                            final letter = p.name.isEmpty ? '#' : trUpper(p.name.characters.first);
                            final prev = i == 1 ? null : visible[i - 2];
                            final newLetter = prev == null || trUpper(prev.name.isEmpty ? '#' : prev.name.characters.first) != letter;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (newLetter && grouped)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                                    child: Text(letter, style: c.text(12, weight: FontWeight.w800, color: c.muted)),
                                  ),
                                _row(c, p),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(ArconMono c) {
    final n = _people?.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: tx('Geri'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back_rounded, color: c.ink),
          ),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'ARCON '),
                TextSpan(text: 'PEOPLE', style: TextStyle(color: c.ink)),
              ],
            ),
            maxLines: 1,
            style: c.text(19, weight: FontWeight.w800, spacing: 0.4),
          ),
          if (n != null) ...[const SizedBox(width: 8), Text(tx('{0} kişi', [n]), style: c.text(12.5, color: c.muted))],
          const Spacer(),
          // Web: Sırala A–Z / Z–A
          TextButton.icon(
            onPressed: () => setState(() => _desc = !_desc),
            style: TextButton.styleFrom(foregroundColor: c.ink),
            icon: const Icon(Icons.swap_vert_rounded, size: 18),
            label: Text(_desc ? 'Z–A' : 'A–Z', style: c.text(13, weight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  /// Web gibi tek satır: Tümü · departmanlar | markalar (marka ikinci dokunuşta kalkar).
  Widget _filters(ArconMono c) {
    Widget chip(String label, bool sel, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: sel ? c.ink : c.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: sel ? c.ink : c.line),
        ),
        child: Text(trUpper(label), style: c.text(11, weight: FontWeight.w700, color: sel ? c.bg : c.ink, spacing: 0.4)),
      ),
    );

    return Container(
      height: 50,
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        children: [
          chip(
            tx('Tümü'),
            _dept == null && _brand == null,
            () => setState(() {
              _dept = null;
              _brand = null;
            }),
          ),
          for (final d in _departments) ...[
            const SizedBox(width: 6),
            chip(_deptLabel(d), _dept == d, () => setState(() => _dept = _dept == d ? null : d)),
          ],
          if (_brands.isNotEmpty) ...[
            const SizedBox(width: 10),
            Center(child: Container(width: 1, height: 22, color: c.line)),
            const SizedBox(width: 4),
          ],
          for (final b in _brands) ...[
            const SizedBox(width: 6),
            chip(b, _brand == b, () => setState(() => _brand = _brand == b ? null : b)),
          ],
        ],
      ),
    );
  }

  Widget _row(ArconMono c, Person p) => InkWell(
    onTap: () => _openPerson(p),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
      child: Row(
        children: [
          PersonAvatar(person: p, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(15, weight: FontWeight.w700)),
                    ),
                    if (p.isMe) ...[const SizedBox(width: 6), Text(tx('(sen)'), style: c.text(12, color: c.muted))],
                  ],
                ),
                Text(
                  p.title.isNotEmpty ? p.title : tx('Unvan belirtilmemiş'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: c.text(12.5, color: c.muted),
                ),
                if (p.deptLine.isNotEmpty)
                  Text(p.deptLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.text(12, weight: FontWeight.w600, color: c.faint)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.faint),
        ],
      ),
    ),
  );
}

/// Fotoğraf ya da baş harfler + çevrim içi noktası.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.person, this.size = 44});
  final Person person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final initials = Center(
      child: Text(person.initials, style: c.text(size * 0.34, weight: FontWeight.w700, color: c.bg, height: 1)),
    );
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle),
            child: person.avatarUrl == null
                ? initials
                : CachedNetworkImage(memCacheWidth: 240, imageUrl: person.avatarUrl!, fit: BoxFit.cover, errorWidget: (_, _, _) => initials),
          ),
          if (person.online)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: size * 0.28,
                height: size * 0.28,
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E),
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bg, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Kişi profili (web arcon-people_profil): kimlik, Mesaj / E-posta / Ara, Hakkında, İletişim,
/// Departman ("Departmanı gör" listeye döner ve süzer), Ekibinden kişiler, Kullandığı modüller.
class PersonProfileScreen extends StatefulWidget {
  const PersonProfileScreen({
    super.key,
    required this.session,
    required this.config,
    required this.person,
    required this.canTalk,
    required this.team,
    required this.onOpenPerson,
  });

  final SessionController session;
  final ArconAppConfig config;
  final Person person;
  final bool canTalk;

  /// Aynı departmandaki diğer kişiler.
  final List<Person> team;
  final void Function(Person) onOpenPerson;

  @override
  State<PersonProfileScreen> createState() => _PersonProfileScreenState();
}

class _PersonProfileScreenState extends State<PersonProfileScreen> {
  List<({String name, String path})>? _modules;
  bool _allMods = false;

  @override
  void initState() {
    super.initState();
    if (widget.person.id > 0) _loadModules();
  }

  Future<void> _loadModules() async {
    try {
      final j = await widget.session.api.peopleProfile(widget.person.id);
      if (!mounted) return;
      setState(
        () => _modules = [
          for (final m in ((j['modules'] as List?) ?? const []).whereType<Map>()) (name: '${m['name'] ?? ''}', path: '${m['path'] ?? ''}'),
        ],
      );
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      if (mounted) setState(() => _modules = const []); // eski sunucu: bölüm boş kalır
    }
  }

  /// ARCONNECT'te birebir sohbeti açar (bildirimlerin kullandığı "kanalı aç" yolu).
  Future<void> _message() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final api = TalkApi(arcon: widget.session.api, baseUrl: widget.config.apiBase);
      final ch = await api.openDm(widget.person.id);
      if (ch != null) PushService.requestOpenTalk(ch.id);
    } on ArconApiException catch (e) {
      await widget.session.handleError(e);
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tx('{0} kopyalandı', [label]))));
  }

  Widget _card(ArconMono c, IconData icon, String title, List<Widget> children, {Widget? trailing}) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: c.ink),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: c.text(15, weight: FontWeight.w800))),
            ?trailing,
          ],
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = ArconMono.of(context);
    final p = widget.person;
    final pad = MediaQuery.paddingOf(context);
    final phones = p.allPhones;

    Widget action(IconData icon, String label, VoidCallback? onTap, {bool solid = false}) => Expanded(
      child: Opacity(
        opacity: onTap == null ? 0.35 : 1,
        child: PressScale(
          child: Material(
            color: solid ? c.ink : c.field,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: solid ? c.ink : c.line),
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    Icon(icon, size: 22, color: solid ? c.bg : c.ink),
                    const SizedBox(height: 6),
                    Text(label, style: c.text(12, weight: FontWeight.w700, color: solid ? c.bg : c.ink)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Widget contact(IconData icon, String value, String label, VoidCallback onTap) => InkWell(
      onTap: onTap,
      onLongPress: () => _copy(label, value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.muted),
            const SizedBox(width: 12),
            Expanded(child: Text(value, style: c.text(14.5, weight: FontWeight.w500))),
          ],
        ),
      ),
    );

    final mods = _modules;
    final shownMods = mods == null ? const <({String name, String path})>[] : (_allMods ? mods : mods.take(8).toList());
    final team = widget.team.take(5).toList();
    final teamExtra = widget.team.length - team.length;

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Row(
                children: [
                  IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: c.ink)),
                  Text(tx('Kişiler'), style: c.text(15, weight: FontWeight.w700)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(20, 6, 20, 24 + pad.bottom),
                children: [
                  Center(child: PersonAvatar(person: p, size: 96)),
                  const SizedBox(height: 14),
                  Text(p.name, textAlign: TextAlign.center, style: c.text(23, weight: FontWeight.w800, spacing: -0.4)),
                  if (p.title.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(p.title, textAlign: TextAlign.center, style: c.text(14.5, weight: FontWeight.w600, color: c.muted)),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      if (p.departmentLabel.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.apartment_rounded, size: 15, color: c.muted),
                            const SizedBox(width: 4),
                            Text(p.departmentLabel, style: c.text(12.5, color: c.muted)),
                          ],
                        ),
                      if (p.brandLabel.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.auto_awesome_outlined, size: 15, color: c.muted),
                            const SizedBox(width: 4),
                            Text(tx('Marka: {0}', [p.brandLabel]), style: c.text(12.5, color: c.muted)),
                          ],
                        ),
                      if (p.online)
                        Text(tx('Çevrim içi'), style: c.text(12.5, weight: FontWeight.w600, color: const Color(0xFF16A34A))),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      action(
                        Icons.chat_bubble_outline_rounded,
                        tx('Mesaj gönder'),
                        (widget.canTalk && p.id > 0 && !p.isMe) ? _message : null,
                        solid: true,
                      ),
                      const SizedBox(width: 8),
                      action(Icons.mail_outline_rounded, tx('E-posta'), p.email.isEmpty ? null : () => launchUrl(Uri(scheme: 'mailto', path: p.email))),
                      const SizedBox(width: 8),
                      action(
                        Icons.call_outlined,
                        tx('Ara'),
                        phones.isEmpty ? null : () => launchUrl(Uri(scheme: 'tel', path: phones.first.replaceAll(' ', ''))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (p.about.isNotEmpty)
                    _card(c, Icons.info_outline_rounded, tx('Hakkında'), [Text(p.about, style: c.text(14.5, height: 1.55))]),
                  _card(c, Icons.mail_outline_rounded, tx('İletişim'), [
                    if (p.email.isEmpty && phones.isEmpty) Text(tx('İletişim bilgisi yok'), style: c.text(13.5, color: c.muted)),
                    if (p.email.isNotEmpty)
                      contact(Icons.mail_outline_rounded, p.email, tx('E-posta'), () => launchUrl(Uri(scheme: 'mailto', path: p.email))),
                    for (final ph in phones)
                      contact(Icons.call_outlined, ph, tx('Telefon'), () => launchUrl(Uri(scheme: 'tel', path: ph.replaceAll(' ', '')))),
                    if (p.email.isNotEmpty || phones.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(tx('Kopyalamak için basılı tut'), style: c.text(11.5, color: c.faint)),
                    ],
                  ]),
                  if (p.departmentLabel.isNotEmpty)
                    _card(
                      c,
                      Icons.apartment_rounded,
                      tx('Departman'),
                      [
                        Text(p.departmentLabel, style: c.text(16, weight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(p.department),
                          child: Text(tx('Departmanı gör →'), style: c.text(13.5, weight: FontWeight.w700, color: c.muted)),
                        ),
                      ],
                    ),
                  _card(
                    c,
                    Icons.groups_outlined,
                    tx('Ekibinden Kişiler'),
                    [
                      if (team.isEmpty)
                        Text(tx('Aynı departmanda başka kişi yok.'), style: c.text(13.5, color: c.muted))
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final t in team)
                              Tooltip(
                                message: t.name,
                                child: GestureDetector(
                                  onTap: () => widget.onOpenPerson(t),
                                  child: PersonAvatar(person: t, size: 46),
                                ),
                              ),
                            if (teamExtra > 0)
                              GestureDetector(
                                onTap: () => Navigator.of(context).pop(p.department),
                                child: Container(
                                  width: 46,
                                  height: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.line), color: c.bg),
                                  child: Text('+$teamExtra', style: c.text(13, weight: FontWeight.w800)),
                                ),
                              ),
                          ],
                        ),
                    ],
                    trailing: widget.team.isEmpty
                        ? null
                        : GestureDetector(
                            onTap: () => Navigator.of(context).pop(p.department),
                            child: Text(tx('Tümünü gör →'), style: c.text(12.5, weight: FontWeight.w700, color: c.muted)),
                          ),
                  ),
                  if (p.id > 0)
                    _card(c, Icons.apps_rounded, tx('Kullandığı modüller'), [
                      if (mods == null)
                        const SizedBox(height: 40, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                      else if (mods.isEmpty)
                        Text(tx('Bu kişiye henüz açık modül yok.'), style: c.text(13.5, color: c.muted))
                      else ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final m in shownMods)
                              GestureDetector(
                                onTap: m.path.isEmpty
                                    ? null
                                    : () => clubOpen(context, session: widget.session, config: widget.config, path: m.path, title: m.name),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: c.bg,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: c.line),
                                  ),
                                  child: Text(m.name, style: c.text(12.5, weight: FontWeight.w600)),
                                ),
                              ),
                          ],
                        ),
                        if (mods.length > 8)
                          TextButton(
                            onPressed: () => setState(() => _allMods = !_allMods),
                            style: TextButton.styleFrom(foregroundColor: c.ink, padding: EdgeInsets.zero),
                            child: Text(
                              _allMods ? tx('Daha az göster') : tx('Daha fazla gör (+{0})', [mods.length - 8]),
                              style: c.text(13, weight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
