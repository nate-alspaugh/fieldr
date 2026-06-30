/// The "outline" is the list of points the user wants to cover during an entry.
/// In v1 the rep or their manager authors this (ad hoc, or extracted from an
/// uploaded source). Here it's a hardcoded sample so we can exercise coverage.
library;

enum Coverage { pending, covered, unsure }

class OutlinePoint {
  OutlinePoint(this.text, {String? criteria}) : criteria = criteria ?? text;

  /// Short label shown in the UI.
  final String text;

  /// Natural-language description of what *covering* this point sounds like —
  /// this is what the coverage matcher embeds, NOT the terse [text] label. Reps
  /// don't talk in outline-label-speak, so a fuller phrasing is a far better
  /// semantic anchor (defaults to [text] when not given).
  final String criteria;

  Coverage status = Coverage.pending;

  /// The snippet from the transcript that covered this point (judge-supplied).
  String? evidence;
}

class FollowUp {
  FollowUp({required this.task, this.due});

  final String task;
  final String? due;
}

/// A short sample industrial field-sales "first call" outline — the founder's niche.
List<OutlinePoint> sampleOutline() => [
      OutlinePoint(
        'Identified the decision-maker',
        criteria: 'Figured out who actually makes the purchasing decision — the '
            'owner, manager, or the person with authority to approve the deal.',
      ),
      OutlinePoint(
        'Raised financing options',
        criteria: 'Brought up financing, payment plans, credit terms, or how the '
            'customer could pay for the order.',
      ),
      OutlinePoint(
        'Locked a next-visit date',
        criteria: 'Agreed on a specific date or time to meet again or follow up '
            '— scheduled the next visit.',
      ),
    ];
