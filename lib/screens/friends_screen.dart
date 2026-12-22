import 'dart:async';
import '../widgets/ui_kit.dart';
import '../theme/motion.dart';
import 'package:flutter/material.dart';
import '../widgets/espere_header.dart';
import '../widgets/split_switcher.dart';
import '../theme/app_theme.dart';
import '../widgets/nav_space.dart';
import '../widgets/espere_action_button.dart';
import '../widgets/espere_swipe_action.dart';
import '../services/api_service.dart';
import '../services/cache_service.dart';
import '../services/connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/safety_sheets.dart';
import '../widgets/spring_menu.dart';
import '../widgets/user_avatar.dart';
import 'split_group_detail_screen.dart';
import '../widgets/icon_color_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../utils/app_toast.dart';
import '../widgets/espere_back_button.dart';
import '../widgets/thanos_snap_widget.dart';

class FriendsScreen extends StatefulWidget {
  final VoidCallback? onBack;

  const FriendsScreen({super.key, this.onBack});

  @override
  State<FriendsScreen> createState() => FriendsScreenState();
}

class FriendsScreenState extends State<FriendsScreen> with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  List<Map<String, dynamic>> _friends = [];
  List<Map<String, dynamic>> _pendingReceived = [];
  List<Map<String, dynamic>> _pendingSent = [];
  final Map<int, GlobalKey<ThanosSnapWidgetState>> _friendSnapKeys = {};
  List<Map<String, dynamic>> _groupInvitations = [];
  List<int> _selectedFriendIds = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _loadData() async {
    // 1. Load from cache immediately
    final cached = await CacheService.getCachedFriends();
    if (cached != null && mounted) {
      setState(() {
        _friends = List<Map<String, dynamic>>.from(cached['friends'] ?? []);
        _pendingReceived = List<Map<String, dynamic>>.from(cached['pending_received'] ?? []);
        _pendingSent = List<Map<String, dynamic>>.from(cached['pending_sent'] ?? []);
        _isLoading = false;
      });
    } else {
      setState(() => _isLoading = true);
    }

    // 2. Fetch from network
    final friendsResult = await ApiService.getFriends();
    final invitationsResult = await ApiService.getGroupInvitations();

    if (!mounted) return;

    setState(() {
      _isLoading = false;
      if (friendsResult.isSuccess) {
        _friends = List<Map<String, dynamic>>.from(friendsResult.data!['friends']);
        _pendingReceived = List<Map<String, dynamic>>.from(friendsResult.data!['pending_received']);
        _pendingSent = List<Map<String, dynamic>>.from(friendsResult.data!['pending_sent']);

        // Save to cache
        CacheService.cacheFriends(friendsResult.data!);
      }
      if (invitationsResult.isSuccess) {
        _groupInvitations = invitationsResult.data!;
      }
    });
  }

  void reload() => _loadData();

  Future<void> _removeFriend(GlobalKey<ThanosSnapWidgetState> snapKey, int friendId, String name) async {
    final res = await ApiService.removeFriend(friendId);
    if (!mounted) return;

    if (res.isSuccess) {
      await snapKey.currentState?.startSnap();
      if (!mounted) return;
      setState(() {
        _friends.removeWhere((f) => f['id'] == friendId);
        _selectedFriendIds.remove(friendId);
      });
      AppToast.success(context, '$name removed from friends.');
    } else {
      AppToast.error(context, res.error ?? 'Failed to remove friend.');
      _loadData(); // Refresh to restore UI
    }
  }

  Future<void> _friendSafety(GlobalKey<ThanosSnapWidgetState> snapKey, String picked, Map<String, dynamic> f) async {
    final person = Person.of(f);
    if (person == null || !await handleSafetyMenu(context, picked, person) || !mounted) return;
    await snapKey.currentState?.startSnap();
    if (!mounted) return;
    setState(() {
      _friends.removeWhere((x) => x['id'] == person.id);
      _selectedFriendIds.remove(person.id);
    });
    _loadData();
  }

  void _inviteFriend() {
    final emailController = TextEditingController();
    bool isInviting = false;
    bool isSearching = false;
    List<dynamic> searchResults = [];
    Timer? debounce;

    void onSearchChanged(String query, void Function(void Function()) setState) {
      if (debounce?.isActive ?? false) debounce!.cancel();
      debounce = Timer(const Duration(milliseconds: 500), () async {
        if (query.trim().isEmpty) {
          setState(() {
            searchResults = [];
            isSearching = false;
          });
          return;
        }
        setState(() => isSearching = true);
        final r = await ApiService.searchUsers(query.trim());
        if (r.isSuccess && mounted) {
          setState(() {
            searchResults = r.data!;
            isSearching = false;
          });
        } else {
          setState(() {
            searchResults = [];
            isSearching = false;
          });
        }
      });
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, ss) => Padding(
                  padding: EdgeInsets.fromLTRB(24, 16, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Center(
                        child: Text(
                          'Invite Friend',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Email or Username',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.text),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: emailController,
                        onChanged: (val) => onSearchChanged(val, ss),
                        decoration: InputDecoration(
                          hintText: 'Enter email or username...',
                          filled: true,
                          fillColor: AppColors.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: AppColors.border),
                          ),
                        ),
                      ),
                      if (isSearching)
                        Padding(
                          padding: EdgeInsets.all(12.0),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                            ),
                          ),
                        )
                      else if (searchResults.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          constraints: const BoxConstraints(maxHeight: 180),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: searchResults.length,
                            itemBuilder: (context, index) {
                              final user = searchResults[index];
                              return ListTile(
                                leading: UserAvatar(initial: user['initial'] ?? '?', size: 32),
                                title: Text(
                                  user['username'] ?? '',
                                  style: const TextStyle(color: AppColors.text, fontSize: 14),
                                ),
                                subtitle: Text(
                                  user['email'] ?? '',
                                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                                ),
                                onTap: () {
                                  emailController.text = user['email'] ?? user['username'];
                                  ss(() {
                                    searchResults = [];
                                  });
                                },
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed:
                              isInviting
                                  ? null
                                  : () async {
                                    final email = emailController.text.trim();
                                    if (email.isEmpty) return;

                                    ss(() => isInviting = true);
                                    final r = await ApiService.inviteFriend(email);
                                    if (!ctx.mounted) return;
                                    ss(() => isInviting = false);
                                    Navigator.pop(ctx);

                                    if (r.isSuccess) {
                                      AppHaptics.confirm();
                                      _loadData();
                                      AppToast.success(context, 'Friend request sent!');
                                    } else {
                                      AppToast.error(context, r.error ?? 'Error');
                                    }
                                  },
                          child:
                              isInviting
                                  ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.dark),
                                  )
                                  : const Text('Send Request'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(child: Container(height: 1, color: AppColors.border)),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'OR',
                              style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                          Expanded(child: Container(height: 1, color: AppColors.border)),
                        ],
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.share_rounded, size: 20),
                          onPressed: () async {
                            final cachedUser = await CacheService.getCachedUser();
                            String inviteText =
                                'Hey! Let\'s split expenses on Espere, a modern expense and split tracker!\n\nBy joining Espere, you can easily split bills with friends, track your monthly budgets, and keep your finances in check.\n\nDownload the app to get started: https://espere.in';
                            if (cachedUser != null) {
                              final username = cachedUser['username'] ?? '';
                              if (username.isNotEmpty) {
                                inviteText =
                                    '$username has invited you to join them on Espere, a modern expense and split tracker!\n\nBy joining Espere, you can easily split bills with friends, track your monthly budgets, and keep your finances in check.\n\nDownload the app to get started: https://espere.in/add_friend/$username';
                              }
                            }
                            Share.share(inviteText);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.text,
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          label: const Text('Share Invite Link'),
                        ),
                      ),
                    ],
                  ),
                ),
          ),
    );
  }

  void _createGroupWithSelected() {
    if (_selectedFriendIds.isEmpty) {
      AppToast.error(context, 'Please select at least one friend');
      return;
    }

    final nameCtrl = TextEditingController();
    bool isSaving = false;
    String selectedColor = '#C8E64A';
    String selectedIcon = 'category';
    String? nameError;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, ss) => Padding(
                  padding: EdgeInsets.fromLTRB(24, 16, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Center(
                        child: Text(
                          'New Group',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Group Name',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.text),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: nameCtrl,
                        autofocus: true,
                        onChanged: (v) => ss(() {}),
                        style: const TextStyle(fontSize: 14, color: AppColors.text),
                        decoration: InputDecoration(
                          hintText: 'e.g. Goa Trip',
                          errorText: nameError,
                          errorStyle: const TextStyle(color: AppColors.text, fontSize: 12),
                          filled: true,
                          fillColor: AppColors.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            borderSide: const BorderSide(color: AppColors.border, width: 1.5),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            borderSide: const BorderSide(color: AppColors.border, width: 1.5),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                      ),
                      const SizedBox(height: 20),
                      IconColorPicker(
                        currentName: nameCtrl.text,
                        onSelected: (color, icon) {
                          selectedColor = color;
                          selectedIcon = icon;
                        },
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Selected: ${_selectedFriendIds.length} friends',
                        style: const TextStyle(fontSize: 12, color: AppColors.muted),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed:
                              isSaving
                                  ? null
                                  : () async {
                                    if (nameCtrl.text.trim().isEmpty) {
                                      ss(() => nameError = 'Group name is required');
                                      return;
                                    }
                                    ss(() => isSaving = true);

                                    final body = {
                                      'name': nameCtrl.text.trim(),
                                      'members': _selectedFriendIds,
                                      'color': selectedColor,
                                      'icon': selectedIcon,
                                    };

                                    if (ConnectivityService.isOnline) {
                                      final res = await ApiService.createSplitGroup(body);

                                      if (!ctx.mounted) return;

                                      if (res.isSuccess) {
                                        AppHaptics.confirm();
                                        final groupData = res.data!;
                                        setState(() => _selectedFriendIds = []);
                                        Navigator.pop(ctx); // Close sheet
                                        Navigator.pop(ctx); // Close friends screen

                                        if (!context.mounted) return;
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder:
                                                (_) => SplitGroupDetailScreen(
                                                  groupId: groupData['id'] as int,
                                                  groupName: groupData['name'] as String,
                                                ),
                                          ),
                                        );
                                      } else {
                                        ss(() => isSaving = false);
                                        AppToast.error(context, res.error ?? 'Error');
                                      }
                                    } else {
                                      // Groups are live-only: members get notified instantly,
                                      // so never queue or fake a group while offline.
                                      ss(() => isSaving = false);
                                      AppHaptics.confirm();
                                      AppToast.error(context, 'Internet connection is required to create a group.');
                                    }
                                  },
                          child:
                              isSaving
                                  ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
                                  )
                                  : const Text('Create Group'),
                        ),
                      ),
                    ],
                  ),
                ),
          ),
    );
  }

  Future<void> _handleFriendAction(dynamic id, String action) async {
    final r = await ApiService.handleFriendRequest(id, action);
    if (r.isSuccess) {
      AppHaptics.confirm();
      _loadData();
    } else {
      if (mounted) AppToast.error(context, r.error ?? 'Error');
    }
  }

  Future<void> _handleGroupAction(int id, String action) async {
    final r = await ApiService.handleGroupInvitation(id, action);
    if (r.isSuccess) {
      AppHaptics.confirm();
      _loadData();
    } else {
      if (mounted) AppToast.error(context, r.error ?? 'Error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            if (widget.onBack != null) const SplitSwitcher(current: 'friends'),
            Expanded(child: _buildFriendsTab()),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final int pendingCount = _pendingReceived.length + _groupInvitations.length;

    final isTab = widget.onBack != null;
    return EspereHeader(
      title: isTab ? 'Split' : 'Friends',
      showBack: !isTab,
      onBack: () {
        if (widget.onBack != null) {
          widget.onBack!();
        } else {
          Navigator.pop(context);
        }
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pendingCount > 0) ...[
            EspereActionButton(
              icon: Icons.notifications_rounded,
              showBadge: true,
              tooltip: 'Requests',
              onPressed: _showRequestsPopup,
            ),
            const SizedBox(width: 8),
          ],
          EspereActionButton(
            icon: Icons.person_add_rounded,
            primary: true,
            tooltip: 'Invite a friend',
            onPressed: _inviteFriend,
          ),
        ],
      ),
    );
  }

  Widget _buildFriendsTab() {
    if (_friends.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.people_outline, size: 64, color: AppColors.muted.withOpacity(0.5)),
            const SizedBox(height: 16),
            const Text(
              'No friends yet.',
              style: TextStyle(fontSize: 16, color: AppColors.muted, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            const Text(
              'Invite someone to start splitting expenses!',
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (_friends.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _selectedFriendIds.isEmpty ? null : _createGroupWithSelected,
                    icon: const Icon(Icons.group_add_rounded, size: 18),
                    label: Text(
                      _selectedFriendIds.isEmpty
                          ? 'Pick friends to make a group'
                          : 'Make a group with ${_selectedFriendIds.length}',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.dark, // This is the 'selected' state bg
                      foregroundColor: AppColors.accent, // This is the 'selected' state text
                      disabledBackgroundColor: AppColors.accent, // This is the 'no selection' state bg
                      disabledForegroundColor: AppColors.dark, // This is the 'no selection' state text
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppColors.border),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            itemCount: _friends.length + 2,
            itemBuilder: (ctx, i) {
              if (i == 0)
                return SectionHeader(
                  'Friends',
                  count: _friends.length,
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
                );
              if (i == _friends.length + 1) return const NavBottomSpace();
              final f = _friends[i - 1];
              final fid = f['id'] as int;
              final isSelected = _selectedFriendIds.contains(fid);
              final snapKey = _friendSnapKeys.putIfAbsent(fid, () => GlobalKey<ThanosSnapWidgetState>());
              return ThanosSnapWidget(
                key: snapKey,
                child: _FriendTile(
                  friendData: f,
                  isSelected: isSelected,
                  onSelectChanged: (selected) {
                    setState(() {
                      if (selected)
                        _selectedFriendIds.add(fid);
                      else
                        _selectedFriendIds.remove(fid);
                    });
                  },
                  onSafety: (v) => _friendSafety(snapKey, v, f),
                  onRemove: () {
                    _removeFriend(snapKey, fid, f['display_name'] ?? f['username'] ?? 'Friend');
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _showRequestsPopup() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder:
          (ctx) => StatefulBuilder(
            builder: (ctx, ss) {
              final hasGroupInvites = _groupInvitations.isNotEmpty;
              final hasFriendRequests = _pendingReceived.isNotEmpty;

              return Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Center(
                      child: Text(
                        'Pending Requests',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
                      ),
                    ),
                    const SizedBox(height: 24),

                    if (!hasGroupInvites && !hasFriendRequests)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: Text('No pending requests.', style: TextStyle(color: AppColors.muted))),
                      )
                    else ...[
                      if (hasGroupInvites) ...[
                        const Padding(
                          padding: EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'Group Invitations',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
                          ),
                        ),
                        ..._groupInvitations.map((inv) => _buildInviteCard(inv, true)),
                        const SizedBox(height: 16),
                      ],
                      if (hasFriendRequests) ...[
                        const Padding(
                          padding: EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'Friend Requests',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
                          ),
                        ),
                        ..._pendingReceived.map((req) => _buildFriendRequestCard(req, true)),
                        const SizedBox(height: 16),
                      ],
                    ],
                  ],
                ),
              );
            },
          ),
    );
  }

  /// Report or block from the requests sheet: it closes first, since its list is out of date after.
  Future<void> _safetyFromRequests(String picked, Person person, {int? groupId}) async {
    Navigator.pop(context);
    if (await handleSafetyMenu(context, picked, person, groupId: groupId)) _loadData();
  }

  Widget _buildInviteCard(Map<String, dynamic> inv, bool isReceived) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppShadows.card,
        border: Border.all(color: AppColors.accent.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: AppColors.accentSoft, shape: BoxShape.circle),
                child: Icon(Icons.groups_rounded, color: AppColors.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      inv['group_name'] ?? '',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.text),
                    ),
                    Text(
                      'Invited by ${inv['invited_by']}',
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              if (inv['invited_by_id'] is int)
                SpringMenuButton<String>(
                  tooltip: 'Report or block ${inv['invited_by']}',
                  items: safetyMenuItems(),
                  onSelected: (v) => _safetyFromRequests(
                      v, Person(inv['invited_by_id'] as int, '${inv['invited_by']}'), groupId: inv['group_id'] as int?),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _handleGroupAction(inv['id'], 'reject'),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Decline', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => _handleGroupAction(inv['id'], 'accept'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.dark,
                    foregroundColor: AppColors.accent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Accept', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFriendRequestCard(Map<String, dynamic> req, bool isReceived) {
    final u = isReceived ? req['sender'] : req['receiver'];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: [
          UserAvatar(initial: u['initial'] ?? '?', avatarUrl: u['avatar_url'], size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              u['display_name'] ?? u['username'] ?? '',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text),
            ),
          ),
          if (isReceived) ...[
            if (Person.of(u) case final p?)
              SpringMenuButton<String>(
                tooltip: 'Report or block ${p.name}',
                items: safetyMenuItems(),
                onSelected: (v) => _safetyFromRequests(v, p),
              ),
            IconButton(
              onPressed: () => _handleFriendAction(req['id'], 'reject'),
              icon: const Icon(Icons.close_rounded, color: AppColors.error, size: 20),
            ),
            IconButton(
              onPressed: () => _handleFriendAction(req['id'], 'accept'),
              icon: Icon(Icons.check_rounded, color: AppColors.success, size: 20),
            ),
          ] else
            TextButton(
              onPressed: () => _handleFriendAction(req['id'], 'cancel'),
              child: const Text('Cancel', style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class _FriendTile extends StatefulWidget {
  final Map<String, dynamic> friendData;
  final bool isSelected;
  final ValueChanged<bool> onSelectChanged;
  final VoidCallback onRemove;
  final ValueChanged<String> onSafety;

  const _FriendTile({
    required this.friendData,
    required this.isSelected,
    required this.onSelectChanged,
    required this.onRemove,
    required this.onSafety,
  });

  @override
  State<_FriendTile> createState() => _FriendTileState();
}

class _FriendTileState extends State<_FriendTile> {
  @override
  Widget build(BuildContext context) {
    final f = widget.friendData;
    final fid = f['id'] as int;

    Widget card = GestureDetector(
      onTap: () => widget.onSelectChanged(!widget.isSelected),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        decoration: const BoxDecoration(color: AppColors.card),
        child: Row(
          children: [
            UserAvatar(initial: f['initial'] ?? '?', avatarUrl: f['avatar_url'], size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    f['display_name'] ?? f['username'] ?? 'Unknown',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.text),
                  ),
                  if (f['email'] != null && f['email'].toString().isNotEmpty)
                    Text(f['email'], style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                  if (f['phone_number'] != null && f['phone_number'].toString().isNotEmpty)
                    Text(f['phone_number'], style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                ],
              ),
            ),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: widget.isSelected ? AppColors.dark : Colors.transparent,
                border: Border.all(color: widget.isSelected ? AppColors.dark : AppColors.muted, width: 1.5),
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: widget.isSelected ? Icon(Icons.check_rounded, size: 18, color: AppColors.accent) : null,
            ),
            SpringMenuButton<String>(
              tooltip: 'Options for ${f['display_name'] ?? f['username']}',
              items: safetyMenuItems(),
              onSelected: widget.onSafety,
            ),
          ],
        ),
      ),
    );

    Widget swipeAction = EspereSwipeAction(
      dismissKey: ValueKey('friend_$fid'),
      direction: DismissDirection.startToEnd,
      bgIcon: Icons.delete_rounded,
      bgColor: AppColors.dark,
      bgIconColor: AppColors.accent,
      borderRadius: BorderRadius.circular(AppRadius.xxl),
      confirmDismiss: (direction) async {
        final confirm =
            await showDialog<bool>(
              context: context,
              builder:
                  (ctx) => AlertDialog(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    title: const Text('Remove Friend'),
                    content: Text(
                      'Are you sure you want to remove ${f['display_name'] ?? f['username']} from your friends?',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel', style: TextStyle(color: AppColors.muted)),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Remove', style: TextStyle(color: AppColors.error)),
                      ),
                    ],
                  ),
            ) ??
            false;

        if (confirm) {
          widget.onRemove();
        }
        return false;
      },
      child: card,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        boxShadow: AppShadows.card,
      ),
      // Selection border is painted on top so the card, the swipe background
      // and the border all share one radius.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        border: Border.all(color: widget.isSelected ? AppColors.accent : Colors.transparent, width: 2),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(AppRadius.xxl), child: swipeAction),
    );
  }
}
