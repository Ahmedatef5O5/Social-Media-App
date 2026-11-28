class GroupAddMembersResult {
  final List<String> added;
  final List<String> failed;
  final List<String> alreadyActive;

  const GroupAddMembersResult({
    required this.added,
    required this.failed,
    this.alreadyActive = const [],
  });

  bool get isFullSuccess => failed.isEmpty;
  bool get isPartialSuccess =>
      (added.isNotEmpty || alreadyActive.isNotEmpty) && failed.isNotEmpty;
  bool get isFullFailure =>
      added.isEmpty && alreadyActive.isEmpty && failed.isNotEmpty;
}

class GroupMembersUnavailableException implements Exception {
  final String message;
  const GroupMembersUnavailableException([
    this.message = "This person isn't available to join the group right now.",
  ]);

  @override
  String toString() => message;
}
