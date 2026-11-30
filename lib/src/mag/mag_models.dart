/// ARCON MAG verisi (`/api/v1/mag`), webdeki arcon-mag ile aynı kaynak.
library;

int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
DateTime? _d(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

class MagCategory {
  const MagCategory({required this.key, required this.label, this.count = 0});
  factory MagCategory.fromJson(Map<String, dynamic> j) =>
      MagCategory(key: j['key'] as String? ?? '', label: j['label'] as String? ?? '', count: _i(j['count']));
  final String key;
  final String label;
  final int count;
}

/// Liste kartındaki haber özeti.
class MagPostSummary {
  const MagPostSummary({
    required this.id,
    required this.slug,
    required this.title,
    this.excerpt = '',
    this.category = '',
    this.categoryLabel = '',
    this.coverUrl = '',
    this.author = '',
    this.publishedAt,
    this.readingMinutes = 1,
    this.views = 0,
    this.featured = false,
    this.mandatory = false,
    this.eventAt,
    this.eventLocation = '',
    this.read = false,
  });

  factory MagPostSummary.fromJson(Map<String, dynamic> j) => MagPostSummary(
    id: _i(j['id']),
    slug: j['slug'] as String? ?? '',
    title: j['title'] as String? ?? '',
    excerpt: j['excerpt'] as String? ?? '',
    category: j['category'] as String? ?? '',
    categoryLabel: j['category_label'] as String? ?? '',
    coverUrl: j['cover_url'] as String? ?? '',
    author: j['author'] as String? ?? '',
    publishedAt: _d(j['published_at']),
    readingMinutes: _i(j['reading_minutes']).clamp(1, 999),
    views: _i(j['views']),
    featured: j['featured'] == true,
    mandatory: j['mandatory'] == true,
    eventAt: _d(j['event_at']),
    eventLocation: j['event_location'] as String? ?? '',
    read: j['read'] == true,
  );

  final int id;
  final String slug;
  final String title;
  final String excerpt;
  final String category;
  final String categoryLabel;
  final String coverUrl;
  final String author;
  final DateTime? publishedAt;
  final int readingMinutes;
  final int views;
  final bool featured;

  /// Herkesin "okudum" demesi gereken duyuru.
  final bool mandatory;
  final DateTime? eventAt;
  final String eventLocation;
  final bool read;

  MagPostSummary markRead() => MagPostSummary(
    id: id,
    slug: slug,
    title: title,
    excerpt: excerpt,
    category: category,
    categoryLabel: categoryLabel,
    coverUrl: coverUrl,
    author: author,
    publishedAt: publishedAt,
    readingMinutes: readingMinutes,
    views: views,
    featured: featured,
    mandatory: mandatory,
    eventAt: eventAt,
    eventLocation: eventLocation,
    read: true,
  );
}

/// Kategori şeridi öğesi (web menüsüyle aynı sıra): kategori, Marka Haberleri ya da doğrudan haber (CEO → vizyon).
class MagNavItem {
  const MagNavItem({required this.type, required this.key, required this.label, this.count = 0, this.slug = ''});
  factory MagNavItem.fromJson(Map<String, dynamic> j) => MagNavItem(
    type: j['type'] as String? ?? 'category',
    key: j['key'] as String? ?? '',
    label: j['label'] as String? ?? '',
    count: _i(j['count']),
    slug: j['slug'] as String? ?? '',
  );
  final String type; // category | brand_news | post
  final String key;
  final String label;
  final int count;
  final String slug;
}

/// Ana sayfadaki tanıtım slaytı. [link]: `post:slug` ya da `module:arconnect|modules|akademi|idea|people`.
class MagSlide {
  const MagSlide({required this.kicker, required this.title, this.text = '', this.cta = '', this.link = '', this.imageUrl = '', this.bg = ''});
  factory MagSlide.fromJson(Map<String, dynamic> j) => MagSlide(
    kicker: j['kicker'] as String? ?? '',
    title: j['title'] as String? ?? '',
    text: j['text'] as String? ?? '',
    cta: j['cta'] as String? ?? '',
    link: j['link'] as String? ?? '',
    imageUrl: j['image_url'] as String? ?? '',
    bg: j['bg'] as String? ?? '',
  );
  final String kicker;
  final String title;
  final String text;
  final String cta;
  final String link;
  final String imageUrl;
  final String bg;
}

/// Markalardan haber: kaynaktaki başlık + kısa özet; tamamı kaynak sitede.
class MagBrandNews {
  const MagBrandNews({
    required this.id,
    required this.brand,
    required this.title,
    this.titleOrig = '',
    this.translated = false,
    this.summary = '',
    this.imageUrl = '',
    this.logoUrl = '',
    this.source = '',
    this.url = '',
    this.publishedAt,
    this.ago = '',
  });
  factory MagBrandNews.fromJson(Map<String, dynamic> j) => MagBrandNews(
    id: _i(j['id']),
    brand: j['brand'] as String? ?? '',
    title: j['title'] as String? ?? '',
    titleOrig: j['title_orig'] as String? ?? '',
    translated: j['translated'] == true,
    summary: j['summary'] as String? ?? '',
    imageUrl: j['image_url'] as String? ?? '',
    logoUrl: j['logo_url'] as String? ?? '',
    source: j['source'] as String? ?? '',
    url: j['url'] as String? ?? '',
    publishedAt: _d(j['published_at']),
    ago: j['ago'] as String? ?? '',
  );
  final int id;
  final String brand;
  final String title;
  final String titleOrig;
  final bool translated;
  final String summary;
  final String imageUrl;
  final String logoUrl;
  final String source;
  final String url;
  final DateTime? publishedAt;
  final String ago;
}

List<MagBrandNews> magBrandNewsFromJson(Object? v) =>
    ((v as List?) ?? const []).cast<Map>().map((m) => MagBrandNews.fromJson(m.cast<String, dynamic>())).toList();

/// "İçeriden" paylaşımı (fotoğraf + kısa not).
class MagLoopItem {
  const MagLoopItem({required this.id, required this.author, this.initials = '', this.body = '', this.imageUrl = '', this.createdAt});
  factory MagLoopItem.fromJson(Map<String, dynamic> j) => MagLoopItem(
    id: _i(j['id']),
    author: j['author'] as String? ?? '',
    initials: j['initials'] as String? ?? '',
    body: j['body'] as String? ?? '',
    imageUrl: j['image_url'] as String? ?? '',
    createdAt: _d(j['created_at']),
  );
  final int id;
  final String author;
  final String initials;
  final String body;
  final String imageUrl;
  final DateTime? createdAt;
}

List<MagLoopItem> magLoopFromJson(Object? v) =>
    ((v as List?) ?? const []).cast<Map>().map((m) => MagLoopItem.fromJson(m.cast<String, dynamic>())).toList();

class MagPollOption {
  const MagPollOption({required this.id, required this.label, this.votes = 0, this.pct = 0});
  final int id;
  final String label;
  final int votes;
  final int pct;
}

/// "Bu Ayın Sorusu".
class MagPoll {
  const MagPoll({required this.id, required this.question, this.options = const [], this.total = 0, this.myOption = 0});
  factory MagPoll.fromJson(Map<String, dynamic> j) => MagPoll(
    id: _i(j['id']),
    question: j['question'] as String? ?? '',
    options: ((j['options'] as List?) ?? const [])
        .cast<Map>()
        .map((o) => MagPollOption(id: _i(o['id']), label: '${o['label'] ?? ''}', votes: _i(o['votes']), pct: _i(o['pct'])))
        .toList(),
    total: _i(j['total']),
    myOption: _i(j['my_option']),
  );
  final int id;
  final String question;
  final List<MagPollOption> options;
  final int total;
  final int myOption;
  bool get voted => myOption > 0;
}

/// Zaman makinesi: "1 yıl önce bugün" + "N sayı önceki kapak".
class MagTimeMachine {
  const MagTimeMachine({this.onThisDay = const [], this.issuePost, this.issueAgo = 0, this.issueWeek = '', this.issueRange = ''});
  factory MagTimeMachine.fromJson(Map<String, dynamic> j) {
    final ia = j['issue_ago'] is Map ? (j['issue_ago'] as Map).cast<String, dynamic>() : null;
    return MagTimeMachine(
      onThisDay: _posts(j['on_this_day']),
      issuePost: ia != null && ia['post'] is Map ? MagPostSummary.fromJson((ia['post'] as Map).cast<String, dynamic>()) : null,
      issueAgo: ia == null ? 0 : _i(ia['ago']),
      issueWeek: ia == null ? '' : '${ia['week'] ?? ''}',
      issueRange: ia == null ? '' : '${ia['range'] ?? ''}',
    );
  }
  final List<MagPostSummary> onThisDay;
  final MagPostSummary? issuePost;
  final int issueAgo;
  final String issueWeek;
  final String issueRange;
  bool get isEmpty => onThisDay.isEmpty && issuePost == null;
}

/// Webin yeni ana sayfası (yalnızca "Tümü"): slider, marka haberleri, İçeriden, zaman makinesi, anket.
class MagHome {
  const MagHome({this.slides = const [], this.brandNews = const [], this.loop = const [], this.timeMachine = const MagTimeMachine(), this.polls = const []});
  factory MagHome.fromJson(Map<String, dynamic> j) => MagHome(
    slides: ((j['slides'] as List?) ?? const []).cast<Map>().map((m) => MagSlide.fromJson(m.cast<String, dynamic>())).toList(),
    brandNews: magBrandNewsFromJson(j['brand_news']),
    loop: magLoopFromJson(j['loop']),
    timeMachine: j['time_machine'] is Map ? MagTimeMachine.fromJson((j['time_machine'] as Map).cast<String, dynamic>()) : const MagTimeMachine(),
    polls: ((j['polls'] as List?) ?? const []).cast<Map>().map((m) => MagPoll.fromJson(m.cast<String, dynamic>())).toList(),
  );
  final List<MagSlide> slides;
  final List<MagBrandNews> brandNews;
  final List<MagLoopItem> loop;
  final MagTimeMachine timeMachine;
  final List<MagPoll> polls;
}

class MagFeed {
  const MagFeed({
    this.category = 'all',
    this.categories = const [],
    this.nav = const [],
    this.home,
    this.cover,
    this.posts = const [],
    this.tags = const [],
    this.unreadCount = 0,
    this.savedCount = 0,
    this.likedCount = 0,
  });

  factory MagFeed.fromJson(Map<String, dynamic> j) => MagFeed(
    category: j['category'] as String? ?? 'all',
    categories: ((j['categories'] as List?) ?? const []).cast<Map>().map((m) => MagCategory.fromJson(m.cast<String, dynamic>())).toList(),
    nav: ((j['nav'] as List?) ?? const []).cast<Map>().map((m) => MagNavItem.fromJson(m.cast<String, dynamic>())).toList(),
    home: j['home'] is Map ? MagHome.fromJson((j['home'] as Map).cast<String, dynamic>()) : null,
    cover: j['cover'] is Map ? MagPostSummary.fromJson((j['cover'] as Map).cast<String, dynamic>()) : null,
    posts: _posts(j['posts']),
    tags: ((j['tags'] as List?) ?? const []).map((e) => '$e').toList(),
    unreadCount: _i(j['unread_count']),
    savedCount: _i(j['saved_count']),
    likedCount: _i(j['liked_count']),
  );

  final String category;
  final List<MagCategory> categories;

  /// Web menü sırası (yeni sunucu). Boşsa [categories] kullanılır (eski sunucu).
  final List<MagNavItem> nav;

  /// Yeni ana sayfa bölümleri; eski sunucuda null (o zaman kapak kartı gösterilir).
  final MagHome? home;
  final MagPostSummary? cover;
  final List<MagPostSummary> posts;
  final List<String> tags;
  final int unreadCount;
  final int savedCount;
  final int likedCount;
}

List<MagPostSummary> _posts(Object? v) =>
    ((v as List?) ?? const []).cast<Map>().map((m) => MagPostSummary.fromJson(m.cast<String, dynamic>())).toList();

List<MagPostSummary> magPostsFromJson(Object? v) => _posts(v);

extension MagFeedCopy on MagFeed {
  MagFeed copyWith({List<MagPostSummary>? posts, MagPostSummary? cover, int? unreadCount, MagHome? home}) => MagFeed(
    category: category,
    categories: categories,
    nav: nav,
    home: home ?? this.home,
    cover: cover ?? this.cover,
    posts: posts ?? this.posts,
    tags: tags,
    unreadCount: unreadCount ?? this.unreadCount,
    savedCount: savedCount,
    likedCount: likedCount,
  );
}

extension MagHomeCopy on MagHome {
  MagHome withPoll(MagPoll p) => MagHome(
    slides: slides,
    brandNews: brandNews,
    loop: loop,
    timeMachine: timeMachine,
    polls: [for (final x in polls) x.id == p.id ? p : x],
  );
}

/// Haber gövdesinin bir parçası: p, h2, h3, quote, li, img.
class MagBlock {
  const MagBlock({required this.type, this.text = '', this.url = ''});
  factory MagBlock.fromJson(Map<String, dynamic> j) =>
      MagBlock(type: j['type'] as String? ?? 'p', text: j['text'] as String? ?? '', url: j['url'] as String? ?? '');
  final String type;
  final String text;
  final String url;
}

class MagReactionType {
  const MagReactionType({required this.key, required this.emoji});
  final String key;
  final String emoji;
}

class MagPost {
  MagPost({
    required this.summary,
    this.blocks = const [],
    this.tags = const [],
    this.likes = 0,
    this.liked = false,
    this.saved = false,
    this.reactionTypes = const [],
    this.reactions = const {},
    this.myReactions = const {},
    this.acked = false,
    this.ackCount = 0,
    this.webPath = '',
    this.related = const [],
  });

  factory MagPost.fromJson(Map<String, dynamic> j) {
    final p = (j['post'] as Map).cast<String, dynamic>();
    return MagPost(
      summary: MagPostSummary.fromJson(p),
      blocks: ((p['blocks'] as List?) ?? const []).cast<Map>().map((m) => MagBlock.fromJson(m.cast<String, dynamic>())).toList(),
      tags: ((p['tags'] as List?) ?? const []).map((e) => '$e').toList(),
      likes: _i(p['likes']),
      liked: p['liked'] == true,
      saved: p['saved'] == true,
      reactionTypes: ((p['reaction_types'] as List?) ?? const [])
          .cast<Map>()
          .map((m) => MagReactionType(key: '${m['key']}', emoji: '${m['emoji']}'))
          .toList(),
      reactions: _counts(p['reactions']),
      myReactions: ((p['my_reactions'] as List?) ?? const []).map((e) => '$e').toSet(),
      acked: p['acked'] == true,
      ackCount: _i(p['ack_count']),
      webPath: p['web_path'] as String? ?? '',
      related: _posts(j['related']),
    );
  }

  final MagPostSummary summary;
  final List<MagBlock> blocks;
  final List<String> tags;
  int likes;
  bool liked;
  bool saved;
  final List<MagReactionType> reactionTypes;
  Map<String, int> reactions;
  Set<String> myReactions;
  bool acked;
  int ackCount;
  final String webPath;
  final List<MagPostSummary> related;
}

Map<String, int> magCounts(Object? v) => _counts(v);

Map<String, int> _counts(Object? v) {
  if (v is! Map) return {};
  return v.map((k, val) => MapEntry('$k', _i(val)));
}
