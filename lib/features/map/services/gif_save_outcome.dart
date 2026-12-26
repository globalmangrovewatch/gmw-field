/// Outcome returned after saving or sharing an exported GIF file.
class GifSaveOutcome {
  const GifSaveOutcome({required this.savedLabel, required this.didShare});

  final String savedLabel;
  final bool didShare;
}
