// Input controls for catalogue search and floor filtering; state stays in CatalogScreen.
import 'package:flutter/material.dart';

import 'catalog_cards.dart';

typedef CatalogFloorOption = ({int? floor, String label});

/// Search presentation only; query state remains in CatalogScreen.
class CatalogSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String query;
  final String hintText;
  final double horizontalPadding;
  final ValueChanged<String> onChanged;

  const CatalogSearchField({
    super.key,
    required this.controller,
    required this.query,
    required this.hintText,
    required this.horizontalPadding,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 4, horizontalPadding, 12),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: const TextStyle(color: Color(0xFF8C8C87)),
          prefixIcon: const Icon(
            Icons.search,
            size: 20,
            color: Color(0xFF6E6E6A),
          ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                )
              : null,
        ),
      ),
    );
  }
}

/// Floor filter presentation only; selected floor and available options belong
/// to the parent screen.
/// Displays the available floors and emits the chosen floor to its parent.
class CatalogFloorFilterStrip extends StatelessWidget {
  final List<CatalogFloorOption> options;
  final int? selectedFloor;
  final double horizontalPadding;
  final ValueChanged<int?> onSelected;

  const CatalogFloorFilterStrip({
    super.key,
    required this.options,
    required this.selectedFloor,
    required this.horizontalPadding,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 12),
      child: Row(
        children: [
          for (var index = 0; index < options.length; index++) ...[
            if (index > 0) const SizedBox(width: 8),
            FilterTab(
              label: options[index].label,
              selected: selectedFloor == options[index].floor,
              onTap: () => onSelected(options[index].floor),
            ),
          ],
        ],
      ),
    );
  }
}
