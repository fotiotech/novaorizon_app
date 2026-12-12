import "package:material_ui/material_ui.dart";

import "card_actions.dart";

/// Shared storefront content presentation.
///
/// The home screen and the store profile render the same merchandising blocks,
/// so their cards, section tabs and responsive column logic live here to keep
/// both screens visually identical (and aligned with the web storefront).

/* -------------------------------------------------------------------------- */
/*                                   helpers                                  */
/* -------------------------------------------------------------------------- */

String formatContentPrice(num value) {
  final rounded = value.round().toString();
  return "${rounded.replaceAllMapped(RegExp(r"\B(?=(\d{3})+(?!\d))"), (_) => " ")} F";
}

double contentRatioValue(dynamic raw) {
  switch (raw?.toString()) {
    case "9:21":
      return 9 / 21;
    case "1:2":
      return 1 / 2;
    case "9:16":
      return 9 / 16;
    case "2:3":
      return 2 / 3;
    case "3:4":
      return 3 / 4;
    case "1:1":
      return 1;
    case "5:4":
      return 5 / 4;
    case "4:3":
      return 4 / 3;
    case "3:2":
      return 3 / 2;
    case "16:9":
      return 16 / 9;
    case "2:1":
      return 2 / 1;
    case "21:9":
      return 21 / 9;
    case "4:5":
    default:
      return 4 / 5;
  }
}

/// Grid columns per breakpoint, mirroring the web storefront's
/// `grid-cols-2 sm:grid-cols-3 lg:grid-cols-N` mappings.
int responsiveGridColumns(int configured, double width) {
  final columns = configured.clamp(1, 6);
  if (width < 640) return columns <= 2 ? columns : 2;
  if (width < 1024) {
    if (columns <= 3) return columns;
    if (columns <= 5) return 3;
    return 4;
  }
  return columns;
}

/// The web masonry block uses `columns-2 sm:columns-3 lg:columns-4`.
int masonryColumnCount(double width) {
  if (width < 640) return 2;
  if (width < 1024) return 3;
  return 4;
}

/// Carousel card widths matching the web rail (`w-32/40/48` → `sm:` → `md:`).
double carouselCardWidth(String size, double viewportWidth) {
  final desktop = viewportWidth >= 1024;
  final tablet = viewportWidth >= 640;
  switch (size) {
    case "sm":
      return desktop ? 176 : (tablet ? 160 : 128);
    case "lg":
      return desktop ? 256 : (tablet ? 224 : 192);
    default:
      return desktop ? 224 : (tablet ? 192 : 160);
  }
}

Widget contentBadgePill(String label) => ConstrainedBox(
  constraints: const BoxConstraints(maxWidth: 140),
  child: DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFE11D48),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  ),
);

/* -------------------------------------------------------------------------- */
/*                                    card                                    */
/* -------------------------------------------------------------------------- */

class StorefrontCard extends StatelessWidget {
  const StorefrontCard({
    super.key,
    required this.item,
    required this.ratio,
    required this.onTap,
    this.width = 160,
    this.titlePosition = "below",
    this.imagePosition = "center",
    this.borderless = false,
    this.rounded = true,
    this.shadow = false,
    this.textColor,
    this.showDescription = true,
    this.circle = false,
    this.bare = false,
  });

  final Map<String, dynamic> item;
  final double ratio;
  final VoidCallback onTap;
  final double width;
  final String titlePosition;
  final String imagePosition;
  final bool borderless;
  final bool rounded;
  final bool shadow;
  final Color? textColor;
  final bool showDescription;
  final bool circle;
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = item["name"]?.toString() ?? "Item";
    final productId = item["_id"]?.toString() ?? "";
    final rawType = item["contentType"]?.toString();
    final isProduct =
        rawType == null || rawType.isEmpty || rawType == "Product";
    final pricing = item["pricing"] is Map
        ? Map<String, dynamic>.from(item["pricing"] as Map)
        : <String, dynamic>{};
    final price = _number(
      item["salePrice"] ?? pricing["promotionalPrice"] ?? item["price"],
    );
    final basePrice = _number(item["price"]);
    final listPrice = _number(item["listPrice"]);
    final originalPrice = listPrice > price
        ? listPrice
        : (basePrice > price ? basePrice : 0);
    final badge = item["badge"]?.toString().trim() ?? "";
    final description = item["description"]?.toString().trim() ?? "";
    final subline = item["subline"]?.toString().trim() ?? "";
    final rating = _number(item["averageRating"]);
    final reviewCount = _number(item["reviewCount"]).toInt();
    final radius = rounded ? 14.0 : 0.0;
    final overlay =
        titlePosition == "overlay-top" || titlePosition == "overlay-bottom";
    final showTitle = titlePosition != "hidden";
    final imageAlignment = switch (imagePosition) {
      "top" => Alignment.topCenter,
      "bottom" => Alignment.bottomCenter,
      "left" => Alignment.centerLeft,
      "right" => Alignment.centerRight,
      _ => Alignment.center,
    };
    final itemImage = item["image"]?.toString() ?? "";
    final titleColor = textColor ?? theme.colorScheme.onSurface;
    final mutedColor =
        textColor?.withValues(alpha: .78) ?? theme.colorScheme.onSurfaceVariant;
    final hasImage = itemImage.isNotEmpty;
    final showQuickAdd = isProduct && productId.isNotEmpty && price > 0;

