import 'package:flutter/material.dart';

import '../theme.dart';

/// Wordmark: lime crest tile plus letter-spaced GAFFER.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.showWordmark = true});

  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: GafferColors.lime,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: const Text(
            'G',
            style: TextStyle(
              color: Color(0xFF101311),
              fontSize: 20,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
        ),
        if (showWordmark) ...[
          const SizedBox(width: 10),
          const Text(
            'GAFFER',
            style: TextStyle(
              color: GafferColors.ink,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
            ),
          ),
        ],
      ],
    );
  }
}
