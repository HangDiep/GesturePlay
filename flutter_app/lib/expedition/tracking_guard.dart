/// Brief camera gaps stop input; a sustained gap pauses the round.
/// Reacquiring tracking never resumes the game without confirmation.
class TrackingGuard {
  double missingFor = 0;
  bool update({
    required bool active,
    required bool tracked,
    required double dt,
  }) {
    if (!active || tracked) {
      missingFor = 0;
      return false;
    }
    missingFor += dt;
    return missingFor >= 1.2;
  }

  void reset() => missingFor = 0;
}
