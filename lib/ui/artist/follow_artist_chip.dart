import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/followed_artist.dart';
import '../../providers/library_provider.dart';
import '../../theme/kuro_colors.dart';
import '../widgets/liquid_glass_toast.dart';

/// A small Follow / Following pill for an artist shown in a list or a grid, so
/// the listener can follow from there without opening the artist's page.
class FollowArtistChip extends StatelessWidget {
  const FollowArtistChip({
    super.key,
    required this.browseId,
    required this.name,
    this.imageUrl,
    this.audience,
    this.resolveId,
  });

  /// The artist's page id. Empty when it is not known yet; then [resolveId]
  /// finds it when the chip is tapped.
  final String browseId;
  final String name;
  final String? imageUrl;
  final String? audience;

  /// Finds the page id of an artist who has none yet (by name, say). Null
  /// answers mean the artist could not be found.
  final Future<String?> Function()? resolveId;

  Future<void> _toggle(BuildContext context) async {
    final library = context.read<LibraryProvider>();
    var id = browseId;
    if (id.isEmpty) {
      id = await resolveId?.call() ?? '';
      if (id.isEmpty) {
        if (context.mounted) {
          LiquidGlassToast.show(
            context,
            message: 'Could not follow $name',
            subtitle: 'Check your connection and try again',
            icon: Icons.person_off_outlined,
          );
        }
        return;
      }
    }
    await library.toggleFollow(
      FollowedArtist(
        browseId: id,
        name: name,
        imageUrl: imageUrl,
        audience: audience,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final following = context.select<LibraryProvider, bool>(
      (l) => browseId.isNotEmpty && l.isFollowing(browseId),
    );
    return Semantics(
      button: true,
      label: following ? 'Unfollow $name' : 'Follow $name',
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggle(context),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: following ? kuro.accent.withValues(alpha: 0.16) : null,
              border: Border.all(
                color: following
                    ? kuro.accent
                    : kuro.inkMuted.withValues(alpha: 0.5),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (following) ...[
                    Icon(Icons.check_rounded, size: 14, color: kuro.accent),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    following ? 'Following' : 'Follow',
                    style: TextStyle(
                      color: following ? kuro.accent : kuro.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
