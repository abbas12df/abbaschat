import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/repositories/chat_repository.dart';
import '../../chat/screens/chat_screen.dart';
import '../../../core/widgets/shimmer_loaders.dart';

class SearchUserScreen extends ConsumerStatefulWidget {
  const SearchUserScreen({super.key});

  @override
  ConsumerState<SearchUserScreen> createState() => _SearchUserScreenState();
}

class _SearchUserScreenState extends ConsumerState<SearchUserScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isLoading = false;
  bool _hasSearched = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _searchUsers() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      setState(() {
        _searchResults = [];
        _hasSearched = false;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasSearched = true;
    });

    try {
      final String capitalizedQuery = query.length > 1
          ? query[0].toUpperCase() + query.substring(1)
          : query.toUpperCase();

      // Search by displayName
      final Future<QuerySnapshot<Map<String, dynamic>>> q1 = FirebaseFirestore
          .instance
          .collection('users')
          .where('displayName', isGreaterThanOrEqualTo: query)
          .where('displayName', isLessThan: '$query\uf8ff')
          .limit(10)
          .get();

      final Future<QuerySnapshot<Map<String, dynamic>>?> q2 =
          (query != capitalizedQuery)
              ? FirebaseFirestore.instance
                  .collection('users')
                  .where('displayName', isGreaterThanOrEqualTo: capitalizedQuery)
                  .where('displayName', isLessThan: '$capitalizedQuery\uf8ff')
                  .limit(10)
                  .get()
              : Future<QuerySnapshot<Map<String, dynamic>>?>.value(null);

      // Search by username
      final String usernameQuery = query.startsWith('@') ? query.substring(1) : query;
      final Future<QuerySnapshot<Map<String, dynamic>>> q3 = FirebaseFirestore
          .instance
          .collection('users')
          .where('username', isGreaterThanOrEqualTo: usernameQuery.toLowerCase())
          .where('username', isLessThan: '${usernameQuery.toLowerCase()}\uf8ff')
          .limit(10)
          .get();

      final results = await Future.wait([q1, q2, q3]);

      final Set<String> seenUids = {};
      final List<Map<String, dynamic>> finalResults = [];
      final currentUid = FirebaseAuth.instance.currentUser?.uid;

      for (final snapshot in results) {
        if (snapshot == null) continue;
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final uid = data['uid'] ?? doc.id;
          if (uid != currentUid && !seenUids.contains(uid)) {
            seenUids.add(uid);
            finalResults.add(data);
          }
        }
      }

      if (mounted) {
        setState(() {
          _searchResults = finalResults;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في البحث: $e')),
        );
      }
    }
  }

  void _startChat(String otherUserId, String otherUserName) async {
    final repo = ref.read(chatRepositoryProvider);
    await repo.createOrGetChatRoom(otherUserId, persist: false);

    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            userName: otherUserName,
            otherUserId: otherUserId,
            isGroup: false,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: TextField(
            controller: _searchController,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _searchUsers(),
            onChanged: (val) {
              if (val.trim().isEmpty && _hasSearched) {
                setState(() {
                  _searchResults = [];
                  _hasSearched = false;
                });
              }
            },
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو اسم المستخدم...',
              hintStyle: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
              border: InputBorder.none,
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchResults = [];
                          _hasSearched = false;
                        });
                      },
                    )
                  : null,
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.search_rounded),
            tooltip: 'بحث',
            onPressed: _searchUsers,
          ),
        ],
      ),
      body: _buildBody(theme),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_isLoading) {
      return const ShimmerUserList();
    }

    if (!_hasSearched && _searchResults.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.person_search_rounded,
                  size: 48,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'البحث عن مستخدمين',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'اكتب اسم الشخص أو اسم المستخدم (@username) لبدء محادثة مشفرة E2EE.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_hasSearched && _searchResults.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 16),
              Text(
                'لم يتم العثور على أي مستخدم',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'تأكد من كتابة الاسم أو اسم المستخدم بشكل صحيح وجرّب مرة أخرى.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _searchResults.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final user = _searchResults[index];
        final displayName = (user['displayName'] as String?)?.trim() ?? 'مستخدم نيسابا';
        final username = user['username'] as String?;
        final photoURL = user['photoURL'] as String?;
        final uid = user['uid'] as String? ?? '';

        return Material(
          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _startChat(uid, displayName),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    backgroundImage: (photoURL != null && photoURL.isNotEmpty && photoURL.startsWith('http'))
                        ? NetworkImage(photoURL)
                        : null,
                    onBackgroundImageError: (photoURL != null && photoURL.isNotEmpty && photoURL.startsWith('http'))
                        ? (exception, stackTrace) {}
                        : null,
                    child: Text(
                      displayName.isNotEmpty ? displayName[0].toUpperCase() : 'م',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (username != null && username.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '@$username',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _startChat(uid, displayName),
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                    label: const Text('محادثة'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
