import 'package:flutter/material.dart';

import '../engine/household.dart';
import 'scope.dart';
import 'widgets.dart';

/// Net worth by group, and the equity in homes and vehicles.
class NetWorthBreakdownPanel extends StatelessWidget {
  const NetWorthBreakdownPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final data = AppScope.store(context).data;
    final b = data.netWorthBreakdown();

    Widget column(String title, List<(String, int)> lines, String totalLabel,
            int total) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: context.text.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            for (final (label, cents) in lines) Fact(label, money(cents)),
            const Divider(),
            Fact(totalLabel, money(total), strong: true),
          ],
        );

    return Panel(
      title: 'Net worth breakdown',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResponsiveGrid(
            minWidth: 260,
            gap: 24,
            children: [
              column(
                  'What you own',
                  [
                    ('Cash and bank accounts', b.cashCents),
                    ('Investments', b.investmentCents),
                    ('Registered accounts', b.registeredCents),
                    ('Home and property', b.propertyCents),
                    ('Vehicles', b.vehicleCents),
                    ('Other assets', b.otherAssetCents),
                  ],
                  'Total assets',
                  b.assetsCents),
              column(
                  'What you owe',
                  [
                    ('Mortgages', b.mortgageCents),
                    ('Other debts', b.otherDebtCents),
                  ],
                  'Total debts',
                  b.liabilitiesCents),
              column(
                  'Equity',
                  [
                    ('Home equity', b.homeEquityCents),
                    ('Vehicle equity', b.vehicleEquityCents),
                  ],
                  'Net worth',
                  b.netWorthCents),
            ],
          ),
          const SizedBox(height: 6),
          Text(
              'Equity is the value of a home or vehicle less the debts on it. It is already part of net worth, not added to it.',
              style: context.text.bodySmall),
          if (b.propertyCents > 0 && _unlinked(data))
            Text(
                'A mortgage is not linked to a property. Home equity still subtracts it; link it on the property to see that home\'s equity.',
                style: context.text.bodySmall
                    ?.copyWith(color: context.colors.negative)),
        ],
      ),
    );
  }

  bool _unlinked(HouseholdData data) => data.unlinkedMortgages.isNotEmpty;
}
