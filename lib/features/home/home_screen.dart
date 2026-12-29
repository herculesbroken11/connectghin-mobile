import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../app/design_tokens.dart';
import '../../app/router/app_paths.dart';
import '../../app/session/auth_session.dart';
import '../../core/golf/handicap.dart';
import '../../core/network/api_user_message.dart';
import '../../core/premium/effective_premium.dart';
import '../../core/widgets/cg_app_logo.dart';
import '../../core/widgets/cg_brand_header.dart';
import '../../core/widgets/google_mark.dart';
import '../../data/api_profile.dart';
import '../auth/widgets/auth_multi_login_widgets.dart';
import '../matches/data/matches_api.dart';
import '../membership/premium_benefits.dart';
import '../messages/data/inbox_realtime_tick.dart';
import '../messages/data/messages_api.dart';
import '../notifications/data/notifications_api.dart';
import '../player_ratings/data/player_ratings_api.dart';
import '../profiles/data/profiles_api.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _loading = true;
  int _matchCount = 0;
  int _convCount = 0;
  int _unreadNotifications = 0;
  List<ApiGolferCard> _recent = [];

  /// From `GET /profiles/me` â†’ `profileCompletionPercent` (see backend `computeProfileCompletionPercent`).
  int? _profileCompletionPercent;
  bool _isGhinVerified = false;
  InboxRealtimeTick? _inboxTick;
  String? _profileDisplayName;
  bool _expiredPromptShown = false;
  /// Effective Premium (store or admin override) from `GET /profiles/me`.
  bool _isPremium = false;
  GolferRatingSummary _ratingSummary = const GolferRatingSummary();
  bool _ratingsLoaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _inboxTick ??= context.read<InboxRealtimeTick>()..addListener(_onInboxPing);
  }

  @override
  void dispose() {
    _inboxTick?.removeListener(_onInboxPing);
    super.dispose();
  }

  void _onInboxPing() {
    if (!mounted) return;
    unawaited(_load());
  }

  Future<void> _load() async {
    final session = context.read<AuthSession>();
    final t = session.accessToken;
    final uid = session.userId;
    if (t == null || uid == null) return;
    try {
      final results = await Future.wait<Object>([
        MatchesApi(session.apiClient).list(t),
        MessagesApi(session.apiClient).listConversations(t),
        ProfilesApi(session.apiClient).getMe(t),
        session.authApi.me(t),
        PlayerRatingsApi(session.apiClient)
            .listForUser(t, uid, status: 'approved', pageSize: 2)
            .catchError((_) => <String, dynamic>{}),
      ]);
      final notificationsRaw = await NotificationsApi(session.apiClient)
          .listNotifications(t)
          .catchError((_) => <dynamic>[]);
      final matchesRaw = results[0] as List<dynamic>;
      final convRaw = results[1] as List<dynamic>;
      final profileJson = results[2] as Map<String, dynamic>;
      final authMe = results[3] as Map<String, dynamic>;
      final ratingsJson = results[4] as Map<String, dynamic>;
      final unread = notificationsRaw.where((e) {
        if (e is! Map) return false;
        return e['isRead'] != true;
      }).length;
      final user = profileJson['user'];
      String? username;
      if (user is Map<String, dynamic>) {
        username = user['username'] as String?;
      }
      final displayName = profileJson['displayName'] as String? ?? username;
      final recent = <ApiGolferCard>[];
      for (final e in matchesRaw) {
        final card = ApiGolferCard.fromMatch(e as Map<String, dynamic>, uid);
        if (card != null) recent.add(card);
      }
      final pct = profileJson['profileCompletionPercent'];
      final verified = profileJson['isGHINVerified'] == true;
      final ratingSummary = GolferRatingSummary.fromJson(
        ratingsJson['profileSummary'] as Map<String, dynamic>?,
      );
      if (mounted) {
        setState(() {
          _matchCount = matchesRaw.length;
          _convCount = convRaw.length;
          _unreadNotifications = unread;
          _recent = recent.take(3).toList();
          _profileCompletionPercent = pct is int ? pct : int.tryParse('$pct');
          _isGhinVerified = verified;
          _profileDisplayName = displayName;
          _isPremium = isEffectivePremiumFromJson(profileJson);
          _ratingSummary = ratingSummary;
          _ratingsLoaded = true;
          _loading = false;
        });
        final membershipStatus = authMe['membershipStatus']?.toString();
        final membershipType = authMe['membershipType']?.toString();
        final effectivePremium =
            authMe['isPremium'] == true || _isPremium;
        if (!_expiredPromptShown &&
            !effectivePremium &&
            membershipStatus == 'EXPIRED' &&
            membershipType == 'PREMIUM' &&
            mounted) {
          _expiredPromptShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            context.push(AppPaths.appSubscriptionExpired);
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _profileCompletionPercent = null;
          _profileDisplayName = null;
        });
      }
    }
  }

  Future<void> _openNotifications() async {
    await context.push(AppPaths.appNotifications);
    if (!mounted) return;
    // Refresh badge after inbox read/mark-all actions.
    await _refreshUnreadNotifications();
  }

  Future<void> _refreshUnreadNotifications() async {
    final session = context.read<AuthSession>();
    final t = session.accessToken;
    if (t == null) return;
    try {
      final raw =
          await NotificationsApi(session.apiClient).listNotifications(t);
      final unread = raw.where((e) {
        if (e is! Map) return false;
        return e['isRead'] != true;
      }).length;
      if (mounted) setState(() => _unreadNotifications = unread);
    } catch (_) {
      // Keep last known badge state on refresh failure.
    }
  }

  Future<void> _openChat(ApiGolferCard g) async {
    final session = context.read<AuthSession>();
    final t = session.accessToken;
    if (t == null) return;
    try {
      final conv = await MessagesApi(session.apiClient)
          .startConversation(accessToken: t, otherUserId: g.userId);
      final id = conv['id'] as String;
      if (mounted) {
        await context.push<String>(
          '${AppPaths.appMessages}/$id'
          '?peer=${Uri.encodeComponent(g.userId)}'
          '&name=${Uri.encodeComponent(g.displayName)}',
        );
        if (mounted) await _load();
      }
    } catch (e) {
      if (mounted) {
        showApiErrorSnackBar(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AuthSession>();
    final firstName = _firstNameFromDisplay(_profileDisplayName);
    return ColoredBox(
      color: CgColors.cream,
      child: RefreshIndicator(
        color: CgColors.green700,
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: CgBrandHeader(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CgAuthBrandMark(
                          size: 92,
                          variant: CgAppLogoVariant.full,
                          plate: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Connectghin',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(
                                      color: CgColors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _loading
                                    ? 'Loading your profile...'
                                    : 'Welcome back, $firstName',
                                style: TextStyle(
                                  color: CgColors.white.withValues(alpha: 0.9),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Ready for your next round?',
                                style: TextStyle(
                                  color: CgColors.premiumGoldLight
                                      .withValues(alpha: 0.95),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: _openNotifications,
                          style: IconButton.styleFrom(
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.14),
                            foregroundColor: CgColors.white,
                          ),
                          icon: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              const Icon(Icons.notifications_none_rounded,
                                  size: 24),
                              if (_unreadNotifications > 0)
                                Positioned(
                                  right: -1,
                                  top: -1,
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: CgColors.premiumGold,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (session.lastSignInMethod != null) ...[
                      const SizedBox(height: 14),
                      _SignInMethodChip(
                          method: session.lastSignInMethod!, onDark: true),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _StatCard(
                            value: '$_matchCount',
                            label: 'Matches',
                            bg: Colors.white.withValues(alpha: 0.12),
                            fg: CgColors.white,
                            accent: CgColors.premiumGold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _StatCard(
                            value: '$_convCount',
                            label: 'Conversations',
                            bg: Colors.white.withValues(alpha: 0.12),
                            fg: CgColors.white,
                            accent: CgColors.premiumGoldLight,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _StatCard(
                            value: '-',
                            label: 'Profile Views',
                            bg: Colors.white.withValues(alpha: 0.12),
                            fg: CgColors.white,
                            accent: CgColors.green100,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (session.lastSignInMethod == 'email')
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Material(
                    color: CgColors.white,
                    borderRadius: BorderRadius.circular(16),
                    elevation: 0,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => context.push(AppPaths.appChangePassword),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: CgColors.gray200),
                          boxShadow: CgShadows.soft,
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.key_rounded,
                                color: CgColors.green700, size: 22),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Update your password anytime in account security.',
                                style: TextStyle(
                                    fontSize: 13,
                                    color: CgColors.gray700,
                                    height: 1.35),
                              ),
                            ),
                            Icon(Icons.chevron_right, color: CgColors.gray400),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_profileCompletionPercent != null &&
                _profileCompletionPercent! < 100)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFF8E8), Color(0xFFF7F4EC)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: CgColors.premiumGold.withValues(alpha: 0.45)),
                      boxShadow: CgShadows.soft,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: CgColors.premiumGold.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.golf_course,
                              color: CgColors.premiumGoldDark, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Complete your profile',
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: CgColors.gray900),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                !_isGhinVerified
                                    ? 'Get Handicap Verified to stand out on the course'
                                    : 'Add photos and details to hit 100%',
                                style: const TextStyle(
                                    fontSize: 12, color: CgColors.gray600),
                              ),
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: ((_profileCompletionPercent ?? 0)
                                          .clamp(0, 100)) /
                                      100.0,
                                  minHeight: 7,
                                  backgroundColor: CgColors.yellow100,
                                  color: CgColors.premiumGold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${_profileCompletionPercent!.clamp(0, 100)}% complete',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: CgColors.yellow800),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () =>
                              context.push(AppPaths.appCompleteProfile),
                          style: TextButton.styleFrom(
                            backgroundColor: CgColors.green700,
                            foregroundColor: CgColors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('Complete'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Recent Matches',
                        style: Theme.of(context).textTheme.titleLarge),
                    TextButton(
                      onPressed: () => context.go(AppPaths.appMatches),
                      child: const Text('View all',
                          style: TextStyle(
                              color: CgColors.green700, fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              sliver: SliverList.separated(
                itemCount: _recent.isEmpty ? 1 : _recent.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  if (_recent.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          _loading
                              ? 'Loading...'
                              : 'No matches yet - try Connect!',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    );
                  }
                  final m = _recent[i];
                  final img = m.imageUrl ?? '';
                  final ageStr = m.age != null ? '${m.age}' : '';
                  final hcp = m.handicap != null ? '${formatHandicap(m.handicap!)} HCP' : '';
                  return Material(
                    color: CgColors.white,
                    borderRadius: BorderRadius.circular(12),
                    elevation: 1,
                    shadowColor: Colors.black12,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _openChat(m),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            _Avatar(url: img, verified: m.verified),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(m.displayName,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w500,
                                              color: CgColors.gray900)),
                                      if (ageStr.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Text(ageStr,
                                            style: const TextStyle(
                                                fontSize: 14,
                                                color: CgColors.gray500)),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      if (hcp.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: CgColors.gray100,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(hcp,
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  color: CgColors.gray700)),
                                        ),
                                      if (hcp.isNotEmpty)
                                        const SizedBox(width: 8),
                                      const Text('Open chat',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: CgColors.gray500)),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right,
                                color: CgColors.gray400),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Text('Your Player Ratings',
                    style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.all(24),
              sliver: SliverToBoxAdapter(
                child: _HomePlayerRatingsCard(
                  loaded: _ratingsLoaded,
                  summary: _ratingSummary,
                  onView: () {
                    final uid = context.read<AuthSession>().userId;
                    if (uid == null || uid.isEmpty) return;
                    context.push(
                      '${AppPaths.appPlayerRatings}?userId=${Uri.encodeComponent(uid)}',
                    );
                  },
                ),
              ),
            ),
            if (!_isPremium)
              SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.all(Radius.circular(16)),
                    gradient: const LinearGradient(
                      colors: CgColors.headerGradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: CgShadows.card,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.workspace_premium_rounded,
                              color: CgColors.premiumGold, size: 22),
                          const SizedBox(width: 8),
                          const Text(
                            'Upgrade to Premium',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: CgColors.white),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        PremiumBenefits.homePromoSubtitle,
                        style: TextStyle(
                            fontSize: 14,
                            color: CgColors.white.withValues(alpha: 0.9)),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: TextButton(
                          onPressed: () => context.push(AppPaths.appMembership),
                          style: TextButton.styleFrom(
                            backgroundColor: CgColors.white,
                            foregroundColor: CgColors.green700,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('See Premium Benefits',
                              style: TextStyle(fontWeight: FontWeight.w500)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _firstNameFromDisplay(String? raw) {
    final t = raw?.trim();
    if (t == null || t.isEmpty) return 'there';
    final parts = t.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return 'there';
    return parts.first;
  }
}

class _SignInMethodChip extends StatelessWidget {
  const _SignInMethodChip({required this.method, this.onDark = false});

  final String method;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    late final String label;
    late final Widget icon;
    switch (method) {
      case 'google':
        label = 'Signed in with Google';
        icon = const GoogleMark(size: 15);
        break;
      case 'apple':
        label = 'Signed in with Apple';
        icon = Icon(Icons.apple,
            size: 17, color: onDark ? CgColors.white : CgColors.gray900);
        break;
      default:
        label = 'Signed in with email';
        icon = Icon(Icons.mail_outline,
            size: 17, color: onDark ? CgColors.white : CgColors.gray700);
        break;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.12) : CgColors.gray100,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
            color: onDark
                ? Colors.white.withValues(alpha: 0.25)
                : CgColors.gray300),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: onDark ? CgColors.white : CgColors.gray700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.value,
    required this.label,
    required this.bg,
    required this.fg,
    this.accent,
  });

  final String value;
  final String label;
  final Color bg;
  final Color fg;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: (accent ?? fg).withValues(alpha: 0.35)),
      ),
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: accent ?? fg)),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: fg.withValues(alpha: 0.9)),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.verified});

  final String url;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 56,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: url.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: url, width: 56, height: 56, fit: BoxFit.cover)
                : Container(
                    width: 56,
                    height: 56,
                    color: CgColors.gray200,
                    child: const Icon(Icons.person)),
          ),
          if (verified)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                    color: CgColors.blue600, shape: BoxShape.circle),
                child: const Icon(Icons.check, size: 12, color: CgColors.white),
              ),
            ),
        ],
      ),
    );
  }
}

class _HomePlayerRatingsCard extends StatelessWidget {
  const _HomePlayerRatingsCard({
    required this.loaded,
    required this.summary,
    required this.onView,
  });

  final bool loaded;
  final GolferRatingSummary summary;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final has = summary.hasRating;
    return Material(
      color: CgColors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onView,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: CgColors.gray200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!loaded)
                const Text(
                  'Loading ratings…',
                  style: TextStyle(color: CgColors.gray500, fontSize: 14),
                )
              else if (!has)
                const Text(
                  'No player ratings yet.',
                  style: TextStyle(color: CgColors.gray600, fontSize: 15),
                )
              else ...[
                Text(
                  'Average rating: ${summary.averageRating!.toStringAsFixed(1)}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CgColors.gray900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Ratings: ${summary.reviewCount}',
                  style: const TextStyle(fontSize: 14, color: CgColors.gray600),
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'View ratings',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: CgColors.green700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}