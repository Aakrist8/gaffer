import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../app/widgets/section_card.dart';
import '../../app/widgets/tag_pill.dart';

class PredictScreen extends StatelessWidget {
  const PredictScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            Text('Predict', style: text.displaySmall),
            const SizedBox(height: 8),
            Text(
              'Probabilities, not hunches. Every number will be served by a '
              'statistical engine that explains itself.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 24),
            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Match outlook', style: text.titleMedium),
                      const Spacer(),
                      const TagPill('Preview', tone: TagTone.warning),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sample fixture — the engine arrives in Phase 6.',
                    style: text.bodySmall?.copyWith(color: GafferColors.muted),
                  ),
                  const SizedBox(height: 20),
                  const _ProbBar(
                    label: 'City win',
                    value: 0.44,
                    color: GafferColors.lime,
                  ),
                  const _ProbBar(
                    label: 'Draw',
                    value: 0.27,
                    color: GafferColors.muted,
                  ),
                  const _ProbBar(
                    label: 'Arsenal win',
                    value: 0.29,
                    color: GafferColors.steel,
                  ),
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(label: 'Likeliest score', value: '1-1'),
                      ),
                      Expanded(
                        child: _Stat(label: 'Over 2.5', value: '48%'),
                      ),
                      Expanded(
                        child: _Stat(label: 'BTTS', value: '57%'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text('Planned models', style: text.titleMedium),
            const SizedBox(height: 12),
            const _Planned(
              title: 'Match predictor',
              body:
                  'Elo team strength plus a Poisson goal model: 1X2, exact '
                  'scoreline distribution, over/under, both teams to score.',
            ),
            const _Planned(
              title: 'Transfer value estimator',
              body:
                  'Age curve, position, form, league strength, contract '
                  'length and market inflation, with a visible breakdown.',
            ),
            const _Planned(
              title: 'Explainability',
              body:
                  'Every prediction shows the inputs that moved it. No black '
                  'boxes, no betting language.',
            ),
          ],
        ),
      ),
    );
  }
}

class _ProbBar extends StatelessWidget {
  const _ProbBar({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Text(
                '${(value * 100).round()}%',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: GafferColors.surfaceHigh,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: GafferColors.ink,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: GafferColors.muted),
        ),
      ],
    );
  }
}

class _Planned extends StatelessWidget {
  const _Planned({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Icon(Icons.bolt, size: 16, color: GafferColors.lime),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                const SizedBox(height: 2),
                Text(body, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
