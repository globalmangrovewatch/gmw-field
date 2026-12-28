/// Result of saving or sharing an exported PDF report.
class ReportSaveOutcome {
  const ReportSaveOutcome({required this.savedLabel, required this.didShare});

  final String savedLabel;
  final bool didShare;
}
