class User {
  final int id;
  final String firstName;
  final String lastName;
  final String username;
  final String avatar;
  final String? bannerUrl;
  final String? description;
  final String? phone;
  final String? email;
  final int sparks;
  final int artifacts;
  final String walletAddress;
  final bool isPremium;
  final String? premiumUntil;
  final bool isFrozen;
  final String? frozenReason;
  final String? frozenUntil;
  final bool isBlocked;
  final bool isBlockedBy;
  final bool isLongTimeAgo;
  final String verification;
  final bool isOnline;
  final String? lastSeen;
  final List<String> secondaryUsernames;
  final int? pinnedChannelId;
  final String? profileColor;
  final String privacyLastSeen;
  final String privacySparks;
  final String privacyAvatar;
  final bool hideSparks;
  final bool profileCompleted;
  final bool isBot;
  final bool hasCloudPassword;

  User({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.username,
    required this.avatar,
    this.bannerUrl,
    this.description,
    this.phone,
    this.email,
    this.sparks = 250,
    this.artifacts = 0,
    this.walletAddress = '',
    this.isPremium = false,
    this.premiumUntil,
    this.isFrozen = false,
    this.frozenReason,
    this.frozenUntil,
    this.isBlocked = false,
    this.isBlockedBy = false,
    this.isLongTimeAgo = false,
    this.verification = 'none',
    this.isOnline = false,
    this.lastSeen,
    this.secondaryUsernames = const [],
    this.pinnedChannelId,
    this.profileColor,
    this.privacyLastSeen = 'all',
    this.privacySparks = 'all',
    this.privacyAvatar = 'all',
    this.hideSparks = false,
    this.profileCompleted = false,
    this.isBot = false,
    this.hasCloudPassword = false,
  });

  String get fullName {
    if (lastName.isEmpty) return firstName;
    if (firstName.isEmpty) return lastName;
    return '$firstName $lastName'.trim();
  }

  String get displayName => fullName.isNotEmpty ? fullName : (username.isNotEmpty ? '@$username' : 'Пользователь');

  bool get isPortalService =>
      username.toLowerCase().trim() == 'portal_service' ||
      phone?.trim() == '+811 111' ||
      avatar == 'asset:lib/assets/portal.png';

  String get effectiveVerification {
    if (isPortalService) return 'verified';
    final v = verification.trim().toLowerCase();
    if (v.isNotEmpty && v != 'none' && v != 'null' && v != 'false' && v != '0') {
      return v;
    }
    final u = username.toLowerCase().trim();
    if (u == 'revs') return 'dev';
    if (u == 'botfather' || u == 'portal') return 'verified';
    return 'none';
  }

  bool get isVerified {
    final v = effectiveVerification;
    return v != 'none' && v.isNotEmpty;
  }

  bool get isDev => effectiveVerification == 'dev';
  bool get isArtist => effectiveVerification == 'artist';