    Widget networkImage() => ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: hasImage
          ? Image.network(
              itemImage,
              fit: BoxFit.cover,
              alignment: imageAlignment,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            )
          : null,
    );

    Widget image({required double aspect}) => AspectRatio(
      aspectRatio: aspect <= 0 ? 1 : aspect,
      child: Stack(
        fit: StackFit.expand,
        children: [
          networkImage(),
          if (badge.isNotEmpty)
            Positioned(left: 7, top: 7, child: contentBadgePill(badge)),
          if (isProduct && productId.isNotEmpty)
            Positioned(
              right: 6,
              top: 6,
              child: CardLikeButton(
                key: ValueKey(productId),
                productId: productId,
              ),
            ),
          if (overlay && showTitle) ...[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: titlePosition == "overlay-top"
                        ? Alignment.topCenter
                        : Alignment.bottomCenter,
                    end: Alignment.center,
                    colors: const [Color(0xCC000000), Color(0x00000000)],
                  ),
                ),
              ),
            ),
            Align(
              alignment: titlePosition == "overlay-top"
                  ? Alignment.topCenter
                  : Alignment.bottomCenter,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                    if (subline.isNotEmpty)
                      Text(
                        subline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                    if (isProduct && price > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Row(
                          children: [
                            Text(
                              formatContentPrice(price),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (originalPrice > price) ...[
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  formatContentPrice(originalPrice),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (circle) {
      return SizedBox(
        width: width,
        child: InkWell(
          borderRadius: BorderRadius.circular(width / 2 + 8),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(4),
                child: ClipOval(child: image(aspect: 1)),
              ),
              if (showTitle) ...[
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                if (subline.isNotEmpty)
                  Text(
                    subline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: mutedColor),
                  ),
                if (isProduct && price > 0)
                  Text(
                    formatContentPrice(price),
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    final cardBody = InkWell(
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          image(aspect: ratio),
          if (showTitle && !overlay)
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.22,
                    ),
                  ),
                  if (rating > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 14,
                            color: Color(0xFFFFB300),
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              '${rating.toStringAsFixed(1)} ($reviewCount)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: mutedColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (showDescription && description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: mutedColor),
                      ),
                    ),
                  if (subline.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor ?? theme.colorScheme.primary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (isProduct && price > 0)
                    Padding(
                      padding: EdgeInsets.only(
                        top: 7,
                        right: showQuickAdd ? 40 : 0,
                      ),
                      child: Row(
                        children: [
                          Text(
                            formatContentPrice(price),
                            style: TextStyle(
                              color: titleColor,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (originalPrice > price) ...[
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                formatContentPrice(originalPrice),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mutedColor,
                                  fontSize: 11.5,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );

    final card = bare
        ? ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Material(color: Colors.transparent, child: cardBody),
          )
        : Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            elevation: shadow ? 3 : 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: borderless
                  ? BorderSide.none
                  : BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: cardBody,
          );

    final withActions = Stack(
      children: [
        card,
        if (showQuickAdd)
          Positioned(
            right: 8,
            bottom: 8,
            child: QuickAddButton(productId: productId),
          ),
      ],
    );
    return width.isFinite
        ? SizedBox(width: width, child: withActions)
        : withActions;
  }
}

num _number(dynamic value) =>
    value is num ? value : num.tryParse(value?.toString() ?? "") ?? 0;

/* -------------------------------------------------------------------------- */
/*                                   bento                                    */
/* -------------------------------------------------------------------------- */

class StorefrontBentoCard extends StatelessWidget {
  const StorefrontBentoCard({
    super.key,
    required this.item,
    required this.width,
    required this.height,
    required this.feature,
    required this.radius,
    required this.onTap,
  });

  final Map<String, dynamic> item;
  final double width;
  final double height;
  final bool feature;
  final double radius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = item["image"]?.toString() ?? "";
    final badge = item["badge"]?.toString().trim() ?? "";
    final name = item["name"]?.toString() ?? "Item";
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(
          color: const Color(0xFF1F2937),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (image.isNotEmpty)
                  Image.network(
                    image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.center,
                      colors: [Color(0xD9000000), Color(0x00000000)],
                    ),
                  ),
                ),
                if (badge.isNotEmpty)
                  Positioned(left: 10, top: 10, child: contentBadgePill(badge)),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: feature ? 14 : 10,
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: feature ? 21 : 15,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/* -------------------------------------------------------------------------- */
/*                                   tabs                                     */
/* -------------------------------------------------------------------------- */

class TabbedContentRail extends StatefulWidget {
  const TabbedContentRail({
    super.key,
    required this.tabs,
    required this.cardBuilder,
    required this.cardWidth,
    this.gap = 12,
  });

  final List<Map<String, dynamic>> tabs;
  final Widget Function(Map<String, dynamic>) cardBuilder;
  final double cardWidth;
  final double gap;

  @override
  State<TabbedContentRail> createState() => _TabbedContentRailState();
}

class _TabbedContentRailState extends State<TabbedContentRail> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.tabs.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final selected = _selected.clamp(0, widget.tabs.length - 1);
    final active = widget.tabs[selected];
    final visibleItems = active["items"] is List
        ? (active["items"] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final isLoading = active["loading"] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: widget.tabs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final tab = widget.tabs[index];
              final name = (tab["name"] ?? tab["title"] ?? tab["label"])
                  ?.toString()
                  .trim();
              final isSelected = index == selected;
              final label = name == null || name.isEmpty
                  ? "Item ${index + 1}"
                  : name;
              return Material(
                color: isSelected
                    ? theme.colorScheme.primary.withValues(alpha: 0.10)
                    : theme.colorScheme.surface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => setState(() => _selected = index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Center(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (isLoading) ...[
          const SizedBox(height: 12),
          const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          ),
        ] else if (visibleItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < visibleItems.length; i++) ...[
                  if (i > 0) SizedBox(width: widget.gap),
                  SizedBox(
                    width: widget.cardWidth,
                    child: widget.cardBuilder(visibleItems[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/* -------------------------------------------------------------------------- */
/*                                  list row                                  */
/* -------------------------------------------------------------------------- */

class ContentListTile extends StatelessWidget {
  const ContentListTile({
    super.key,
    required this.item,
    required this.onTap,
    this.borderless = false,
    this.rounded = true,
    this.shadow = false,
    this.textColor,
  });

  final Map<String, dynamic> item;
  final VoidCallback onTap;
  final bool borderless;
  final bool rounded;
  final bool shadow;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rawType = item["contentType"]?.toString();
    final isProduct =
        rawType == null || rawType.isEmpty || rawType == "Product";
    final image = item["image"]?.toString() ?? "";
    final rating = _number(item["averageRating"]);
    final description = item["description"]?.toString().trim() ?? "";
    final price = _number(
      (item["pricing"] is Map
              ? (item["pricing"] as Map)["promotionalPrice"]
              : null) ??
          item["price"],
    );
    final mutedColor =
        textColor?.withValues(alpha: .78) ?? theme.colorScheme.onSurfaceVariant;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: shadow ? 2 : 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(rounded ? 12 : 0),
        side: borderless
            ? BorderSide.none
            : BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 78,
          child: Row(
            children: [
              SizedBox(
                width: 78,
                height: double.infinity,
                child: image.isEmpty
                    ? ColoredBox(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.image_outlined, size: 22),
                      )
                    : Image.network(
                        image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.image_outlined, size: 22),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        item["name"]?.toString() ?? "Item",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      if (rating > 0)
                        Text(
                          '${rating.toStringAsFixed(1)} (${_number(item["reviewCount"]).toInt()})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: mutedColor),
                        )
                      else if (description.isNotEmpty)
                        Text(
                          description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: mutedColor),
                        ),
                      if (isProduct && price > 0)
                        Text(
                          formatContentPrice(price),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: textColor,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/* -------------------------------------------------------------------------- */
/*                              section heading                               */
/* -------------------------------------------------------------------------- */

/// Section heading used by content blocks: title starts at the content edge and
/// the CTA is flush with the right edge (matching the web storefront).
class ContentSectionHeading extends StatelessWidget {
  const ContentSectionHeading({
    super.key,
    required this.title,
    required this.subtitle,
    required this.showTitle,
    required this.ctaStyle,
    required this.ctaLabel,
    required this.showCta,
    this.onCta,
    this.extra,
    this.textColor,
  });

  final String title;
  final String subtitle;
  final bool showTitle;
  final String ctaStyle;
  final String ctaLabel;
  final bool showCta;
  final VoidCallback? onCta;
  final Widget? extra;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = textColor ?? theme.colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showTitle && title.isNotEmpty)
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                    color: color,
                    height: 1.15,
                  ),
                ),
              if (subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: color.withValues(alpha: .8),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (extra != null) ...[const SizedBox(width: 8), extra!],
        if (showCta) ...[
          const SizedBox(width: 12),
          if (ctaStyle == "button")
            FilledButton(
              onPressed: onCta,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(ctaLabel),
            )
          else
            InkWell(
              onTap: onCta,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ctaLabel,
                      style: TextStyle(
                        color: textColor ?? theme.colorScheme.primary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 17,
                      color: textColor ?? theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
