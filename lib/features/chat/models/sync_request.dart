class SyncRequest {
  final String id;
  final String requesterId;
  final String requesterPublicKey;
  final int timestamp;
  final String? lastKnownMessageId;
  final int? clearedAt;
  final List<String> deletedIds;
  final List<String> completeIds;

  const SyncRequest({
    required this.id,
    required this.requesterId,
    required this.requesterPublicKey,
    required this.timestamp,
    this.lastKnownMessageId,
    this.clearedAt,
    this.deletedIds = const [],
    this.completeIds = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'requesterId': requesterId,
      'requesterPublicKey': requesterPublicKey,
      'timestamp': timestamp,
      if (lastKnownMessageId != null) 'lastKnownMessageId': lastKnownMessageId,
      if (clearedAt != null && clearedAt! > 0) 'clearedAt': clearedAt,
      if (deletedIds.isNotEmpty) 'deletedIds': deletedIds,
      if (completeIds.isNotEmpty) 'completeIds': completeIds,
    };
  }

  factory SyncRequest.fromMap(Map<String, dynamic> map) {
    int? parsedClearedAt;
    if (map['clearedAt'] is int) {
      parsedClearedAt = map['clearedAt'] as int;
    } else if (map['clearedAt'] is num) {
      parsedClearedAt = (map['clearedAt'] as num).toInt();
    }

    return SyncRequest(
      id: map['id']?.toString() ?? '',
      requesterId: map['requesterId']?.toString() ?? '',
      requesterPublicKey: map['requesterPublicKey']?.toString() ?? '',
      timestamp: map['timestamp'] is int
          ? map['timestamp'] as int
          : (map['timestamp'] is num ? (map['timestamp'] as num).toInt() : 0),
      lastKnownMessageId: map['lastKnownMessageId']?.toString(),
      clearedAt: parsedClearedAt,
      deletedIds: map['deletedIds'] is Iterable
          ? List<String>.from(
              (map['deletedIds'] as Iterable).map((e) => e.toString()),
            )
          : const [],
      completeIds: map['completeIds'] is Iterable
          ? List<String>.from(
              (map['completeIds'] as Iterable).map((e) => e.toString()),
            )
          : const [],
    );
  }
}