  String? get bio => description;
  int get sparksBalance => sparks;

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id'].toString()) ?? 0,
      firstName: json['first_name']?.toString() ?? '',
      lastName: json['last_name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      bannerUrl: json['banner_url']?.toString() ?? json['banner']?.toString(),
      description: json['description']?.toString() ?? json['about']?.toString() ?? json['bio']?.toString(),
      phone: json['phone']?.toString() ?? json['phone_number']?.toString() ?? json['phoneNumber']?.toString(),
      email: json['email']?.toString(),
      sparks: json['sparks'] is int ? json['sparks'] : int.tryParse(json['sparks']?.toString() ?? '250') ?? 250,
      artifacts: json['artifacts'] is int ? json['artifacts'] : int.tryParse(json['artifacts']?.toString() ?? '0') ?? 0,
      walletAddress: json['wallet_address']?.toString() ?? json['walletAddress']?.toString() ?? '',
      isPremium: json['is_premium'] == true || json['is_premium'] == 1,
      premiumUntil: json['premium_until']?.toString() ?? json['premiumUntil']?.toString(),
      isFrozen: json['is_frozen'] == true || json['is_frozen'] == 1 || json['isFrozen'] == true,
      frozenReason: json['frozen_reason']?.toString() ?? json['frozenReason']?.toString(),
      frozenUntil: json['frozen_until']?.toString() ?? json['frozenUntil']?.toString(),
      isBlocked: json['is_blocked'] == true || json['is_blocked'] == 1 || json['isBlocked'] == true,
      isBlockedBy: json['is_blocked_by'] == true || json['is_blocked_by'] == 1 || json['isBlockedBy'] == true,
      isLongTimeAgo: json['is_long_time_ago'] == true || json['is_long_time_ago'] == 1 || json['isLongTimeAgo'] == true,
      verification: json['verification']?.toString() ?? 'none',
      isOnline: json['is_online'] == true || json['is_online'] == 1,
      lastSeen: json['last_seen']?.toString(),
      pinnedChannelId: json['pinned_channel_id'] is int
          ? json['pinned_channel_id'] as int
          : (json['channel_id'] is int
              ? json['channel_id'] as int
              : int.tryParse(json['pinned_channel_id']?.toString() ?? json['channel_id']?.toString() ?? '')),
      profileColor: json['profile_color']?.toString() ?? json['profileColor']?.toString(),
      privacyLastSeen: json['privacy_last_seen']?.toString() ?? 'all',
      privacySparks: json['privacy_sparks']?.toString() ?? 'all',
      privacyAvatar: json['privacy_avatar']?.toString() ?? 'all',
      hideSparks: json['hide_sparks'] == true || json['hide_sparks'] == 1 || json['hideSparks'] == true,
      profileCompleted: json['profile_completed'] == true || json['profile_completed'] == 1 || json['profileCompleted'] == true,
      isBot: json['is_bot'] == true || json['is_bot'] == 1 || json['type'] == 'bot' || (json['username']?.toString().toLowerCase() == 'botfather'),
      hasCloudPassword: json['has_cloud_password'] == true || json['has_cloud_password'] == 1 || json['hasCloudPassword'] == true,
      secondaryUsernames: (json['secondary_usernames'] is List)
          ? (json['secondary_usernames'] as List)
              .map((e) => e.toString().trim().replaceFirst(RegExp(r'^@+'), ''))
              .where((e) => e.isNotEmpty)
              .toList()
          : (json['secondaryUsernames'] is List)
              ? (json['secondaryUsernames'] as List)
                  .map((e) => e.toString().trim().replaceFirst(RegExp(r'^@+'), ''))
                  .where((e) => e.isNotEmpty)
                  .toList()
              : (json['secondary_usernames'] is String && (json['secondary_usernames'] as String).isNotEmpty)
                  ? (json['secondary_usernames'] as String)
                      .split(',')
                      .map((e) => e.trim().replaceFirst(RegExp(r'^@+'), ''))
                      .where((e) => e.isNotEmpty)
                      .toList()
                  : const [],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'first_name': firstName,
      'last_name': lastName,
      'username': username,
      'avatar': avatar,
      'banner_url': bannerUrl ?? '',
      'description': description ?? '',
      'phone': phone ?? '',
      'email': email ?? '',
      'sparks': sparks,
      'artifacts': artifacts,
      'wallet_address': walletAddress,
      'is_premium': isPremium ? 1 : 0,
      'premium_until': premiumUntil ?? '',
      'is_frozen': isFrozen ? 1 : 0,
      'frozen_reason': frozenReason ?? '',
      'frozen_until': frozenUntil ?? '',
      'verification': verification,
      'is_online': isOnline ? 1 : 0,
      'last_seen': lastSeen ?? '',
      'secondary_usernames': secondaryUsernames.join(','),
      'pinned_channel_id': pinnedChannelId,
      'profile_color': profileColor ?? '',
      'privacy_last_seen': privacyLastSeen,
      'privacy_sparks': privacySparks,
      'privacy_avatar': privacyAvatar,
      'hide_sparks': hideSparks ? 1 : 0,
      'profile_completed': profileCompleted ? 1 : 0,
      'is_bot': isBot ? 1 : 0,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  factory User.fromMap(Map<String, dynamic> map) {
    final rawId = map['id'];
    final parsedId = rawId is int ? rawId : (int.tryParse(rawId?.toString() ?? '0') ?? 0);

    final rawSparks = map['sparks'];
    final parsedSparks = rawSparks is int ? rawSparks : (int.tryParse(rawSparks?.toString() ?? '250') ?? 250);

    final rawArtifacts = map['artifacts'];
    final parsedArtifacts = rawArtifacts is int ? rawArtifacts : (int.tryParse(rawArtifacts?.toString() ?? '0') ?? 0);

    final rawPremium = map['is_premium'];
    final isPrem = rawPremium == 1 || rawPremium == true || rawPremium == '1';

    final rawOnline = map['is_online'];
    final isOnlineVal = rawOnline == 1 || rawOnline == true || rawOnline == '1';

    final rawChannelId = map['pinned_channel_id'] ?? map['channel_id'];
    final parsedChannelId = rawChannelId is int ? rawChannelId : int.tryParse(rawChannelId?.toString() ?? '');

    return User(
      id: parsedId,
      firstName: map['first_name']?.toString() ?? '',
      lastName: map['last_name']?.toString() ?? '',
      username: map['username']?.toString() ?? '',
      avatar: map['avatar']?.toString() ?? '',
      bannerUrl: map['banner_url']?.toString(),
      description: map['description']?.toString(),
      phone: map['phone']?.toString(),
      email: map['email']?.toString(),
      sparks: parsedSparks,
      artifacts: parsedArtifacts,
      walletAddress: map['wallet_address']?.toString() ?? '',
      isPremium: isPrem,
      premiumUntil: map['premium_until']?.toString(),
      isFrozen: map['is_frozen'] == 1 || map['is_frozen'] == true || map['is_frozen'] == '1',
      frozenReason: map['frozen_reason']?.toString(),
      frozenUntil: map['frozen_until']?.toString(),
      verification: map['verification']?.toString() ?? 'none',
      isOnline: isOnlineVal,
      lastSeen: map['last_seen']?.toString(),
      pinnedChannelId: parsedChannelId,
      profileColor: map['profile_color']?.toString(),
      privacyLastSeen: map['privacy_last_seen']?.toString() ?? 'all',
      privacySparks: map['privacy_sparks']?.toString() ?? 'all',
      privacyAvatar: map['privacy_avatar']?.toString() ?? 'all',
      hideSparks: map['hide_sparks'] == 1 || map['hide_sparks'] == true || map['hideSparks'] == true,
      profileCompleted: map['profile_completed'] == 1 || map['profile_completed'] == true,
      isBot: map['is_bot'] == 1 || map['is_bot'] == true || (map['username']?.toString().toLowerCase() == 'botfather'),
      secondaryUsernames: (map['secondary_usernames'] is String && (map['secondary_usernames'] as String).isNotEmpty)
          ? (map['secondary_usernames'] as String)
              .split(',')
              .map((e) => e.trim().replaceFirst(RegExp(r'^@+'), ''))
              .where((e) => e.isNotEmpty)
              .toList()
          : const [],
    );
  }

  User copyWith({
    int? id,
    String? firstName,
    String? lastName,
    String? username,
    String? avatar,
    String? bannerUrl,
    String? description,
    String? phone,
    String? email,
    int? sparks,
    int? artifacts,
    String? walletAddress,
    bool? isPremium,
    String? premiumUntil,
    bool? isFrozen,
    String? frozenReason,
    String? frozenUntil,
    bool? isBlocked,
    bool? isBlockedBy,
    bool? isLongTimeAgo,
    String? verification,
    bool? isOnline,
    String? lastSeen,
    List<String>? secondaryUsernames,
    int? pinnedChannelId,
    bool clearPinnedChannel = false,
    String? profileColor,
    bool clearProfileColor = false,
    String? privacyLastSeen,
    String? privacySparks,
    String? privacyAvatar,
    bool? hideSparks,
    bool? profileCompleted,
    bool? isBot,
    bool? hasCloudPassword,
  }) {
    return User(
      id: id ?? this.id,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      username: username ?? this.username,
      avatar: avatar ?? this.avatar,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      description: description ?? this.description,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      sparks: sparks ?? this.sparks,
      artifacts: artifacts ?? this.artifacts,
      walletAddress: walletAddress ?? this.walletAddress,
      isPremium: isPremium ?? this.isPremium,
      premiumUntil: premiumUntil ?? this.premiumUntil,
      isFrozen: isFrozen ?? this.isFrozen,
      frozenReason: frozenReason ?? this.frozenReason,
      frozenUntil: frozenUntil ?? this.frozenUntil,
      isBlocked: isBlocked ?? this.isBlocked,
      isBlockedBy: isBlockedBy ?? this.isBlockedBy,
      isLongTimeAgo: isLongTimeAgo ?? this.isLongTimeAgo,
      verification: verification ?? this.verification,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: lastSeen ?? this.lastSeen,
      secondaryUsernames: secondaryUsernames ?? this.secondaryUsernames,
      pinnedChannelId: clearPinnedChannel ? null : (pinnedChannelId ?? this.pinnedChannelId),
      profileColor: clearProfileColor ? null : (profileColor ?? this.profileColor),
      privacyLastSeen: privacyLastSeen ?? this.privacyLastSeen,
      privacySparks: privacySparks ?? this.privacySparks,
      privacyAvatar: privacyAvatar ?? this.privacyAvatar,
      hideSparks: hideSparks ?? this.hideSparks,
      profileCompleted: profileCompleted ?? this.profileCompleted,
      isBot: isBot ?? this.isBot,
      hasCloudPassword: hasCloudPassword ?? this.hasCloudPassword,
    );
  }
}
